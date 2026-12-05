#pragma once

// The listener's lyrics preferences, ported from ytm-rs `src/ui/lyric_prefs.rs`: the
// provider order (stored as the extension's own `preferredProviderList` string), the
// per-song pin, per-song per-source offsets, the target language and the trims. Pure —
// the service and the tests use the same code.

#include <qhash.h>
#include <qjsonobject.h>
#include <qpair.h>
#include <qstring.h>
#include <qvector.h>

#include "lyricsmodel.hpp"

namespace caelestia::shell::services {

using Qt::StringLiterals::operator""_s;

struct LyricsPrefs {
    /// In order; `true` when the listener left it on.
    QVector<QPair<LyricProvider, bool>> order;
    /// "videoId" or the shell's legacy "artist - title" → the source picked for it.
    QHash<QString, LyricProvider> pins;
    /// "videoId|source" → seconds.
    QHash<QString, qreal> songOffsets;
    /// "artist - title" → seconds, from the shell's `lyrics_map.json`.
    QHash<QString, qreal> legacyOffsets;
    /// "artist - title" → the source the shell used to pin.
    QHash<QString, LyricProvider> legacyPins;
    QString target = u"en"_s;
    qreal globalOffset = 0.0;
    qreal wordTrim = 0.0;
    qreal lineTrim = 0.0;

    [[nodiscard]] bool enabled(LyricProvider p) const;
    void setEnabled(LyricProvider p, bool on);
    /// Move `p` to `index` in the order, keeping the enabled flags.
    void moveTo(LyricProvider p, qsizetype index);

    /// "a,b,d_c" — keys in order, `d_` for a switched-off source.
    [[nodiscard]] QString orderString() const;
    /// Merge a stored `preferredProviderList` string into the full provider list, the
    /// way the extension does: sources the string doesn't list go next to their default
    /// neighbours, Netease starts off.
    static QVector<QPair<LyricProvider, bool>> mergeOrder(const QString& stored);

    /// The sources with lyrics for a song, in the listener's order: switched-off ones left
    /// out, then any saved Musixmatch lyrics.
    [[nodiscard]] QVector<LyricProvider> available(const QVector<LyricSource>& sources) const;

    /// `choose`: the song's pin when that has lyrics, else the first source in the order.
    [[nodiscard]] LyricProvider choose(
        const QString& videoId, const QVector<LyricSource>& sources) const;

    /// The clock correction for a source: global, plus the song's own, plus the trim for
    /// its timing. Positive shows the lyrics later.
    [[nodiscard]] qreal offset(const QString& videoId, LyricProvider p, bool richsync) const;
    [[nodiscard]] qreal songOffset(const QString& videoId, LyricProvider p) const;
    void setSongOffset(const QString& videoId, LyricProvider p, qreal value);

    [[nodiscard]] bool hasPin(const QString& videoId) const;

    [[nodiscard]] QJsonObject toJson() const;
    static LyricsPrefs fromJson(const QJsonObject& o);
};

/// `shippedTranslation`: a translation the lyrics came with, in the target language,
/// matching "pt-BR" to "pt".
[[nodiscard]] QString shippedTranslation(const LyricLine& l, const QString& target);

} // namespace caelestia::shell::services
