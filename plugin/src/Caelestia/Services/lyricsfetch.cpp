#include "lyricsfetch.hpp"

#include <qjsonarray.h>
#include <qjsondocument.h>
#include <qjsonvalue.h>
#include <qpair.h>
#include <qregularexpression.h>

#include <algorithm>
#include <cmath>
#include <limits>
#include <tuple>

#include "lyricsparsers.hpp"

namespace caelestia::shell::services {

using Qt::StringLiterals::operator""_s;

namespace {

constexpr qreal kMs = 1000.0;

[[nodiscard]] bool sung(const LyricLine& l) {
    return !l.instrumental && !l.text.trimmed().isEmpty();
}

void put(QVector<LyricSource>& out, LyricSource src) {
    if (src.lines.isEmpty()) {
        return;
    }
    out.removeIf([&src](const LyricSource& o) { return o.provider == src.provider; });
    out.append(std::move(src));
}

[[nodiscard]] LyricSource makeSource(LyricProvider provider, QVector<LyricLine> lines,
    const QString& language = {}, const QStringList& songwriters = {}) {
    LyricSource s;
    s.provider = provider;
    s.lines = std::move(lines);
    s.sync = deriveSync(s.lines);
    s.language = language;
    s.songwriters = songwriters;
    return s;
}

[[nodiscard]] QString str(const QJsonObject& o, const char* key) {
    return o.value(QLatin1StringView(key)).toString();
}

[[nodiscard]] QString nonEmpty(const QJsonObject& o, const char* key) {
    const QString v = str(o, key);
    return v.trimmed().isEmpty() ? QString() : v;
}

/// A provider's payload that is itself JSON, wrapped in a string (QQ, KuGou).
[[nodiscard]] QString nestedLyrics(const QString& raw) {
    const QJsonDocument doc = QJsonDocument::fromJson(raw.toUtf8());
    if (!doc.isObject()) {
        return {};
    }
    return doc.object().value(u"lyrics"_s).toString();
}

[[nodiscard]] bool neteaseNotice(const QString& t) {
    QString label;
    QString rest;
    const qsizetype c = t.indexOf(u':');
    const qsizetype f = t.indexOf(QChar(0xFF1A));
    qsizetype at = -1;
    if (c >= 0 && f >= 0) {
        at = std::min(c, f);
    } else {
        at = std::max(c, f);
    }
    if (at > 0 && at < t.size() - 1) {
        label = t.left(at);
        rest = t.mid(at + 1).trimmed();
    }
    return t.contains(u"纯音乐，请欣赏"_s) || (!label.isEmpty() && label.contains(u"版权"_s));
}

void attachExtras(QVector<LyricLine>& lines, const QVector<LyricLine>& extras, bool roman) {
    for (const auto& e : extras) {
        qsizetype best = -1;
        qreal bestDist = 0.0;
        for (qsizetype i = 0; i < lines.size(); ++i) {
            if (!sung(lines.at(i))) {
                continue;
            }
            const qreal d = std::abs(lines.at(i).time - e.time) * kMs;
            if (d > 80.0) {
                continue;
            }
            if (best < 0 || d < bestDist) {
                best = i;
                bestDist = d;
            }
        }
        if (best < 0) {
            continue;
        }
        LyricLine& line = lines[best];
        if (line.text == e.text) {
            continue;
        }
        if (roman) {
            if (line.romanization.isEmpty()) {
                line.romanization = e.text;
            }
        } else if (line.translations.isEmpty()) {
            line.translations.insert(u"zh-Hans"_s, e.text);
        }
    }
}

[[nodiscard]] QVector<LyricLine> extraTrack(const QJsonObject& value, const char* key, qreal songSecs) {
    const QString raw = value.value(QLatin1StringView(key)).toObject().value(u"lyric"_s).toString();
    QString filtered;
    for (const QString& l : raw.split(u'\n')) {
        if (!l.trimmed().startsWith(u'{')) {
            filtered += l + u'\n';
        }
    }
    QVector<LyricLine> out;
    for (const auto& l : parseLrc(filtered, songSecs)) {
        if (sung(l)) {
            out.append(l);
        }
    }
    return out;
}

[[nodiscard]] QString lrclibName(const QString& name) {
    const QString lower = name.normalized(QString::NormalizationForm_KC).toLower();
    return lower.split(QRegularExpression(uR"(\s+)"_s), Qt::SkipEmptyParts).join(u' ');
}

enum class SpeedEdit { None, Slowed, SpedUp };

[[nodiscard]] SpeedEdit speedEditOf(const QString& marker) {
    QString m = lrclibName(QString(marker).replace(u'-', u' '));
    const qsizetype plus = m.indexOf(u'+');
    if (plus >= 0 && m.mid(plus + 1).trimmed() == u"reverb"_s) {
        m = m.left(plus);
    }
    const QString t = m.trimmed();
    if (t == u"slowed down"_s || t == u"slowed"_s || t == u"super slowed"_s || t == u"daycore"_s) {
        return SpeedEdit::Slowed;
    }
    if (t == u"sped up"_s || t == u"speed up"_s || t == u"nightcore"_s) {
        return SpeedEdit::SpedUp;
    }
    return SpeedEdit::None;
}

[[nodiscard]] bool speedRatio(SpeedEdit edit, qreal duration, qreal original, qreal* out) {
    if (original <= 0.0) {
        return false;
    }
    const qreal ratio = duration / original;
    const bool ok = (edit == SpeedEdit::Slowed && ratio >= 1.02 && ratio <= 2.0)
        || (edit == SpeedEdit::SpedUp && ratio >= 0.5 && ratio <= 0.98);
    if (ok && out) {
        *out = ratio;
    }
    return ok;
}

void scaleTimestamps(QVector<LyricLine>& lines, qreal ratio) {
    const auto s = [ratio](qreal v) { return std::round(v * ratio * kMs) / kMs; };
    for (auto& l : lines) {
        l.time = s(l.time);
        l.endTime = s(l.endTime);
        for (auto& p : l.words) {
            p.start = s(p.start);
            p.end = s(p.end);
        }
        for (auto& p : l.bgWords) {
            p.start = s(p.start);
            p.end = s(p.end);
        }
        for (auto& p : l.timedRoman) {
            p.start = s(p.start);
            p.end = s(p.end);
        }
    }
}

} // namespace

bool streamClean(const QString& body) {
    bool answered = false;
    bool error = false;
    for (const QString& line : body.split(u'\n')) {
        if (!line.startsWith(u"event:"_s)) {
            continue;
        }
        const QString e = line.mid(6).trimmed();
        if (e == u"metadata"_s || e == u"done"_s) {
            answered = true;
        } else if (e == u"error"_s) {
            error = true;
        }
    }
    return answered && !error;
}

QVector<LyricSource> sourcesFromStream(const QString& body, StreamContext* ctx) {
    QVector<LyricSource> out;
    qreal durMs = ctx ? ctx->durationSecs * kMs : 0.0;
    QString title = ctx ? ctx->title : QString();
    QString artist = ctx ? ctx->artist : QString();

    QStringList blocks = body.split(u"\n\n"_s);
    QStringList all;
    for (const QString& b : std::as_const(blocks)) {
        for (const QString& c : b.split(u"\r\n\r\n"_s)) {
            all.append(c);
        }
    }

    for (const QString& block : std::as_const(all)) {
        QString event;
        QString data;
        for (const QString& line : block.split(u'\n')) {
            if (line.startsWith(u"event:"_s)) {
                event = line.mid(6).trimmed();
            } else if (line.startsWith(u"data:"_s)) {
                data += line.mid(5).trimmed();
            }
        }
        if (data.isEmpty() || data == u"[DONE]"_s) {
            continue;
        }
        const QJsonDocument doc = QJsonDocument::fromJson(data.toUtf8());
        if (!doc.isObject()) {
            continue;
        }
        const QJsonObject v = doc.object();

        if (event == u"metadata"_s) {
            const QJsonValue d = v.value(u"duration"_s);
            const qreal secs = d.isString() ? d.toString().toDouble() : d.toDouble();
            if (secs > 0.0) {
                durMs = secs * kMs;
            }
            if (v.value(u"song"_s).isString()) {
                title = v.value(u"song"_s).toString();
            }
            if (v.value(u"artist"_s).isString()) {
                artist = v.value(u"artist"_s).toString();
            }
            continue;
        }

        const QJsonObject r = v.value(u"results"_s).toObject();
        const QString provider = v.value(u"provider"_s).toString();

        if (provider == u"lrclib"_s) {
            const QString synced = nonEmpty(r, "synced");
            if (!synced.isEmpty()) {
                put(out, makeSource(LyricProvider::LrclibSynced, parseLrc(synced, durMs / kMs), {},
                              lrcSongwriters(synced)));
            }
            const QString plain = nonEmpty(r, "plain");
            if (!plain.isEmpty()) {
                put(out, makeSource(LyricProvider::LrclibPlain, parsePlain(plain)));
            }
        } else if (provider == u"kugou"_s) {
            const QString text = nestedLyrics(nonEmpty(r, "lyrics"));
            if (!text.isEmpty()) {
                put(out, makeSource(LyricProvider::LegatoSynced, parseLrc(text, durMs / kMs), {},
                              lrcSongwriters(text)));
            }
        } else if (provider == u"qq"_s) {
            const QString text = nestedLyrics(nonEmpty(r, "lyrics"));
            if (!text.isEmpty()) {
                put(out, makeSource(LyricProvider::PortatoRich,
                              parseQrc(text, durMs / kMs, title, artist), {}, qrcSongwriters(text)));
            }
        } else if (provider == u"golyrics"_s) {
            const QString raw = nonEmpty(r, "lyrics");
            if (!raw.isEmpty()) {
                const QJsonDocument inner = QJsonDocument::fromJson(raw.toUtf8());
                const QString ttml = inner.isObject() ? inner.object().value(u"ttml"_s).toString() : raw;
                const TtmlResult t = parseTtml(ttml, durMs / kMs);
                const bool word = t.wordSynced;
                put(out, makeSource(word ? LyricProvider::BLyricsRich : LyricProvider::BLyricsSynced,
                              t.lines, t.language, t.songwriters));
            }
        } else if (provider == u"binimum"_s) {
            const QString raw = nonEmpty(r, "lyrics");
            if (!raw.isEmpty()) {
                const TtmlResult t = parseTtml(raw, durMs / kMs);
                const QString timing = r.value(u"timingType"_s).toString();
                bool word = t.wordSynced;
                if (timing == u"syllable"_s) {
                    word = true;
                } else if (timing == u"line"_s) {
                    word = false;
                }
                put(out, makeSource(word ? LyricProvider::BinimumRich : LyricProvider::BinimumSynced,
                              t.lines, t.language, t.songwriters));
            }
        } else if (provider == u"spicy"_s) {
            // Apple Music TTML from the Better Lyrics "spicy" provider: `itunes:timing`
            // is Word/Syllable/Line/None, with the lyrics as a bare TTML document.
            const QString raw = nonEmpty(r, "lyrics");
            if (!raw.isEmpty()) {
                const TtmlResult t = parseTtml(raw, durMs / kMs);
                const QString timing = r.value(u"timingType"_s).toString();
                bool word = t.wordSynced;
                if (timing == u"syllable"_s || timing == u"word"_s) {
                    word = true;
                } else if (timing == u"line"_s || timing == u"none"_s) {
                    word = false;
                }
                put(out, makeSource(word ? LyricProvider::BLyricsRich : LyricProvider::BLyricsSynced,
                              t.lines, t.language, t.songwriters));
            }
        }
    }

    if (ctx) {
        ctx->durationSecs = durMs / kMs;
        ctx->title = title;
        ctx->artist = artist;
    }
    return out;
}

QVector<LyricSource> sourcesFromUnison(
    const QJsonObject& data, const QString& videoId, qreal durationSecs) {
    const QString format = data.value(u"format"_s).toString();
    const QString text = data.value(u"lyrics"_s).toString();
    if (format.isEmpty() || text.isEmpty()) {
        return {};
    }

    QVector<LyricSource> out;
    if (format == u"ttml"_s) {
        const TtmlResult t = parseTtml(text, durationSecs);
        put(out, makeSource(t.wordSynced ? LyricProvider::UnisonRich : LyricProvider::UnisonSynced,
                  t.lines, t.language, t.songwriters));
    } else if (format == u"lrc"_s) {
        const bool rich = data.value(u"syncType"_s).toString() == u"richsync"_s;
        put(out, makeSource(rich ? LyricProvider::UnisonWord : LyricProvider::UnisonSynced,
                  parseLrc(text, durationSecs), data.value(u"language"_s).toString(),
                  lrcSongwriters(text)));
    } else if (format == u"plain"_s) {
        put(out, makeSource(LyricProvider::UnisonPlain, parsePlain(text)));
    }

    const auto s = [](const QJsonValue& v) {
        const QString t = v.toString();
        return t.trimmed().isEmpty() ? QString() : t;
    };
    const QJsonObject sub = data.value(u"submitter"_s).toObject();
    UnisonCredit credit;
    credit.videoId = s(data.value(u"videoId"_s));
    if (credit.videoId.isEmpty()) {
        credit.videoId = videoId;
    }
    credit.submitterName = s(sub.value(u"displayName"_s));
    credit.submitterKey = s(sub.value(u"keyId"_s));
    for (auto& src : out) {
        src.credit = credit;
        src.hasCredit = true;
    }
    return out;
}

QString neteaseSearchQuery(const QString& title, const QString& artist) {
    const QString base = neteaseBase(title);
    return u"%1 %2"_s.arg(base.isEmpty() ? title : base, artist).trimmed();
}

QVector<qint64> neteaseMatches(
    const QJsonArray& songs, const QString& title, const QString& artist, qreal durationSecs) {
    struct Hit {
        bool shortened = false;
        bool aliased = false;
        qint64 delta = 0;
        qint64 id = 0;
        qint64 length = 0;
        QString name;
        QString first;
        QStringList credits;
    };

    QStringList titles;
    const QString direct = neteaseNorm(title);
    if (!direct.isEmpty()) {
        titles.append(direct);
    }
    const QString base = neteaseBase(title);
    const QString baseNorm = neteaseNorm(base);
    if (!baseNorm.isEmpty() && baseNorm != direct) {
        titles.append(baseNorm);
    }
    const bool artistLatin = isLatinScript(artist);
    const QString artistNorm = neteaseNorm(artist);
    if (titles.isEmpty() || artistNorm.isEmpty()) {
        return {};
    }
    const qint64 duration = std::llround(durationSecs * kMs);

    QVector<Hit> all;
    QVector<int> named;
    QVector<int> byLength;

    for (const QJsonValue& songValue : songs) {
        if (!songValue.isObject()) {
            continue;
        }
        const QJsonObject song = songValue.toObject();
        if (!song.value(u"id"_s).isDouble()) {
            continue;
        }
        const qint64 id = static_cast<qint64>(song.value(u"id"_s).toDouble());
        QJsonValue lenValue = song.value(u"dt"_s);
        if (!lenValue.isDouble()) {
            lenValue = song.value(u"duration"_s);
        }
        if (!lenValue.isDouble()) {
            continue;
        }
        const qint64 length = static_cast<qint64>(lenValue.toDouble());
        const qint64 delta = std::llabs(length - duration);

        QJsonArray artists = song.value(u"ar"_s).toArray();
        if (artists.isEmpty()) {
            artists = song.value(u"artists"_s).toArray();
        }
        const QStringList names = neteaseNames(song);
        if (delta > 4000 || !std::ranges::any_of(names, [&titles](const QString& n) {
                return titles.contains(n);
            })) {
            continue;
        }
        Hit hit;
        hit.first = artists.isEmpty() ? QString() : artists.first().toObject().value(u"name"_s).toString();
        for (const QJsonValue& a : artists) {
            const QString n = neteaseNorm(a.toObject().value(u"name"_s).toString());
            if (!n.isEmpty()) {
                hit.credits.append(n);
            }
        }
        hit.credits.sort();
        hit.shortened = !names.contains(titles.first());
        hit.name = neteaseNorm(song.value(u"name"_s).toString());
        hit.aliased = !titles.contains(hit.name);
        hit.delta = delta;
        hit.id = id;
        hit.length = length;

        bool byName = false;
        for (const QJsonValue& a : artists) {
            if (neteaseNames(a.toObject()).contains(artistNorm)) {
                byName = true;
                break;
            }
        }
        if (byName) {
            named.append(all.size());
        } else if (!hit.first.isEmpty() && delta <= 1000 && isLatinScript(hit.first) != artistLatin) {
            byLength.append(all.size());
        }
        all.append(hit);
    }

    bool mixedArtists = false;
    for (qsizetype i = 1; i < byLength.size(); ++i) {
        if (all.at(byLength.at(i)).first != all.at(byLength.at(i - 1)).first) {
            mixedArtists = true;
            break;
        }
    }
    const QVector<int> picks = (!named.isEmpty() || mixedArtists) ? named : byLength;
    if (picks.isEmpty()) {
        return {};
    }

    int bestIdx = picks.first();
    for (const int i : picks) {
        const Hit& h = all.at(i);
        const Hit& b = all.at(bestIdx);
        if (std::tie(h.shortened, h.aliased, h.delta, h.id)
            < std::tie(b.shortened, b.aliased, b.delta, b.id)) {
            bestIdx = i;
        }
    }

    const Hit& best = all.at(bestIdx);
    QVector<int> same;
    for (qsizetype i = 0; i < all.size(); ++i) {
        const Hit& h = all.at(i);
        if (h.name == best.name && h.credits == best.credits
            && std::llabs(h.length - best.length) <= 1000) {
            same.append(static_cast<int>(i));
        }
    }
    std::ranges::sort(same, [&all, &best](int a, int b) {
        const Hit& x = all.at(a);
        const Hit& y = all.at(b);
        const bool xBest = x.id == best.id;
        const bool yBest = y.id == best.id;
        if (xBest != yBest) {
            return yBest;
        }
        if (x.delta != y.delta) {
            return x.delta < y.delta;
        }
        return x.id < y.id;
    });

    QVector<qint64> ids;
    for (const int i : std::as_const(same)) {
        ids.append(all.at(i).id);
    }
    return ids;
}

QVector<LyricSource> sourcesFromNetease(const QJsonObject& lyricV1, qreal songSecs) {
    const auto track = [&lyricV1](const char* key) {
        return lyricV1.value(QLatin1StringView(key)).toObject().value(u"lyric"_s).toString();
    };
    const auto lrcOnly = [](const QString& t) {
        QStringList kept;
        for (const QString& l : t.split(u'\n')) {
            if (!l.trimmed().startsWith(u'{')) {
                kept.append(l);
            }
        }
        return kept.join(u'\n');
    };

    const QString lrc = track("lrc");
    const QString yrc = track("yrc");
    const QStringList writers = neteaseSongwriters(lrc + u'\n' + yrc);

    QVector<LyricLine> lines = parseLrc(lrcOnly(lrc), songSecs);
    lines.erase(std::remove_if(lines.begin(), lines.end(),
                    [](const LyricLine& l) { return neteaseNotice(l.text); }),
        lines.end());
    attachExtras(lines, extraTrack(lyricV1, "tlyric", songSecs), false);
    attachExtras(lines, extraTrack(lyricV1, "romalrc", songSecs), true);

    QVector<LyricSource> out;
    QVector<LyricLine> words = parseYrc(yrc, songSecs);
    words.erase(std::remove_if(words.begin(), words.end(),
                    [](const LyricLine& l) { return neteaseNotice(l.text); }),
        words.end());
    attachExtras(words, extraTrack(lyricV1, "ytlrc", songSecs), false);
    attachExtras(words, extraTrack(lyricV1, "yromalrc", songSecs), true);

    // A `yrc` line without extras takes those of the `lrc` line with the same words: in
    // order when both have the same lines, else the nearest within a second.
    QVector<qsizetype> byLine;
    for (qsizetype i = 0; i < lines.size(); ++i) {
        if (sung(lines.at(i))) {
            byLine.append(i);
        }
    }
    QVector<qsizetype> wordIdx;
    for (qsizetype i = 0; i < words.size(); ++i) {
        if (sung(words.at(i))) {
            wordIdx.append(i);
        }
    }
    bool inOrder = byLine.size() == wordIdx.size();
    if (inOrder) {
        for (qsizetype k = 0; k < byLine.size(); ++k) {
            if (neteaseNorm(lines.at(byLine.at(k)).text) != neteaseNorm(words.at(wordIdx.at(k)).text)) {
                inOrder = false;
                break;
            }
        }
    }
    for (qsizetype k = 0; k < wordIdx.size(); ++k) {
        LyricLine& line = words[wordIdx.at(k)];
        qsizetype from = -1;
        qreal bestDist = 0.0;
        const auto consider = [&](qsizetype i) {
            const LyricLine& l = lines.at(i);
            if (neteaseNorm(l.text) != neteaseNorm(line.text)) {
                return;
            }
            const qreal d = std::abs(l.time - line.time);
            if (d <= 1.0 && (from < 0 || d < bestDist)) {
                from = i;
                bestDist = d;
            }
        };
        if (inOrder) {
            from = byLine.at(k);
        } else {
            for (const qsizetype i : std::as_const(byLine)) {
                consider(i);
            }
        }
        if (from < 0) {
            continue;
        }
        const LyricLine& src = lines.at(from);
        if (line.translations.isEmpty()) {
            line.translations = src.translations;
        }
        if (line.romanization.isEmpty()) {
            line.romanization = src.romanization;
        }
    }
    put(out, makeSource(LyricProvider::NeteaseWord, words, {}, writers));

    QVector<qreal> starts;
    for (const auto& l : std::as_const(lines)) {
        if (sung(l)) {
            starts.append(l.time);
        }
    }
    bool timed = false;
    for (qsizetype i = 1; i < starts.size(); ++i) {
        if (starts.at(i) != starts.first()) {
            timed = true;
            break;
        }
    }
    if (starts.size() == 1 && starts.first() > 0.0) {
        timed = true;
    }
    if (timed) {
        put(out, makeSource(LyricProvider::NeteaseSynced, lines, {}, writers));
    } else {
        QVector<LyricLine> plain;
        if (lines.isEmpty()) {
            plain = parsePlain(lrcOnly(lrc));
        } else {
            for (const auto& l : std::as_const(lines)) {
                LyricLine p;
                p.text = l.text;
                plain.append(p);
            }
        }
        QVector<LyricLine> cleaned;
        for (const auto& l : std::as_const(plain)) {
            const QString t = l.text.trimmed();
            if (t.startsWith(u'[') && t.endsWith(u']')) {
                continue;
            }
            if (neteaseNotice(t) || isCreditLine(t)) {
                continue;
            }
            cleaned.append(l);
        }
        LyricSource src = makeSource(LyricProvider::NeteasePlain, cleaned, {}, writers);
        if (usable(src)) {
            put(out, src);
        }
    }
    return out;
}

QVector<LyricSource> sourcesFromLrclib(const QJsonArray& hits, qreal durationSecs) {
    const qint64 durMs = std::llround(durationSecs * kMs);
    const auto offset = [durMs](const QJsonObject& h) {
        if (!h.value(u"duration"_s).isDouble()) {
            return std::numeric_limits<qint64>::max();
        }
        return std::llabs(static_cast<qint64>(h.value(u"duration"_s).toDouble() * kMs) - durMs);
    };
    QJsonObject best;
    bool have = false;
    qint64 bestOff = 0;
    bool bestHasSync = false;
    for (const QJsonValue& v : hits) {
        const QJsonObject h = v.toObject();
        if (h.value(u"instrumental"_s).toBool()) {
            continue;
        }
        const qint64 off = offset(h);
        if (off > 3000) {
            continue;
        }
        const bool hasSync = !h.value(u"syncedLyrics"_s).toString().trimmed().isEmpty();
        if (!have) {
            best = h;
            have = true;
            bestOff = off;
            bestHasSync = hasSync;
            continue;
        }
        // Prefer a sheet with timing; among those the nearest length.
        if ((bestHasSync != hasSync) ? hasSync : off < bestOff) {
            best = h;
            bestOff = off;
            bestHasSync = hasSync;
        }
    }
    if (!have) {
        return {};
    }

    QVector<LyricSource> out;
    const QString synced = best.value(u"syncedLyrics"_s).toString();
    if (!synced.trimmed().isEmpty()) {
        put(out, makeSource(LyricProvider::LrclibSynced, parseLrc(synced, durationSecs), {},
                  lrcSongwriters(synced)));
    }
    const QString plain = best.value(u"plainLyrics"_s).toString();
    if (!plain.trimmed().isEmpty()) {
        put(out, makeSource(LyricProvider::LrclibPlain, parsePlain(plain)));
    }
    return out;
}

namespace {

bool originalAndEdit(const QString& title, QString* original, SpeedEdit* edit) {
    static const QVector<QPair<QChar, QChar>> brackets = {
        { u'(', u')' }, { u'[', u']' }, { u'{', u'}' }, { u'<', u'>' }, { QChar(0xFF08), QChar(0xFF09) },
        { QChar(0xFF3B), QChar(0xFF3D) }, { QChar(0xFF5B), QChar(0xFF5D) }, { QChar(0xFF1C), QChar(0xFF1E) },
        { QChar(0x3010), QChar(0x3011) }, { QChar(0x300C), QChar(0x300D) }, { QChar(0x300E), QChar(0x300F) },
        { QChar(0x3008), QChar(0x3009) }, { QChar(0x300A), QChar(0x300B) }, { QChar(0x3014), QChar(0x3015) },
        { QChar(0x27E8), QChar(0x27E9) }
    };
    for (qsizetype i = 0; i < title.size(); ++i) {
        for (const auto& b : brackets) {
            if (title.at(i) != b.first) {
                continue;
            }
            const qsizetype close = title.indexOf(b.second, i + 1);
            if (close < 0) {
                continue;
            }
            const QString marker = title.mid(i + 1, close - i - 1);
            if (speedEditOf(marker) == SpeedEdit::None) {
                continue;
            }
            QStringList parts;
            const QString before = title.left(i).trimmed();
            const QString after = title.mid(close + 1).trimmed();
            if (!before.isEmpty()) {
                parts.append(before);
            }
            if (!after.isEmpty()) {
                parts.append(after);
            }
            const QString originalTitle = parts.join(u' ');
            if (!originalTitle.isEmpty()) {
                if (original) {
                    *original = originalTitle;
                }
                if (edit) {
                    *edit = speedEditOf(marker);
                }
                return true;
            }
        }
    }
    for (qsizetype i = 0; i < title.size(); ++i) {
        const QChar c = title.at(i);
        if (c != u'-' && c != QChar(0x2013) && c != QChar(0x2014)) {
            continue;
        }
        const QString lead = title.left(i).trimmed();
        const QString tail = title.mid(i + 1).trimmed();
        if (lead.isEmpty() || tail.isEmpty()) {
            continue;
        }
        if (speedEditOf(lead) != SpeedEdit::None) {
            if (original) {
                *original = tail;
            }
            if (edit) {
                *edit = speedEditOf(lead);
            }
            return true;
        }
        if (speedEditOf(tail) != SpeedEdit::None) {
            if (original) {
                *original = lead;
            }
            if (edit) {
                *edit = speedEditOf(tail);
            }
            return true;
        }
    }
    return false;
}

} // namespace

bool isSpeedEditedTitle(const QString& title) {
    QString original;
    SpeedEdit edit = SpeedEdit::None;
    return originalAndEdit(title, &original, &edit) || speedEditOf(title) != SpeedEdit::None;
}

QString originalTitleOf(const QString& title) {
    QString original;
    SpeedEdit edit = SpeedEdit::None;
    return originalAndEdit(title, &original, &edit) ? original : QString();
}

QVector<LyricSource> sourcesFromLrclibOriginal(const QJsonArray& hits, const QString& title,
    const QString& artist, qreal durationSecs) {
    // The edited title names the original and the speed edit; its sheet is the plain one.
    QString originalName;
    SpeedEdit edit = SpeedEdit::None;
    if (!originalAndEdit(title, &originalName, &edit) || edit == SpeedEdit::None) {
        return {};
    }
    const QString t = lrclibName(originalName);
    const QString a = lrclibName(artist);
    if (t.isEmpty() || a.isEmpty()) {
        return {};
    }

    struct Candidate {
        qreal length = 0.0;
        QVector<LyricLine> lines;
        QStringList writers;
    };
    QVector<Candidate> candidates;
    for (const QJsonValue& v : hits) {
        const QJsonObject h = v.toObject();
        if (h.value(u"instrumental"_s).toBool()) {
            continue;
        }
        if (lrclibName(h.value(u"trackName"_s).toString()) != t
            || lrclibName(h.value(u"artistName"_s).toString()) != a) {
            continue;
        }
        const qreal length = h.value(u"duration"_s).toDouble();
        const QString synced = h.value(u"syncedLyrics"_s).toString();
        if (length <= 0.0 || synced.isEmpty()) {
            continue;
        }
        QVector<LyricLine> lines = parseLrc(synced, length);
        if (deriveSync(lines) == LyricSync::Unsynced || !usableLines(lines)) {
            continue;
        }
        candidates.append({ length, std::move(lines), lrcSongwriters(synced) });
    }
    if (candidates.isEmpty()) {
        return {};
    }

    // The most uploads within a second of the same length, then the first sheet in that
    // group; search order breaks a tie between groups.
    qsizetype centre = 0;
    qsizetype bestCount = 0;
    for (qsizetype i = 0; i < candidates.size(); ++i) {
        qsizetype count = 0;
        for (const auto& c : std::as_const(candidates)) {
            if (std::abs(c.length - candidates.at(i).length) <= 1.0) {
                ++count;
            }
        }
        if (count >= bestCount) {
            bestCount = count;
            centre = i;
        }
    }
    qsizetype chosen = -1;
    for (qsizetype i = 0; i < candidates.size(); ++i) {
        if (std::abs(candidates.at(i).length - candidates.at(centre).length) <= 1.0) {
            chosen = i;
            break;
        }
    }
    if (chosen < 0) {
        return {};
    }

    // The ratio is the edit's length to the original's.
    qreal ratio = 0.0;
    if (!speedRatio(edit, durationSecs, candidates.at(chosen).length, &ratio)) {
        return {};
    }

    QVector<LyricLine> lines = candidates.at(chosen).lines;
    scaleTimestamps(lines, ratio);
    QVector<LyricSource> out;
    put(out, makeSource(LyricProvider::OriginalRetimed, std::move(lines), {},
              candidates.at(chosen).writers));
    return out;
}

} // namespace caelestia::shell::services
