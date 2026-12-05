#pragma once

// The lyrics disk cache, ported from ytm-rs `src/lyrics_cache.rs`: one compressed file
// per song holding every source that was found, a shorter life for "no lyrics", and a
// sweep that keeps the folder under a cap by age. Anything unreadable is a miss, never
// an error.

#include <qjsonobject.h>
#include <qstring.h>
#include <qvector.h>

#include "lyricsmodel.hpp"

namespace caelestia::shell::services {

[[nodiscard]] QJsonObject lyricSourceToJson(const LyricSource& s);
[[nodiscard]] LyricSource lyricSourceFromJson(const QJsonObject& o);

class LyricsDiskCache {
public:
    LyricsDiskCache() = default;
    explicit LyricsDiskCache(QString dir);

    void setDir(QString dir);
    [[nodiscard]] QString dir() const { return m_dir; }

    /// A song's cached sources. `false` when nothing is cached (or it has expired);
    /// `negative` is set for a cached "no lyrics".
    [[nodiscard]] bool load(const QString& videoId, QVector<LyricSource>* out, bool* negative,
        QString* title = nullptr, QString* artist = nullptr) const;

    void store(const QString& videoId, const QString& title, const QString& artist, qreal duration,
        const QString& neteaseId, const QVector<LyricSource>& sources);

    /// Drop expired entries and the oldest beyond `capBytes`.
    void sweep(qint64 capBytes = 50LL * 1024 * 1024);

    static qint64 ttlFoundSecs();
    static qint64 ttlNoneSecs();

private:
    void maybeSweep();
    [[nodiscard]] QString pathFor(const QString& videoId) const;

    QString m_dir;
    int m_writes = 0;
};

} // namespace caelestia::shell::services
