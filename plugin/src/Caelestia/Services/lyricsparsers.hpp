#pragma once

// Parsers for every lyrics format the Better Lyrics extension reads, ported from
// ytm-rs `src/lyrics.rs` (`parse_lrc`, `parse_qrc`, `parse_ttml`, `parse_yrc`,
// `parse_plain`) and its credit/name helpers. Everything here is pure: no network, no
// config, no QObject — so it can be unit tested on its own.

#include <qjsonarray.h>
#include <qjsonobject.h>
#include <qstring.h>
#include <qstringlist.h>
#include <qvector.h>

#include "lyricsmodel.hpp"

namespace caelestia::shell::services {

struct TtmlResult {
    QVector<LyricLine> lines;
    bool wordSynced = false;
    QString language;
    QStringList songwriters;
};

/// `lrc_time`: `mm:ss.xx`, `h:mm:ss.xx` or seconds.
[[nodiscard]] qreal lrcTime(const QString& t);
/// `ttml_time`: `1.5s` / `2m` / `1h` / `250ms`, or `h:m:s.fff`.
[[nodiscard]] qreal ttmlTime(const QString& t);

/// `parseLRC`: line LRC, enhanced (word-by-word) LRC and `[bg: …]` background vocals.
[[nodiscard]] QVector<LyricLine> parseLrc(const QString& text, qreal songSecs);
/// `parseQRC`: QQ Music's syllable format, with its `Singer:` prefixes as agents.
[[nodiscard]] QVector<LyricLine> parseQrc(const QString& text, qreal songSecs, const QString& title,
    const QString& artist);
/// `parseTTMLContent`: Apple-style TTML with agents, background vocals, and the
/// translations and transliterations in its iTunes metadata.
[[nodiscard]] TtmlResult parseTtml(const QString& xml, qreal songSecs);
/// NetEase's word-timed `yrc`.
[[nodiscard]] QVector<LyricLine> parseYrc(const QString& text, qreal songSecs);
/// `parse_plain`: one line each, untimed.
[[nodiscard]] QVector<LyricLine> parsePlain(const QString& text);

[[nodiscard]] QStringList lrcSongwriters(const QString& text);
[[nodiscard]] QStringList qrcSongwriters(const QString& text);
[[nodiscard]] QStringList neteaseSongwriters(const QString& text);
/// `tt`: the writers named on a credit line.
[[nodiscard]] QStringList writersOn(const QString& line);
/// `yt`: a "Label: names" credit line rather than a lyric.
[[nodiscard]] bool isCreditLine(const QString& text);
/// `X`: a label that only names credits.
[[nodiscard]] bool isCreditLabel(const QString& label);

/// QRC's `LyricContent="…"` attribute, entity-decoded.
[[nodiscard]] QString qrcContent(const QString& text);

/// `jt`: Sørensen–Dice similarity of character bigrams.
[[nodiscard]] qreal similarity(const QString& a, const QString& b);

/// `netease_norm` / `netease_base`: a name for comparing, and the title before its
/// translation ("晴天" for "晴天 (Sunny Day)").
[[nodiscard]] QString neteaseNorm(const QString& name);
[[nodiscard]] QString neteaseBase(const QString& title);
/// Whether every letter of `s` is Latin (accented ones included).
[[nodiscard]] bool isLatinScript(const QString& s);

/// Names NetEase gives a song or an artist, normalised for comparing.
[[nodiscard]] QStringList neteaseNames(const QJsonObject& v);

/// ytm-rs's `app.ron` holds its playback session as one doubly-escaped JSON string, and
/// the player's own metadata can lag a track behind; this reads the queue it names.
[[nodiscard]] QString ytmSessionJson(const QString& appRon);
/// `(video id, title)` for each queued song, in order.
[[nodiscard]] QVector<QPair<QString, QString>> ytmQueue(const QString& sessionJson);
/// The queue position ytm-rs is playing (`-1` when absent).
[[nodiscard]] int ytmQueueIndex(const QString& sessionJson);

} // namespace caelestia::shell::services
