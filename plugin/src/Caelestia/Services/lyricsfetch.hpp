#pragma once

// Turning the providers' answers into `LyricSource`s: the Better Lyrics SSE stream
// (`from_stream`), Unison (`from_unison`), NetEase (`netease_lyrics`,
// `netease_matches`) and LRCLib (`from_lrclib`, `from_lrclib_original`), ported from
// ytm-rs `src/lyrics.rs`. Pure functions — tests can feed them captured payloads.

#include <qjsonarray.h>
#include <qjsonobject.h>
#include <qstring.h>
#include <qvector.h>

#include "lyricsmodel.hpp"

namespace caelestia::shell::services {

/// The song a stream's results belong to, once its `metadata` event has been read.
struct StreamContext {
    QString title;
    QString artist;
    qreal durationSecs = 0.0;
};

/// Every provider's lyrics out of a complete SSE response (`from_stream`).
[[nodiscard]] QVector<LyricSource> sourcesFromStream(const QString& body, StreamContext* ctx);

/// Whether a stream is a clean Better Lyrics answer: one with its `metadata` or `done`
/// event, and no `error` event. An error or rate-limit payload also comes back as a 200,
/// and would read as "no lyrics".
[[nodiscard]] bool streamClean(const QString& body);

/// A Unison answer (`from_unison`): TTML, LRC or plain text.
[[nodiscard]] QVector<LyricSource> sourcesFromUnison(
    const QJsonObject& data, const QString& videoId, qreal durationSecs);

/// The NetEase recordings that are this song, best first (`netease_matches`).
[[nodiscard]] QVector<qint64> neteaseMatches(
    const QJsonArray& songs, const QString& title, const QString& artist, qreal durationSecs);

/// NetEase's lyrics in every timing it has (`netease_lyrics`).
[[nodiscard]] QVector<LyricSource> sourcesFromNetease(const QJsonObject& lyricV1, qreal songSecs);

/// The query NetEase is searched with: the title before its translation, then the artist.
[[nodiscard]] QString neteaseSearchQuery(const QString& title, const QString& artist);

/// The best of LRCLib's search hits for a song `durationSecs` long (`from_lrclib`).
[[nodiscard]] QVector<LyricSource> sourcesFromLrclib(const QJsonArray& hits, qreal durationSecs);

/// A speed-edited song's lyrics from its original's LRCLib sheet, retimed
/// (`from_lrclib_original`). `durationSecs` is the edit's length.
[[nodiscard]] QVector<LyricSource> sourcesFromLrclibOriginal(const QJsonArray& hits,
    const QString& title, const QString& artist, qreal durationSecs);

/// Whether a song's title marks a speed edit, and which one (`original_title`).
[[nodiscard]] bool isSpeedEditedTitle(const QString& title);
/// The original's title, for a speed-edited one.
[[nodiscard]] QString originalTitleOf(const QString& title);

} // namespace caelestia::shell::services
