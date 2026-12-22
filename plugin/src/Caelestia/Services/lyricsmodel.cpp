#include "lyricsmodel.hpp"

#include <algorithm>
#include <cmath>
#include <iterator>
#include <limits>

namespace caelestia::shell::services {

using Qt::StringLiterals::operator""_s;

namespace {

constexpr qreal kInstrumentalGapSecs = 5.0;

struct ProviderSpec {
    LyricProvider provider;
    const char* key;
    const char* label;
    LyricSync sync;
};

// ytm-rs `Provider::ALL` order, with the shell's local files first and LyricsPlus kept
// next to the other word-timed sources. `MusixmatchSaved` is deliberately absent: it is
// never asked for, and shows after every source in the listener's order.
const ProviderSpec kSpecs[] = {
    { LyricProvider::LocalFile, "local-file", "Local file", LyricSync::Line },
    { LyricProvider::BLyricsRich, "bLyrics-richsynced", "Better Lyrics", LyricSync::Syllable },
    { LyricProvider::UnisonRich, "unison-richsynced", "Unison", LyricSync::Syllable },
    { LyricProvider::BinimumRich, "binimum-richsynced", "BiniLyrics", LyricSync::Syllable },
    { LyricProvider::UnisonWord, "unison-wordsynced", "Unison", LyricSync::Word },
    { LyricProvider::PortatoRich, "portato-richsynced", "QQ Music (Portato)", LyricSync::Word },
    { LyricProvider::NeteaseWord, "netease-wordsynced", "NetEase Cloud Music", LyricSync::Word },
    { LyricProvider::LyricsPlusSynced, "lyricsplus-synced", "LyricsPlus", LyricSync::Line },
    { LyricProvider::BLyricsSynced, "bLyrics-synced", "Better Lyrics", LyricSync::Line },
    { LyricProvider::UnisonSynced, "unison-synced", "Unison", LyricSync::Line },
    { LyricProvider::BinimumSynced, "binimum-synced", "BiniLyrics", LyricSync::Line },
    { LyricProvider::LrclibSynced, "lrclib-synced", "LRCLib", LyricSync::Line },
    { LyricProvider::LegatoSynced, "legato-synced", "KuGou (Legato)", LyricSync::Line },
    { LyricProvider::NeteaseSynced, "netease-synced", "NetEase Cloud Music", LyricSync::Line },
    { LyricProvider::OriginalRetimed, "original-retimed", "Original (retimed)", LyricSync::Line },
    { LyricProvider::UnisonPlain, "unison-plain", "Unison", LyricSync::Unsynced },
    { LyricProvider::LrclibPlain, "lrclib-plain", "LRCLib", LyricSync::Unsynced },
    { LyricProvider::NeteasePlain, "netease-plain", "NetEase Cloud Music", LyricSync::Unsynced },
    { LyricProvider::YoutubePlain, "yt-lyrics", "YouTube Music", LyricSync::Unsynced },
};

/// The shell's older backend names, as `lyrics_map.json` and older configs hold them.
struct LegacyKey {
    const char* key;
    LyricProvider provider;
};

const LegacyKey kLegacy[] = {
    { "Local", LyricProvider::LocalFile },
    { "Boidu", LyricProvider::BLyricsRich },
    { "LyricsPlus", LyricProvider::LyricsPlusSynced },
    { "Unison", LyricProvider::UnisonSynced },
    { "Portato", LyricProvider::PortatoRich },
    { "LRCLIB", LyricProvider::LrclibSynced },
    { "NetEase", LyricProvider::NeteaseSynced },
};

const ProviderSpec* specFor(LyricProvider p) {
    for (const auto& s : kSpecs) {
        if (s.provider == p) {
            return &s;
        }
    }
    return nullptr;
}

} // namespace

QVector<LyricProvider> allProviders() {
    QVector<LyricProvider> out;
    out.reserve(std::size(kSpecs));
    for (const auto& s : kSpecs) {
        out.append(s.provider);
    }
    return out;
}

QString providerKey(LyricProvider p) {
    if (p == LyricProvider::MusixmatchSaved) {
        return u"musixmatch-saved"_s;
    }
    const auto* s = specFor(p);
    return s ? QString::fromLatin1(s->key) : QString();
}

bool providerFromKey(const QString& key, LyricProvider* out) {
    const QString k = key.trimmed();
    if (k.isEmpty()) {
        return false;
    }
    for (const auto& s : kSpecs) {
        if (k == QLatin1StringView(s.key)) {
            if (out) {
                *out = s.provider;
            }
            return true;
        }
    }
    if (k == u"musixmatch-saved"_s || k == u"musixmatch-richsync"_s || k == u"musixmatch-synced"_s) {
        if (out) {
            *out = LyricProvider::MusixmatchSaved;
        }
        return true;
    }
    for (const auto& l : kLegacy) {
        if (k == QLatin1StringView(l.key)) {
            if (out) {
                *out = l.provider;
            }
            return true;
        }
    }
    return false;
}

QString providerLabel(LyricProvider p) {
    if (p == LyricProvider::MusixmatchSaved) {
        return u"Musixmatch"_s;
    }
    const auto* s = specFor(p);
    return s ? QString::fromLatin1(s->label) : QString();
}

LyricSync providerDefaultSync(LyricProvider p) {
    if (p == LyricProvider::MusixmatchSaved) {
        return LyricSync::Line;
    }
    const auto* s = specFor(p);
    return s ? s->sync : LyricSync::Line;
}

bool providerIsUnison(LyricProvider p) {
    return p == LyricProvider::UnisonRich || p == LyricProvider::UnisonWord
           || p == LyricProvider::UnisonSynced || p == LyricProvider::UnisonPlain;
}

bool providerIsNetease(LyricProvider p) {
    return p == LyricProvider::NeteaseWord || p == LyricProvider::NeteaseSynced
           || p == LyricProvider::NeteasePlain;
}

bool providerIsPlain(LyricProvider p) {
    return p == LyricProvider::UnisonPlain || p == LyricProvider::LrclibPlain
           || p == LyricProvider::NeteasePlain || p == LyricProvider::YoutubePlain;
}

LyricSync deriveSync(const QVector<LyricLine>& lines) {
    for (const auto& l : lines) {
        if (l.instrumental) {
            continue;
        }
        for (const auto& p : l.words) {
            if (p.end > p.start) {
                return LyricSync::Word;
            }
        }
    }
    const bool allZero = std::ranges::all_of(lines, [](const LyricLine& l) { return l.time == 0.0; });
    return allZero ? LyricSync::Unsynced : LyricSync::Line;
}

void upsertSource(QVector<LyricSource>& sources, LyricSource source) {
    if (source.lines.isEmpty()) {
        return;
    }
    const auto at = std::ranges::find_if(
        sources, [&source](const LyricSource& s) { return s.provider == source.provider; });
    if (at != sources.end()) {
        if (static_cast<int>(source.sync) < static_cast<int>(at->sync)) {
            return;
        }
        *at = std::move(source);
        return;
    }
    sources.append(std::move(source));
}

bool usableLines(const QVector<LyricLine>& lines) {
    return std::ranges::any_of(lines, [](const LyricLine& l) {
        return !l.instrumental && !l.text.trimmed().isEmpty();
    });
}

bool usable(const LyricSource& s) {
    return usableLines(s.lines);
}

QVector<LyricLine> insertInstrumentals(QVector<LyricLine> lines, qreal songSecs) {
    if (lines.isEmpty()) {
        return lines;
    }

    // A line that ends before it starts runs to the next line, the last to the song's end.
    for (qsizetype i = 0; i < lines.size(); ++i) {
        LyricLine& l = lines[i];
        if (l.endTime < l.time) {
            const qreal until = (i + 1 < lines.size()) ? lines[i + 1].time
                                                       : (songSecs > 0.0 ? songSecs : l.time);
            l.endTime = std::max(l.time, until);
        }
    }

    const auto gap = [](qreal start, qreal dur) {
        LyricLine l;
        l.time = start;
        l.endTime = start + dur;
        l.instrumental = true;
        return l;
    };

    QVector<LyricLine> out;
    out.reserve(lines.size() + 4);

    if (lines.first().time > kInstrumentalGapSecs) {
        out.append(gap(0.0, lines.first().time));
    }

    qreal lastEnd = 0.0;
    for (const auto& l : std::as_const(lines)) {
        lastEnd = std::max(lastEnd, std::max(l.time, l.endTime));
    }

    for (qsizetype i = 0; i < lines.size(); ++i) {
        const LyricLine& l = lines[i];
        out.append(l);
        if (i + 1 < lines.size()) {
            const qreal end = std::max(l.time, l.endTime);
            const qreal f = lines[i + 1].time - end;
            if (f > kInstrumentalGapSecs) {
                out.append(gap(end, f));
            }
        }
    }

    if (songSecs > 0.0 && songSecs - lastEnd > kInstrumentalGapSecs) {
        out.append(gap(lastEnd, songSecs - lastEnd));
    }
    return out;
}

QString lineWords(const LyricLine& l) {
    const auto joined = [&l](bool bg) {
        QString out;
        const auto& parts = bg ? l.bgWords : l.words;
        for (const auto& p : parts) {
            out += p.text;
        }
        return out.split(u' ', Qt::SkipEmptyParts).join(u' ');
    };
    const QString main = l.words.isEmpty() ? l.text.trimmed() : joined(false);
    if (main.isEmpty()) {
        return l.text.trimmed();
    }
    const QString bg = joined(true);
    return bg.isEmpty() ? main : u"%1 %2"_s.arg(main, bg);
}

QString plainWords(const LyricSource& s) {
    QStringList out;
    for (const auto& l : s.lines) {
        if (!l.instrumental) {
            out.append(l.text.trimmed());
        }
    }
    return out.join(u'\n').trimmed();
}

QString copyText(const LyricSource& s) {
    QStringList out;
    for (const auto& l : s.lines) {
        if (!l.instrumental) {
            out.append(lineWords(l));
        }
    }
    return out.join(u'\n').trimmed();
}

QString toLrc(const LyricSource& s, qreal shiftSecs) {
    if (s.sync == LyricSync::Unsynced) {
        return plainWords(s);
    }
    const auto stamp = [shiftSecs](qreal secs) {
        const qint64 cs = std::max<qint64>(0, qRound64((secs + shiftSecs) * 100.0));
        return QString::asprintf("[%02lld:%02lld.%02lld]", static_cast<long long>(cs / 6000),
            static_cast<long long>((cs / 100) % 60), static_cast<long long>(cs % 100));
    };
    QStringList out;
    out.reserve(s.lines.size());
    for (qsizetype i = 0; i < s.lines.size(); ++i) {
        const LyricLine& line = s.lines[i];
        const QString text = line.text.trimmed();
        if (line.instrumental || text.isEmpty()) {
            out.append(stamp(line.time));
            continue;
        }
        out.append(stamp(line.time) + text);
        const bool hasNext = i + 1 < s.lines.size();
        const qreal dur = line.endTime - line.time;
        bool quiet = false;
        if (!hasNext) {
            quiet = dur > 0.0;
        } else {
            const LyricLine& n = s.lines[i + 1];
            quiet = !n.instrumental && dur > 0.0 && (n.time - line.endTime) > 5.0;
        }
        if (quiet) {
            out.append(stamp(line.endTime));
        }
    }
    return out.join(u'\n');
}

} // namespace caelestia::shell::services
