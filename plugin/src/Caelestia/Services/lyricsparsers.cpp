#include "lyricsparsers.hpp"

#include <qhash.h>
#include <qjsondocument.h>
#include <qregularexpression.h>
#include <qxmlstream.h>

#include <algorithm>
#include <cmath>
#include <limits>

namespace caelestia::shell::services {

using Qt::StringLiterals::operator""_s;

namespace {

constexpr qreal kMs = 1000.0;

[[nodiscard]] QString normaliseTag(const QString& t) {
    return t.toLower().remove(u' ').remove(u'\t');
}

const QStringList& writerTags() {
    static const QStringList k = { u"词"_s, u"詞"_s, u"作词"_s, u"作詞"_s, u"曲"_s, u"作曲"_s, u"词曲"_s,
        u"詞曲"_s, u"作词作曲"_s, u"作詞作曲"_s, u"writtenby"_s, u"lyricsby"_s, u"composedby"_s,
        u"lyricist"_s, u"composer"_s };
    return k;
}

const QStringList& creditTags() {
    static const QStringList k = { u"编曲"_s, u"編曲"_s, u"和声"_s, u"和聲"_s, u"混音"_s, u"吉他"_s,
        u"制作人"_s, u"製作人"_s, u"演唱"_s, u"原唱"_s, u"翻唱"_s, u"后期"_s, u"後期"_s, u"和音"_s,
        u"录音"_s, u"錄音"_s, u"策划"_s, u"策劃"_s, u"伴奏"_s, u"美工"_s, u"海报"_s, u"海報"_s,
        u"旁白"_s, u"producedby"_s, u"arrangedby"_s, u"mixing"_s, u"mastering"_s, u"vocal"_s,
        u"vocals"_s, u"guitar"_s, u"bass"_s, u"drums"_s, u"producer"_s, u"arranger"_s };
    return k;
}

const QStringList& creditSuffixes() {
    static const QStringList k = { u"词"_s, u"詞"_s, u"曲"_s, u"声"_s, u"聲"_s, u"音"_s };
    return k;
}

[[nodiscard]] bool isCreditTag(const QString& t) {
    if (writerTags().contains(t) || creditTags().contains(t)) {
        return true;
    }
    if (t.size() > 4) {
        return false;
    }
    for (const QString& suffix : creditSuffixes()) {
        if (t.endsWith(suffix)) {
            return true;
        }
    }
    return false;
}

[[nodiscard]] QStringList tagPieces(const QString& n) {
    QString noLatin;
    noLatin.reserve(n.size());
    for (const QChar c : n) {
        // Upstream drops ASCII lowercase, keeping Latin uppercase tags out of the pieces.
        if (c.unicode() < 0x61 || c.unicode() > 0x7A) {
            noLatin.append(c);
        }
    }
    static const QRegularExpression sep(uR"([/&、,，・·])"_s);
    QStringList out;
    for (const QString& piece : noLatin.split(sep, Qt::SkipEmptyParts)) {
        out.append(piece);
    }
    return out;
}

[[nodiscard]] QStringList splitNames(const QString& t) {
    QStringList out;
    for (const QString& piece : t.split(QRegularExpression(uR"([/、,，])"_s))) {
        const QString s = piece.trimmed();
        if (!s.isEmpty()) {
            out.append(s);
        }
    }
    return out;
}

[[nodiscard]] QStringList dedup(QStringList names) {
    QStringList out;
    for (QString n : std::as_const(names)) {
        n = n.trimmed();
        if (!n.isEmpty() && !out.contains(n)) {
            out.append(n);
        }
    }
    return out;
}

/// `split_label`: "Label: names" split at the first colon, ASCII or full-width.
[[nodiscard]] bool splitLabel(const QString& t, QString* name, QString* rest) {
    const qsizetype i = t.indexOf(u':');
    const qsizetype j = t.indexOf(QChar(0xFF1A));
    qsizetype at = -1;
    if (i >= 0 && j >= 0) {
        at = std::min(i, j);
    } else {
        at = std::max(i, j);
    }
    if (at < 0) {
        return false;
    }
    const QString n = t.left(at);
    const QString r = t.mid(at + 1).trimmed();
    if (n.isEmpty() || r.isEmpty()) {
        return false;
    }
    if (name) {
        *name = n;
    }
    if (rest) {
        *rest = r;
    }
    return true;
}

struct Stamp {
    qsizetype start = 0;
    qsizetype end = 0;
    QString time;
};

[[nodiscard]] bool isTimeStampText(const QString& inner) {
    const qsizetype colon = inner.indexOf(u':');
    if (colon <= 0) {
        return false;
    }
    for (qsizetype i = 0; i < colon; ++i) {
        if (!inner.at(i).isDigit()) {
            return false;
        }
    }
    const QString sec = inner.mid(colon + 1);
    const qsizetype dot = sec.indexOf(u'.');
    if (dot <= 0 || dot + 1 >= sec.size()) {
        return false;
    }
    for (qsizetype i = 0; i < sec.size(); ++i) {
        if (i != dot && !sec.at(i).isDigit()) {
            return false;
        }
    }
    return true;
}

[[nodiscard]] QVector<Stamp> stamps(const QString& s, QChar open, QChar close) {
    QVector<Stamp> out;
    qsizetype i = 0;
    while (i < s.size()) {
        const qsizetype o = s.indexOf(open, i);
        if (o < 0) {
            break;
        }
        const qsizetype c = s.indexOf(close, o + 1);
        if (c < 0) {
            break;
        }
        const QString inner = s.mid(o + 1, c - o - 1);
        if (isTimeStampText(inner)) {
            out.append({ o, c + 1, inner });
            i = c + 1;
        } else {
            i = o + 1;
        }
    }
    return out;
}

[[nodiscard]] QVector<Stamp> lineStamps(const QString& s) {
    return stamps(s, u'[', u']');
}

[[nodiscard]] QVector<Stamp> wordStamps(const QString& s) {
    return stamps(s, u'<', u'>');
}

/// Text and stamps alternating, the way JS `split` with a capture group returns them.
[[nodiscard]] QStringList splitStamps(const QString& s) {
    QStringList out;
    qsizetype at = 0;
    for (const Stamp& st : wordStamps(s)) {
        out.append(s.mid(at, st.start - at));
        out.append(st.time);
        at = st.end;
    }
    out.append(s.mid(at));
    return out;
}

[[nodiscard]] QString removeRanges(const QString& s, const QVector<Stamp>& ranges) {
    QString out;
    qsizetype at = 0;
    for (const Stamp& st : ranges) {
        out += s.mid(at, st.start - at);
        at = st.end;
    }
    out += s.mid(at);
    return out;
}

/// A word's text, whether it carried a trailing space, and the text without it.
void splitTrailingSpace(const QString& raw, QString* text, bool* trailing) {
    const QString trimmed = raw.trimmed();
    if (trailing) {
        *trailing = raw.size() != trimmed.size() && raw.endsWith(u' ');
    }
    if (text) {
        *text = trimmed;
    }
}

} // namespace

qreal lrcTime(const QString& t) {
    const QStringList p = t.split(u':');
    qreal s = 0.0;
    switch (p.size()) {
    case 1:
        s = p.at(0).toDouble() * 1000.0;
        break;
    case 2:
        s = std::trunc(p.at(0).toDouble()) * 60'000.0 + p.at(1).toDouble() * 1000.0;
        break;
    case 3:
        s = std::trunc(p.at(0).toDouble()) * 3'600'000.0 + std::trunc(p.at(1).toDouble()) * 60'000.0
            + p.at(2).toDouble() * 1000.0;
        break;
    default:
        break;
    }
    return std::round(s);
}

qreal ttmlTime(const QString& raw) {
    const QString t = raw.trimmed();
    if (t.isEmpty()) {
        return 0.0;
    }
    const struct {
        const char* suffix;
        qreal mul;
    } units[] = { { "ms", 1.0 }, { "h", 3'600'000.0 }, { "m", 60'000.0 }, { "s", 1000.0 } };
    for (const auto& u : units) {
        const QString suffix = QString::fromLatin1(u.suffix);
        if (!t.endsWith(suffix)) {
            continue;
        }
        const QString n = t.chopped(suffix.size());
        if (n.isEmpty()) {
            continue;
        }
        bool digits = true;
        for (const QChar c : n) {
            if (!c.isDigit() && c != u'.') {
                digits = false;
                break;
            }
        }
        if (digits) {
            return std::round(n.toDouble() * u.mul);
        }
    }
    QStringList parts = t.split(u':');
    QVector<qreal> s;
    for (const QString& p : std::as_const(parts)) {
        QString digitsOnly;
        for (const QChar c : p) {
            if (c.isDigit() || c == u'.') {
                digitsOnly.append(c);
            }
        }
        s.append(digitsOnly.toDouble());
    }
    qreal ms = 0.0;
    switch (s.size()) {
    case 1:
        ms = s.at(0) * 1000.0;
        break;
    case 2:
        ms = std::trunc(s.at(0)) * 60'000.0 + s.at(1) * 1000.0;
        break;
    case 3:
        ms = std::trunc(s.at(0)) * 3'600'000.0 + std::trunc(s.at(1)) * 60'000.0 + s.at(2) * 1000.0;
        break;
    default:
        break;
    }
    return std::round(ms);
}

// ------------------------------------------------------------------ credits

bool isCreditLabel(const QString& label) {
    const QString n = normaliseTag(label);
    if (writerTags().contains(n) || creditTags().contains(n)) {
        return true;
    }
    const QStringList pieces = tagPieces(n);
    if (pieces.isEmpty()) {
        return false;
    }
    return std::ranges::all_of(pieces, [](const QString& p) { return isCreditTag(p); });
}

bool isCreditLine(const QString& text) {
    QString name;
    if (!splitLabel(text.trimmed(), &name, nullptr)) {
        return false;
    }
    return isCreditLabel(name);
}

QStringList writersOn(const QString& line) {
    QString name;
    QString rest;
    if (!splitLabel(line.trimmed(), &name, &rest)) {
        return {};
    }
    const QString n = normaliseTag(name);
    const bool writer = writerTags().contains(n)
        || (isCreditLabel(name)
            && std::ranges::any_of(tagPieces(n), [](const QString& p) { return writerTags().contains(p); }));
    return writer ? splitNames(rest) : QStringList();
}

QStringList lrcSongwriters(const QString& text) {
    QStringList n;
    for (const QString& raw : text.split(u'\n')) {
        const QString e = raw.trimmed();
        if (e.startsWith(u'[') && e.endsWith(u']')) {
            const QString inner = e.mid(1, e.size() - 2);
            const qsizetype colon = inner.indexOf(u':');
            if (colon > 0) {
                const QString tag = inner.left(colon);
                if (tag == u"au"_s || tag == u"lr"_s) {
                    n += splitNames(inner.mid(colon + 1));
                    continue;
                }
            }
        }
        if (lineStamps(e).isEmpty()) {
            continue;
        }
        QString o = removeRanges(e, lineStamps(e));
        const qsizetype bg = o.lastIndexOf(u"[bg:"_s);
        if (bg >= 0) {
            o = o.left(bg);
        }
        n += writersOn(removeRanges(o, wordStamps(o)));
    }
    return dedup(n);
}

// ------------------------------------------------------------------ LRC

QVector<LyricLine> parseLrc(const QString& text, qreal songSecs) {
    const QStringList metaTags = { u"ti"_s, u"ar"_s, u"al"_s, u"au"_s, u"lr"_s, u"length"_s, u"by"_s,
        u"offset"_s, u"re"_s, u"tool"_s, u"ve"_s, u"#"_s };

    struct RawLine {
        qreal startMs = 0.0;
        qreal durMs = 0.0;
        QString text;
        QVector<LyricSyllable> parts; // in ms here, converted at the end
        QString bgText;
        QVector<LyricSyllable> bgParts;
    };

    QVector<RawLine> lines;
    QHash<QString, QString> meta;

    for (const QString& raw : text.split(u'\n')) {
        const QString a = raw.trimmed();
        if (a.startsWith(u'[') && a.endsWith(u']') && a.size() > 2) {
            const QString inner = a.mid(1, a.size() - 2);
            const qsizetype colon = inner.indexOf(u':');
            if (colon > 0) {
                const QString tag = inner.left(colon);
                bool alnum = !tag.isEmpty();
                for (const QChar c : tag) {
                    if (!c.isLetterOrNumber() && c != u'_') {
                        alnum = false;
                        break;
                    }
                }
                if (alnum && metaTags.contains(tag)) {
                    meta.insert(tag, inner.mid(colon + 1));
                    continue;
                }
            }
        }

        const QVector<Stamp> ls = lineStamps(a);
        if (ls.isEmpty()) {
            continue;
        }
        QVector<qreal> times;
        for (const Stamp& st : ls) {
            times.append(lrcTime(st.time));
        }
        const qreal c = *std::ranges::min_element(times);
        const qreal u = *std::ranges::max_element(times);
        const QString g = removeRanges(a, ls).trimmed();

        // `[bg: …]` at the end of the line.
        QString main = g;
        QString bg;
        const qsizetype bgAt = g.lastIndexOf(u"[bg:"_s);
        if (bgAt >= 0 && g.trimmed().endsWith(u']')) {
            QString inner = g.mid(bgAt + 4).trimmed();
            if (inner.endsWith(u']')) {
                inner.chop(1);
                main = g.left(bgAt);
                bg = inner;
            }
        }

        const QStringList o = splitStamps(main);
        bool spaced = false;
        for (qsizetype e = 0; e < o.size(); ++e) {
            if (e % 2 == 0 && e > 0 && e + 1 < o.size() && !o.at(e).isEmpty()
                && o.at(e).trimmed().isEmpty()) {
                spaced = true;
                break;
            }
        }

        // A line without `<mm:ss.xx>` word stamps is line-synced: no words to time, so no
        // parts at all. A stub part covering the whole line would mark it word-synced and the
        // renderer would sweep the entire line as one giant word.
        const bool timed = !wordStamps(main).isEmpty();

        QVector<LyricSyllable> parts;
        QVector<LyricSyllable> bgParts;
        qreal prev = -1.0;
        QString built;
        QString builtBg;

        const auto walk = [&](const QString& w, bool isBg) {
            const QStringList segs = splitStamps(w);
            for (qsizetype m = 0; m < segs.size(); ++m) {
                const QString& seg = segs.at(m);
                if (m % 2 == 0) {
                    QString d = seg;
                    if (spaced) {
                        const QString t = d.trimmed();
                        d = (t.isEmpty() && !d.isEmpty()) ? u" "_s : t;
                    }
                    if (isBg) {
                        builtBg += d;
                        if (bgParts.isEmpty()) {
                            bgParts.append(LyricSyllable { .start = 0.0, .end = 0.0, .bg = true });
                        }
                        bgParts.last().text += d;
                    } else {
                        built += d;
                        if (timed && parts.isEmpty()) {
                            parts.append(LyricSyllable { .start = 0.0, .end = 0.0 });
                        }
                        if (!parts.isEmpty()) {
                            parts.last().text += d;
                        }
                    }
                } else {
                    const qreal d = lrcTime(seg);
                    auto& target = isBg ? bgParts : parts;
                    if (prev >= 0.0 && !target.isEmpty()) {
                        target.last().end = d;
                    }
                    LyricSyllable p;
                    p.start = d;
                    p.end = 0.0;
                    p.bg = isBg;
                    target.append(p);
                    prev = d;
                }
            }
        };
        walk(main, false);
        if (!bg.isEmpty()) {
            walk(bg, true);
        }

        const QString plain = removeRanges(main, wordStamps(main));
        if (isCreditLine(plain)) {
            continue;
        }

        RawLine line;
        line.startMs = c;
        line.durMs = u - c;
        line.text = built.trimmed();
        line.parts = parts;
        line.bgText = builtBg.trimmed();
        line.bgParts = bgParts;
        lines.append(line);
    }

    // Durations: a line with none runs to the next, the last to the song's end; the last
    // word of a line runs to the next line.
    for (qsizetype l = 0; l < lines.size(); ++l) {
        if (l + 1 < lines.size()) {
            const qreal nextStart = lines.at(l + 1).startMs;
            RawLine& a = lines[l];
            if (a.durMs == 0.0) {
                a.durMs = std::max<qreal>(0.0, nextStart - a.startMs);
            }
            if (!a.parts.isEmpty()) {
                qreal c = nextStart;
                for (const auto& f : std::as_const(a.parts)) {
                    c = std::max(c, f.start);
                }
                a.parts.last().end = std::max(a.parts.last().start, nextStart);
                a.durMs = std::max<qreal>(0.0, c - a.startMs);
            }
        } else {
            RawLine& a = lines[l];
            const qreal song = songSecs * kMs;
            const qreal i = song - a.startMs;
            if (a.durMs == 0.0 && i > 0.0) {
                a.durMs = i;
            }
            if (!a.parts.isEmpty()) {
                const qreal u = song - a.parts.last().start;
                if (u > 0.0) {
                    a.parts.last().end = a.parts.last().start + u;
                }
            }
        }
    }

    if (meta.contains(u"offset"_s)) {
        // The tag carries milliseconds, not seconds.
        const qreal off = meta.value(u"offset"_s).trimmed().toDouble();
        for (auto& a : lines) {
            a.startMs -= off;
            for (auto& p : a.parts) {
                p.start -= off;
            }
        }
    }

    QVector<LyricLine> out;
    out.reserve(lines.size());
    for (auto& a : std::as_const(lines)) {
        LyricLine line;
        line.time = a.startMs / kMs;
        line.endTime = (a.startMs + a.durMs) / kMs;
        line.text = a.text;
        line.bgText = a.bgText;
        for (auto p : std::as_const(a.parts)) {
            p.start /= kMs;
            p.end /= kMs;
            splitTrailingSpace(p.text, &p.text, &p.trailingSpace);
            if (p.text.isEmpty() && !p.trailingSpace) {
                continue;
            }
            line.words.append(p);
        }
        for (auto p : std::as_const(a.bgParts)) {
            p.start /= kMs;
            p.end /= kMs;
            splitTrailingSpace(p.text, &p.text, &p.trailingSpace);
            p.bg = true;
            if (p.text.isEmpty() && !p.trailingSpace) {
                continue;
            }
            line.bgWords.append(p);
        }
        out.append(line);
    }
    return insertInstrumentals(out, songSecs);
}

QStringList qrcSongwriters(const QString& text) {
    QStringList n;
    for (const QString& s : qrcContent(text).split(u'\n')) {
        const QString t = s.trimmed();
        if (t.size() < 3 || !t.startsWith(u'[')) {
            continue;
        }
        const qsizetype close = t.indexOf(u']');
        if (close < 0) {
            continue;
        }
        const QString head = t.mid(1, close - 1);
        const QStringList ab = head.split(u',');
        if (ab.size() < 2) {
            continue;
        }
        bool ok1 = false;
        bool ok2 = false;
        const qint64 a = ab.at(0).trimmed().toLongLong(&ok1);
        const qint64 b = ab.at(1).trimmed().toLongLong(&ok2);
        Q_UNUSED(a)
        Q_UNUSED(b)
        if (!ok1 || !ok2) {
            continue;
        }
        // Everything before the first `(start,duration)` is the line's plain text.
        const QString rest = t.mid(close + 1);
        QString plain;
        const qsizetype paren = rest.indexOf(u'(');
        plain = paren > 0 ? rest.left(paren) : rest;
        n += writersOn(plain);
    }
    return dedup(n);
}

// ------------------------------------------------------------------ QRC

QString qrcContent(const QString& text) {
    const QString marker = u"LyricContent=\""_s;
    const qsizetype i = text.indexOf(marker);
    if (i < 0) {
        return text;
    }
    const QString rest = text.mid(i + marker.size());
    qsizetype end = -1;
    for (qsizetype j = rest.indexOf(u'"'); j >= 0; j = rest.indexOf(u'"', j + 1)) {
        const QString after = rest.mid(j + 1).trimmed();
        if (after.startsWith(u"/>") || after.startsWith(u'>')) {
            end = j;
            break;
        }
        const qsizetype eq = after.indexOf(u'=');
        if (eq > 0) {
            bool alpha = true;
            for (qsizetype k = 0; k < eq; ++k) {
                if (!after.at(k).isLetter()) {
                    alpha = false;
                    break;
                }
            }
            if (alpha) {
                end = j;
                break;
            }
        }
    }
    if (end < 0) {
        return text;
    }
    return rest.left(end).replace(u"&quot;"_s, u"\""_s).replace(u"&amp;"_s, u"&"_s);
}

namespace {

struct QrcLine {
    qreal time = 0.0;
    qreal duration = 0.0;
    QString text;
    struct Syl {
        QString text;
        qreal start;
        qreal dur;
    };
    QVector<Syl> syllables;
    QString agent;
};

struct Singers {
    QHash<QString, QString> aliases;
    int next = 1;
    QString current;
};

void assignSinger(const QString& name, QrcLine& line, Singers& st) {
    if (!st.aliases.contains(name)) {
        const QString up = name.toUpper();
        const bool group = up == u"合"_s || up == u"ALL"_s || up == u"合唱"_s;
        if (group) {
            st.aliases.insert(name, u"v1000"_s);
        } else {
            st.aliases.insert(name, u"v%1"_s.arg(st.next));
            ++st.next;
        }
    }
    line.agent = st.aliases.value(name);
}

void retime(QrcLine& line) {
    if (!line.syllables.isEmpty()) {
        line.time = line.syllables.first().start;
        line.duration = line.syllables.last().start + line.syllables.last().dur - line.time;
    }
}

bool keepQrcLine(QrcLine& t, Singers& st, bool early, const QString& title, const QString& artist) {
    if (t.syllables.isEmpty()) {
        if (!st.current.isEmpty()) {
            t.agent = st.current;
        }
        return true;
    }
    if (early && (!title.isEmpty() || !artist.isEmpty())) {
        QString h;
        QString tt;
        QString r;
        const auto keep = [](const QString& p) {
            QString out;
            for (const QChar c : p) {
                const ushort u = c.unicode();
                if ((u >= 'a' && u <= 'z') || (u >= '0' && u <= '9') || (u >= 0x3000 && u <= 0x9FFF)
                    || (u >= 0xAC00 && u <= 0xD7AF)) {
                    out.append(c.toLower());
                }
            }
            return out;
        };
        h = keep(t.text);
        tt = keep(title);
        r = keep(artist);
        if ((!tt.isEmpty() && h.contains(tt) && !r.isEmpty() && h.contains(r))
            || (!tt.isEmpty() && h.contains(tt) && r.isEmpty() && h.size() < tt.size() + 15)
            || (!r.isEmpty() && h == r)) {
            return false;
        }
        if (similarity(t.text, u"%1 %2"_s.arg(title, artist)) > 0.5) {
            return false;
        }
        if (t.syllables.size() > 2) {
            bool allAtOnce = true;
            for (const auto& s : std::as_const(t.syllables)) {
                if (std::abs(s.dur - t.syllables.first().dur) >= 10.0) {
                    allAtOnce = false;
                    break;
                }
            }
            if (allAtOnce) {
                return false;
            }
        }
    }
    if (!st.current.isEmpty()) {
        t.agent = st.current;
    }

    QString r;
    qsizetype o = 0;
    for (const auto& p : std::as_const(t.syllables)) {
        r += p.text;
        ++o;
        if (r.contains(u':') || r.contains(QChar(0xFF1A))) {
            break;
        }
        if (r.size() > 40) {
            return true;
        }
    }
    qsizetype ci = r.indexOf(u':');
    const qsizetype cj = r.indexOf(QChar(0xFF1A));
    if (ci < 0 || (cj >= 0 && cj < ci)) {
        ci = cj;
    }
    if (ci < 0) {
        return true;
    }
    const QString name = r.left(ci).trimmed();
    const QString after = r.mid(ci + 1);
    if (name.isEmpty()) {
        return true;
    }
    if (after.trimmed().isEmpty()) {
        // "Singer:" on its own: the following lines are theirs until the next name.
        if (isCreditLabel(name)) {
            return false;
        }
        if (name.size() <= 30) {
            t.syllables.erase(t.syllables.begin(), t.syllables.begin() + o);
            t.text = t.text.mid(r.size());
            assignSinger(name, t, st);
            st.current = st.aliases.value(name);
            retime(t);
        }
        return true;
    }
    if (isCreditLabel(name)) {
        return false;
    }
    if (name.size() > 20) {
        return true;
    }
    const QString rest = after.trimmed();
    const qsizetype u = o - 1;
    QString tail;
    const qsizetype colonInSyl = t.syllables.at(u).text.indexOf(u':');
    const qsizetype colonInSylW = t.syllables.at(u).text.indexOf(QChar(0xFF1A));
    qsizetype cs = colonInSyl;
    if (cs < 0 || (colonInSylW >= 0 && colonInSylW < cs)) {
        cs = colonInSylW;
    }
    if (cs >= 0) {
        tail = t.syllables.at(u).text.mid(cs + 1).trimmed();
    }
    if (!tail.isEmpty()) {
        t.syllables[u].text = tail;
        t.syllables.erase(t.syllables.begin(), t.syllables.begin() + u);
    } else {
        t.syllables.erase(t.syllables.begin(), t.syllables.begin() + o);
    }
    assignSinger(name, t, st);
    st.current = st.aliases.value(name);
    t.text = rest;
    retime(t);
    return true;
}

} // namespace

qreal similarity(const QString& a, const QString& b) {
    const QString la = a.toLower();
    const QString lb = b.toLower();
    if (la.size() < 2 || lb.size() < 2) {
        return 0.0;
    }
    QHash<QString, int> map;
    for (qsizetype i = 0; i + 1 < la.size(); ++i) {
        ++map[la.mid(i, 2)];
    }
    int hits = 0;
    for (qsizetype i = 0; i + 1 < lb.size(); ++i) {
        auto it = map.find(lb.mid(i, 2));
        if (it != map.end() && it.value() > 0) {
            --it.value();
            ++hits;
        }
    }
    return static_cast<qreal>(hits) * 2.0 / static_cast<qreal>(la.size() + lb.size() - 2);
}

QVector<LyricLine> parseQrc(const QString& text, qreal songSecs, const QString& title,
    const QString& artist) {
    if (text.isEmpty()) {
        return {};
    }
    const QString content = qrcContent(text);
    const qreal songMs = songSecs * kMs;

    QVector<QrcLine> r;
    Singers st;

    for (const QString& raw : content.split(u'\n')) {
        const QString i = raw.trimmed();
        if (i.isEmpty()) {
            continue;
        }
        if (i.startsWith(u'[')) {
            const qsizetype colon = i.indexOf(u':');
            if (colon > 1) {
                bool alpha = true;
                for (qsizetype k = 1; k < colon; ++k) {
                    if (!i.at(k).isLetter()) {
                        alpha = false;
                        break;
                    }
                }
                if (alpha) {
                    continue;
                }
            }
        }
        if (!i.startsWith(u'[')) {
            continue;
        }
        const qsizetype close = i.indexOf(u']');
        if (close < 0) {
            continue;
        }
        const QString head = i.mid(1, close - 1);
        const QStringList ab = head.split(u',');
        if (ab.size() < 2) {
            continue;
        }
        bool okT = false;
        bool okD = false;
        const qreal time = ab.at(0).trimmed().toLongLong(&okT);
        const qreal duration = ab.at(1).trimmed().toLongLong(&okD);
        if (!okT || !okD) {
            continue;
        }
        const QString rest = i.mid(close + 1);

        QrcLine g;
        g.time = time;
        g.duration = duration;
        qsizetype s = 0;
        qsizetype at = 0;
        while (at < rest.size()) {
            const qsizetype o = rest.indexOf(u'(', at);
            if (o < 0) {
                break;
            }
            const qsizetype c = rest.indexOf(u')', o + 1);
            if (c < 0) {
                break;
            }
            const QString inner = rest.mid(o + 1, c - o - 1);
            const QStringList ab2 = inner.split(u',');
            bool ok = ab2.size() == 2 && !ab2.at(0).isEmpty() && !ab2.at(1).isEmpty();
            if (ok) {
                for (const QString& x : std::as_const(ab2)) {
                    for (const QChar ch : x) {
                        if (!ch.isDigit()) {
                            ok = false;
                            break;
                        }
                    }
                }
            }
            if (!ok) {
                at = o + 1;
                continue;
            }
            g.syllables.append({ rest.mid(s, o - s), ab2.at(0).toDouble(), ab2.at(1).toDouble() });
            s = c + 1;
            at = c + 1;
        }
        if (s < rest.size()) {
            const QString tail = rest.mid(s);
            if (g.syllables.isEmpty()) {
                g.syllables.append({ tail, time, duration });
            } else {
                g.syllables.last().text += tail;
            }
        }
        for (const auto& syl : std::as_const(g.syllables)) {
            g.text += syl.text;
        }
        const bool early = r.size() < 5;
        if (keepQrcLine(g, st, early, title, artist)) {
            r.append(g);
        }
    }

    if (r.isEmpty()) {
        return {};
    }

    QVector<LyricLine> lines;
    lines.reserve(r.size());
    for (qsizetype i = 0; i < r.size(); ++i) {
        const QrcLine& a = r.at(i);
        LyricLine line;
        line.time = a.time / kMs;
        qreal u = a.duration;
        if (u == 0.0 && i + 1 < r.size()) {
            u = std::max<qreal>(0.0, r.at(i + 1).time - a.time);
        } else if (u == 0.0) {
            u = songMs - a.time;
        }
        line.endTime = (a.time + u) / kMs;
        line.text = a.text.trimmed();
        line.agent = a.agent;
        for (qsizetype k = 0; k < a.syllables.size(); ++k) {
            const auto& syl = a.syllables.at(k);
            LyricSyllable p;
            p.start = syl.start / kMs;
            p.end = (syl.start + syl.dur) / kMs;
            if (syl.dur == 0.0) {
                p.end = (i + 1 < r.size()) ? std::max<qreal>(p.start, r.at(i + 1).time / kMs)
                                           : std::max<qreal>(p.start, songSecs);
            }
            splitTrailingSpace(syl.text, &p.text, &p.trailingSpace);
            line.words.append(p);
        }
        lines.append(line);
    }
    return insertInstrumentals(lines, songSecs);
}

// ------------------------------------------------------------------ YRC

namespace {

bool yrcMs(const QString& s, qreal* out) {
    bool ok = false;
    const qint64 v = s.trimmed().toLongLong(&ok);
    if (!ok || v < 0 || v > 86'400'000) {
        return false;
    }
    *out = static_cast<qreal>(v);
    return true;
}

bool yrcStamp(const QString& s, qreal* start, qreal* dur, QString* after) {
    if (!s.startsWith(u'(')) {
        return false;
    }
    const qsizetype close = s.indexOf(u')');
    if (close < 0) {
        return false;
    }
    const QString inner = s.mid(1, close - 1);
    const QStringList n = inner.split(u',');
    if (n.size() != 3) {
        return false;
    }
    qreal a = 0;
    qreal b = 0;
    if (!yrcMs(n.at(0), &a) || !yrcMs(n.at(1), &b)) {
        return false;
    }
    bool okFlag = false;
    n.at(2).trimmed().toInt(&okFlag);
    if (!okFlag) {
        return false;
    }
    *start = a;
    *dur = b;
    *after = s.mid(close + 1);
    return true;
}

} // namespace

QVector<LyricLine> parseYrc(const QString& text, qreal songSecs) {
    const qreal songMs = songSecs * kMs;
    QVector<LyricLine> lines;

    for (const QString& raw : text.split(u'\n')) {
        const QString t = raw.trimmed();
        if (!t.startsWith(u'[')) {
            continue;
        }
        const qsizetype close = t.indexOf(u']');
        if (close < 0) {
            continue;
        }
        const QString head = t.mid(1, close - 1);
        const QStringList hd = head.split(u',');
        if (hd.size() < 2) {
            continue;
        }
        qreal start = 0;
        qreal dur = 0;
        if (!yrcMs(hd.at(0), &start) || !yrcMs(hd.at(1), &dur)) {
            continue;
        }
        QString rest = t.mid(close + 1);
        QVector<LyricSyllable> parts;
        while (!rest.isEmpty()) {
            qreal ws = 0;
            qreal wd = 0;
            QString after;
            if (yrcStamp(rest, &ws, &wd, &after)) {
                LyricSyllable p;
                p.start = ws / kMs;
                p.end = (ws + wd) / kMs;
                parts.append(p);
                rest = after;
            } else {
                if (!parts.isEmpty()) {
                    parts.last().text += rest.front();
                }
                rest = rest.mid(1);
            }
        }
        QString plain;
        for (auto& p : parts) {
            plain += p.text;
        }
        plain = plain.trimmed();
        if (plain.isEmpty() || isCreditLine(plain)) {
            continue;
        }
        LyricLine line;
        line.time = start / kMs;
        line.endTime = (start + dur) / kMs;
        line.text = plain;
        for (auto& p : parts) {
            splitTrailingSpace(p.text, &p.text, &p.trailingSpace);
            if (!p.text.isEmpty()) {
                line.words.append(p);
            }
        }
        lines.append(line);
    }
    if (songMs <= 0) {
        return lines;
    }
    return insertInstrumentals(lines, songSecs);
}

// ------------------------------------------------------------------ plain

QVector<LyricLine> parsePlain(const QString& text) {
    QVector<LyricLine> out;
    for (const QString& s : text.split(u'\n')) {
        LyricLine l;
        l.text = s;
        out.append(l);
    }
    return out;
}

// ------------------------------------------------------------------ TTML

namespace {

struct XmlNode {
    QString name; // empty for a text node
    QHash<QString, QString> attrs;
    QString text;
    QVector<XmlNode> kids;

    [[nodiscard]] bool isText() const { return name.isEmpty(); }
    [[nodiscard]] bool isElement(const char* n) const { return name == QLatin1StringView(n); }
};

[[nodiscard]] QString localAttrName(const QString& qualified) {
    const qsizetype colon = qualified.indexOf(u':');
    return colon >= 0 ? qualified.mid(colon + 1) : qualified;
}

[[nodiscard]] const XmlNode* childElement(const XmlNode& n, const char* name) {
    for (const auto& k : n.kids) {
        if (k.isElement(name)) {
            return &k;
        }
    }
    return nullptr;
}

void findDescendants(const XmlNode& n, const char* name, QVector<const XmlNode*>* out) {
    for (const auto& k : n.kids) {
        if (k.isText()) {
            continue;
        }
        if (k.isElement(name)) {
            out->append(&k);
        }
        findDescendants(k, name, out);
    }
}

[[nodiscard]] QString spanText(const XmlNode& n) {
    QString s;
    for (const auto& c : n.kids) {
        if (c.isText()) {
            s += c.text;
        } else if (c.isElement("span")) {
            s += spanText(c);
        }
    }
    return s;
}

[[nodiscard]] QString attr(const XmlNode& n, const char* name) {
    return n.attrs.value(QLatin1StringView(name));
}

/// `At`: declare prefixes the file uses without binding (an XML parser refuses them).
[[nodiscard]] QString bindPrefixes(const QString& text) {
    const qsizetype start = text.indexOf(u"<tt"_s);
    if (start < 0) {
        return text;
    }
    const qsizetype len = text.indexOf(u'>', start);
    if (len < 0) {
        return text;
    }
    const QString tag = text.mid(start, len - start + 1);

    QStringList declared = { u"xml"_s, u"xmlns"_s };
    for (qsizetype i = tag.indexOf(u"xmlns:"_s); i >= 0; i = tag.indexOf(u"xmlns:"_s, i + 1)) {
        QString name;
        for (qsizetype j = i + 6; j < tag.size(); ++j) {
            const QChar c = tag.at(j);
            if (c.isLetterOrNumber() || c == u'_' || c == u'.' || c == u'-') {
                name.append(c);
            } else {
                break;
            }
        }
        declared.append(name);
    }

    QStringList used;
    for (qsizetype i = 0; i < text.size(); ++i) {
        const bool atTag = text.at(i) == u'<' || (text.at(i) == u'/' && i > 0 && text.at(i - 1) == u'<');
        const bool atAttr = text.at(i).isSpace();
        if (!atTag && !atAttr) {
            continue;
        }
        qsizetype j = i + 1;
        QString name;
        while (j < text.size()) {
            const QChar c = text.at(j);
            if (c.isLetterOrNumber() || c == u'_' || c == u'.' || c == u'-') {
                name.append(c);
                ++j;
            } else {
                break;
            }
        }
        if (name.isEmpty() || !name.at(0).isLetter() || j >= text.size() || text.at(j) != u':') {
            continue;
        }
        bool ok = true;
        if (atAttr) {
            qsizetype k = j + 1;
            while (k < text.size()
                   && (text.at(k).isLetterOrNumber() || text.at(k) == u'_' || text.at(k) == u'.'
                       || text.at(k) == u'-')) {
                ++k;
            }
            while (k < text.size() && text.at(k).isSpace()) {
                ++k;
            }
            ok = k < text.size() && text.at(k) == u'=';
        }
        if (ok && !used.contains(name)) {
            used.append(name);
        }
    }

    QStringList missing;
    for (const QString& u : std::as_const(used)) {
        if (!declared.contains(u)) {
            missing.append(u);
        }
    }
    if (missing.isEmpty()) {
        return text;
    }
    QString extra;
    for (const QString& m : std::as_const(missing)) {
        extra += u" xmlns:%1=\"urn:braccato:unbound:%1\""_s.arg(m);
    }
    const QString newTag = tag.left(tag.size() - 1) + extra + u'>';
    QString out = text;
    out.replace(start, tag.size(), newTag);
    return out;
}

[[nodiscard]] bool readNode(QXmlStreamReader& xr, XmlNode* node) {
    while (!xr.atEnd()) {
        switch (xr.readNext()) {
        case QXmlStreamReader::StartElement: {
            XmlNode child;
            child.name = xr.name().toString();
            for (const auto& a : xr.attributes()) {
                child.attrs.insert(localAttrName(a.qualifiedName().toString()), a.value().toString());
            }
            if (!readNode(xr, &child)) {
                return false;
            }
            node->kids.append(child);
            break;
        }
        case QXmlStreamReader::Characters:
            if (!xr.isWhitespace() || !node->kids.isEmpty()) {
                if (!node->kids.isEmpty() && node->kids.last().isText()) {
                    node->kids.last().text += xr.text().toString();
                } else {
                    XmlNode t;
                    t.text = xr.text().toString();
                    node->kids.append(t);
                }
            }
            break;
        case QXmlStreamReader::EndElement:
            return true;
        case QXmlStreamReader::Invalid:
            return false;
        default:
            break;
        }
    }
    return true;
}

struct TtmlParts {
    QVector<LyricSyllable> parts;
    QString text;   // everything, bg included
    QString main;   // the sung words
    QString bg;
    bool timed = false;
};

[[nodiscard]] TtmlParts ttmlParts(const XmlNode& node, qreal lineStartMs) {
    TtmlParts out;
    for (const auto& u : node.kids) {
        const bool bg = u.name == u"span"_s && attr(u, "role") == u"x-bg"_s;
        QVector<const XmlNode*> group;
        if (bg) {
            for (const auto& c : u.kids) {
                group.append(&c);
            }
        } else {
            group.append(&u);
        }
        for (const XmlNode* m : std::as_const(group)) {
            if (m->isText()) {
                if (m->text.isEmpty()) {
                    continue;
                }
                out.text += m->text;
                if (bg) {
                    out.bg += m->text;
                } else {
                    out.main += m->text;
                }
                LyricSyllable p;
                p.start = out.parts.isEmpty() ? lineStartMs
                                              : out.parts.last().start + out.parts.last().end;
                p.end = 0.0;
                p.text = m->text;
                p.bg = bg;
                out.parts.append(p);
            } else if (m->isElement("span")) {
                const QString p = spanText(*m);
                if (p.isEmpty()) {
                    continue;
                }
                const qreal b = ttmlTime(attr(*m, "begin"));
                const qreal h = ttmlTime(attr(*m, "end"));
                LyricSyllable part;
                part.start = b;
                part.end = h - b;
                part.text = p;
                part.bg = bg;
                out.parts.append(part);
                out.text += p;
                if (bg) {
                    out.bg += p;
                } else {
                    out.main += p;
                }
                out.timed = true;
            }
        }
    }
    if (!out.timed) {
        out.parts.clear();
    }
    return out;
}

} // namespace

TtmlResult parseTtml(const QString& xml, qreal songSecs) {
    TtmlResult result;
    if (xml.trimmed().isEmpty()) {
        return result;
    }

    QString prepped = xml;
    prepped.replace(u"\\\""_s, u"\""_s);
    prepped = bindPrefixes(prepped);

    QXmlStreamReader xr(prepped);
    XmlNode root;
    if (!readNode(xr, &root) || xr.hasError()) {
        return result;
    }
    const XmlNode* tt = nullptr;
    for (const auto& k : root.kids) {
        if (k.isElement("tt")) {
            tt = &k;
            break;
        }
    }
    if (!tt) {
        return result;
    }

    const XmlNode* body = childElement(*tt, "body");
    result.language = attr(*tt, "lang");
    if (result.language.isEmpty() && body) {
        result.language = attr(*body, "lang");
    }
    if (!body) {
        return result;
    }

    const XmlNode* head = childElement(*tt, "head");
    const XmlNode* headMeta = head ? childElement(*head, "metadata") : nullptr;

    // Agents: people and characters are v1, v2, …; anything else sings for everyone.
    QHash<QString, QString> agents;
    if (headMeta) {
        int k = 0;
        for (const auto& a : headMeta->kids) {
            if (!a.isElement("agent")) {
                continue;
            }
            const QString id = attr(a, "id");
            if (id.isEmpty()) {
                continue;
            }
            const QString kind = attr(a, "type");
            if (kind == u"person"_s || kind == u"character"_s) {
                ++k;
                agents.insert(id, u"v%1"_s.arg(k));
            } else {
                agents.insert(id, u"v1000"_s);
            }
        }
    }

    QVector<const XmlNode*> ps;
    for (const auto& d : body->kids) {
        if (!d.isElement("div")) {
            continue;
        }
        for (const auto& p : d.kids) {
            if (p.isElement("p")) {
                ps.append(&p);
            }
        }
    }
    if (ps.isEmpty()) {
        return result;
    }

    QVector<LyricLine> lines;
    QHash<QString, QVector<qsizetype>> keys;
    bool wordSynced = false;

    for (const XmlNode* p : std::as_const(ps)) {
        const QString begin = attr(*p, "begin");
        if (begin.isEmpty()) {
            continue;
        }
        const qreal start = ttmlTime(begin);
        const qreal end = ttmlTime(attr(*p, "end"));
        const TtmlParts parts = ttmlParts(*p, start);
        wordSynced = wordSynced || parts.timed;

        LyricLine line;
        line.time = start / kMs;
        line.endTime = end / kMs;
        line.text = parts.main.trimmed();
        line.bgText = parts.bg.trimmed();
        for (const auto& part : parts.parts) {
            LyricSyllable s;
            s.start = part.start / kMs;
            s.end = s.start + part.end / kMs;
            splitTrailingSpace(part.text, &s.text, &s.trailingSpace);
            s.bg = part.bg;
            if (s.text.isEmpty() && !s.trailingSpace) {
                continue;
            }
            (part.bg ? line.bgWords : line.words).append(s);
        }
        const QString agent = attr(*p, "agent");
        line.agent = agent.isEmpty() ? QString() : agents.value(agent, agent);

        const QString key = attr(*p, "key");
        if (!key.isEmpty()) {
            keys[key].append(lines.size());
        }
        lines.append(line);
    }

    // Translations and transliterations, matched to lines by key.
    const XmlNode* metaRoot = headMeta;
    if (headMeta) {
        QVector<const XmlNode*> found;
        findDescendants(*headMeta, "iTunesMetadata", &found);
        if (!found.isEmpty()) {
            metaRoot = found.first();
        }
    }
    if (metaRoot) {
        QVector<const XmlNode*> trs;
        findDescendants(*metaRoot, "translations", &trs);
        if (!trs.isEmpty()) {
            const XmlNode* ts = trs.first();
            const QString defaultLang = attr(*ts, "lang");
            for (const auto& t : ts->kids) {
                if (!t.isElement("translation")) {
                    continue;
                }
                const QString lang = attr(t, "lang").isEmpty() ? defaultLang : attr(t, "lang");
                for (const auto& item : t.kids) {
                    if (item.isText()) {
                        continue;
                    }
                    QString key = attr(item, "for");
                    if (key.isEmpty()) {
                        key = attr(t, "for");
                    }
                    if (key.isEmpty()) {
                        continue;
                    }
                    const QString txt = spanText(item);
                    if (lang.isEmpty() || txt.isEmpty()) {
                        continue;
                    }
                    for (const qsizetype i : keys.value(key)) {
                        lines[i].translations.insert(lang, txt);
                    }
                }
            }
        }

        QVector<const XmlNode*> tls;
        findDescendants(*metaRoot, "transliterations", &tls);
        if (!tls.isEmpty()) {
            for (const auto& t : tls.first()->kids) {
                if (!t.isElement("transliteration")) {
                    continue;
                }
                for (const auto& item : t.kids) {
                    if (item.isText()) {
                        continue;
                    }
                    const QString key = attr(item, "for");
                    if (key.isEmpty()) {
                        continue;
                    }
                    for (const qsizetype i : keys.value(key)) {
                        const TtmlParts parts = ttmlParts(item, lines[i].time * kMs);
                        if (parts.text.isEmpty()) {
                            continue;
                        }
                        lines[i].romanization = parts.text.trimmed();
                        lines[i].timedRoman.clear();
                        for (const auto& part : parts.parts) {
                            LyricSyllable s;
                            s.start = part.start / kMs;
                            s.end = s.start + part.end / kMs;
                            s.text = part.text;
                            lines[i].timedRoman.append(s);
                        }
                    }
                }
            }
        }
    }

    const qreal song = attr(*body, "dur").isEmpty() ? songSecs : ttmlTime(attr(*body, "dur")) / kMs;

    QStringList writers;
    if (headMeta) {
        QVector<const XmlNode*> sws;
        findDescendants(*headMeta, "songwriters", &sws);
        if (!sws.isEmpty()) {
            for (const auto& w : sws.first()->kids) {
                if (w.isElement("songwriter")) {
                    writers.append(spanText(w).trimmed());
                }
            }
        }
        for (const auto& meta : headMeta->kids) {
            if (!meta.isElement("meta")) {
                continue;
            }
            const QString key = attr(meta, "key");
            if (key == u"songwriter"_s || key == u"songwriters"_s) {
                writers.append(attr(meta, "value"));
            }
        }
    }

    result.lines = insertInstrumentals(lines, song);
    result.wordSynced = wordSynced;
    result.songwriters = dedup(writers);
    return result;
}

// ------------------------------------------------------------------ NetEase names

QString neteaseNorm(const QString& name) {
    QString n;
    for (const QChar c : name.normalized(QString::NormalizationForm_KC)) {
        if (c.isLetterOrNumber()) {
            n.append(c.toLower());
        }
    }
    n.replace(u"sloweddown"_s, u"slowed"_s);
    n.replace(u"speedup"_s, u"spedup"_s);
    return n;
}

bool isLatinScript(const QString& s) {
    for (const QChar c : s) {
        if (!c.isLetter()) {
            continue;
        }
        const uint u = c.unicode();
        const bool latin = u < 0x250 || (u >= 0x1E00 && u <= 0x1EFF);
        if (!latin) {
            return false;
        }
    }
    return true;
}

QStringList neteaseNames(const QJsonObject& v) {
    QStringList out;
    const auto add = [&out](const QString& s) {
        const QString n = neteaseNorm(s);
        if (!n.isEmpty()) {
            out.append(n);
        }
    };
    add(v.value(u"name"_s).toString());
    for (const QString& key : { u"alia"_s, u"alias"_s, u"tns"_s, u"transNames"_s }) {
        for (const auto& a : v.value(key).toArray()) {
            add(a.toString());
        }
    }
    return out;
}

QString ytmSessionJson(const QString& appRon) {
    const qsizetype keyPos = appRon.indexOf(u"\"session\""_s);
    if (keyPos < 0) {
        return {};
    }
    const qsizetype open = appRon.indexOf(u'"', keyPos + 9);
    if (open < 0) {
        return {};
    }
    qsizetype end = open + 1;
    bool escaped = false;
    for (; end < appRon.size(); ++end) {
        const QChar c = appRon.at(end);
        if (escaped) {
            escaped = false;
        } else if (c == u'\\') {
            escaped = true;
        } else if (c == u'"') {
            break;
        }
    }
    if (end >= appRon.size()) {
        return {};
    }
    QString json = appRon.mid(open + 1, end - open - 1);
    // Backslashes first: the value escapes the JSON's own backslashes as well.
    const QString backslash = QString(QChar(u'\\'));
    json.replace(backslash + backslash, backslash);
    json.replace(backslash + QChar(u'"'), QString(QChar(u'"')));
    return json;
}

QVector<QPair<QString, QString>> ytmQueue(const QString& sessionJson) {
    static const QRegularExpression k_entry(
        QStringLiteral(R"RE("id":"([A-Za-z0-9_-]{11})","title":"([^"]*)")RE"));
    QVector<QPair<QString, QString>> entries;
    for (auto it = k_entry.globalMatch(sessionJson); it.hasNext();) {
        const auto m = it.next();
        entries.append({ m.captured(1), m.captured(2) });
    }
    return entries;
}

int ytmQueueIndex(const QString& sessionJson) {
    static const QRegularExpression k_index(QStringLiteral(R"("index":(\d+))"));
    const auto m = k_index.match(sessionJson);
    return m.hasMatch() ? m.captured(1).toInt() : -1;
}

QStringList neteaseSongwriters(const QString& text) {
    QStringList names;
    for (const QString& line : text.split(u'\n')) {
        const QJsonDocument doc = QJsonDocument::fromJson(line.trimmed().toUtf8());
        if (!doc.isObject()) {
            continue;
        }
        QString joined;
        for (const auto& piece : doc.object().value(u"c"_s).toArray()) {
            joined += piece.toObject().value(u"tx"_s).toString();
        }
        names += writersOn(joined);
    }
    names += lrcSongwriters(text);
    return dedup(names);
}

QString neteaseBase(const QString& title) {
    static const QStringList versionWords = { u"live"_s, u"remix"_s, u"mix"_s, u"edit"_s,
        u"slowed"_s, u"sped"_s, u"speed"_s, u"nightcore"_s, u"daycore"_s, u"reverb"_s,
        u"acoustic"_s, u"instrumental"_s, u"inst"_s, u"version"_s, u"ver"_s, u"cover"_s,
        u"demo"_s, u"karaoke"_s, u"remaster"_s, u"remastered"_s };

    const QString t = title.normalized(QString::NormalizationForm_KC).trimmed();

    QString base;
    QString extra;
    bool have = false;

    const qsizetype openParen = t.lastIndexOf(u'(');
    const qsizetype openBracket = t.lastIndexOf(u'[');
    const qsizetype open = std::max(openParen, openBracket);
    if (open >= 0 && (t.endsWith(u')') || t.endsWith(u']')) && open < t.size() - 1) {
        base = t.left(open);
        extra = t.mid(open);
        have = true;
    } else {
        for (const QString& dash : { u" - "_s, u" – "_s, u" — "_s }) {
            const qsizetype at = t.lastIndexOf(dash);
            if (at < 0) {
                continue;
            }
            const QString e = t.mid(at + dash.size());
            bool anyAlpha = false;
            for (const QChar c : e) {
                if (c.isLetter()) {
                    anyAlpha = true;
                    break;
                }
            }
            if (anyAlpha && isLatinScript(e)) {
                base = t.left(at);
                extra = e;
                have = true;
                break;
            }
        }
    }
    if (!have) {
        return QString();
    }

    const QString lower = extra.toLower();
    bool version = false;
    for (const QString& w : versionWords) {
        // A word of the extra, split at anything that isn't a letter or digit.
        QString current;
        QStringList words;
        for (const QChar c : lower) {
            if (c.isLetterOrNumber()) {
                current.append(c);
            } else if (!current.isEmpty()) {
                words.append(current);
                current.clear();
            }
        }
        if (!current.isEmpty()) {
            words.append(current);
        }
        if (words.contains(w)) {
            version = true;
            break;
        }
    }
    if (!version) {
        for (const QString& w : { u"版"_s, u"现场"_s, u"現場"_s, u"伴奏"_s, u"翻唱"_s }) {
            if (lower.contains(w)) {
                version = true;
                break;
            }
        }
    }

    if (version) {
        return QString();
    }
    bool anyAlpha = false;
    for (const QChar c : base) {
        if (c.isLetter()) {
            anyAlpha = true;
            break;
        }
    }
    if (!anyAlpha || isLatinScript(base)) {
        return QString();
    }
    base = base.trimmed();
    const QString nested = neteaseBase(base);
    return nested.isEmpty() ? base : nested;
}

} // namespace caelestia::shell::services
