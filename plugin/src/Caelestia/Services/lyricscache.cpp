#include "lyricscache.hpp"

#include <qcryptographichash.h>
#include <qdatetime.h>
#include <qdir.h>
#include <qfile.h>
#include <qfileinfo.h>
#include <qjsonarray.h>
#include <qjsondocument.h>
#include <qsavefile.h>
#include <QtConcurrent/QtConcurrentRun>

#include <algorithm>

namespace caelestia::shell::services {

using Qt::StringLiterals::operator""_s;

namespace {

// Version 2: drop entries written before plain LRC stopped carrying stub whole-line
// "word" parts. Loading one would reintroduce bogus word metadata.
constexpr int kVersion = 2;
constexpr int kSweepEvery = 25;

[[nodiscard]] QJsonObject syllableToJson(const LyricSyllable& s) {
    QJsonObject o;
    o.insert(u"s"_s, s.start);
    o.insert(u"e"_s, s.end);
    o.insert(u"t"_s, s.text);
    if (s.trailingSpace) {
        o.insert(u"sp"_s, true);
    }
    if (s.bg) {
        o.insert(u"bg"_s, true);
    }
    return o;
}

[[nodiscard]] LyricSyllable syllableFromJson(const QJsonObject& o) {
    LyricSyllable s;
    s.start = o.value(u"s"_s).toDouble();
    s.end = o.value(u"e"_s).toDouble();
    s.text = o.value(u"t"_s).toString();
    s.trailingSpace = o.value(u"sp"_s).toBool();
    s.bg = o.value(u"bg"_s).toBool();
    return s;
}

[[nodiscard]] QJsonArray syllablesToJson(const QVector<LyricSyllable>& v) {
    QJsonArray a;
    for (const auto& s : v) {
        a.append(syllableToJson(s));
    }
    return a;
}

[[nodiscard]] QVector<LyricSyllable> syllablesFromJson(const QJsonArray& a) {
    QVector<LyricSyllable> v;
    v.reserve(a.size());
    for (const auto& x : a) {
        v.append(syllableFromJson(x.toObject()));
    }
    return v;
}

} // namespace

QJsonObject lyricSourceToJson(const LyricSource& s) {
    QJsonObject o;
    o.insert(u"provider"_s, providerKey(s.provider));
    o.insert(u"sync"_s, static_cast<int>(s.sync));
    if (!s.language.isEmpty()) {
        o.insert(u"lang"_s, s.language);
    }
    if (!s.songwriters.isEmpty()) {
        o.insert(u"writers"_s, QJsonArray::fromStringList(s.songwriters));
    }
    if (s.hasCredit) {
        QJsonObject c;
        c.insert(u"videoId"_s, s.credit.videoId);
        c.insert(u"name"_s, s.credit.submitterName);
        c.insert(u"key"_s, s.credit.submitterKey);
        o.insert(u"credit"_s, c);
    }

    QJsonArray lines;
    for (const auto& l : s.lines) {
        QJsonObject j;
        j.insert(u"t"_s, l.time);
        j.insert(u"e"_s, l.endTime);
        j.insert(u"x"_s, l.text);
        if (!l.words.isEmpty()) {
            j.insert(u"w"_s, syllablesToJson(l.words));
        }
        if (!l.bgWords.isEmpty()) {
            j.insert(u"bw"_s, syllablesToJson(l.bgWords));
        }
        if (!l.bgText.isEmpty()) {
            j.insert(u"bx"_s, l.bgText);
        }
        if (!l.translations.isEmpty()) {
            QJsonObject tr;
            for (auto it = l.translations.begin(); it != l.translations.end(); ++it) {
                tr.insert(it.key(), it.value());
            }
            j.insert(u"tr"_s, tr);
        }
        if (!l.romanization.isEmpty()) {
            j.insert(u"ro"_s, l.romanization);
        }
        if (!l.timedRoman.isEmpty()) {
            j.insert(u"rw"_s, syllablesToJson(l.timedRoman));
        }
        if (!l.agent.isEmpty()) {
            j.insert(u"a"_s, l.agent);
        }
        if (l.oppositeTurn) {
            j.insert(u"ot"_s, true);
        }
        if (l.instrumental) {
            j.insert(u"i"_s, true);
        }
        lines.append(j);
    }
    o.insert(u"lines"_s, lines);
    return o;
}

LyricSource lyricSourceFromJson(const QJsonObject& o) {
    LyricSource s;
    LyricProvider p = LyricProvider::BLyricsSynced;
    if (providerFromKey(o.value(u"provider"_s).toString(), &p)) {
        s.provider = p;
    }
    s.sync = static_cast<LyricSync>(o.value(u"sync"_s).toInt());
    s.language = o.value(u"lang"_s).toString();
    for (const auto& w : o.value(u"writers"_s).toArray()) {
        s.songwriters.append(w.toString());
    }
    if (o.value(u"credit"_s).isObject()) {
        const QJsonObject c = o.value(u"credit"_s).toObject();
        s.hasCredit = true;
        s.credit.videoId = c.value(u"videoId"_s).toString();
        s.credit.submitterName = c.value(u"name"_s).toString();
        s.credit.submitterKey = c.value(u"key"_s).toString();
    }
    for (const auto& x : o.value(u"lines"_s).toArray()) {
        const QJsonObject j = x.toObject();
        LyricLine l;
        l.time = j.value(u"t"_s).toDouble();
        l.endTime = j.value(u"e"_s).toDouble();
        l.text = j.value(u"x"_s).toString();
        l.words = syllablesFromJson(j.value(u"w"_s).toArray());
        l.bgWords = syllablesFromJson(j.value(u"bw"_s).toArray());
        l.bgText = j.value(u"bx"_s).toString();
        const QJsonObject tr = j.value(u"tr"_s).toObject();
        for (auto it = tr.begin(); it != tr.end(); ++it) {
            l.translations.insert(it.key(), it.value().toString());
        }
        l.romanization = j.value(u"ro"_s).toString();
        l.timedRoman = syllablesFromJson(j.value(u"rw"_s).toArray());
        l.agent = j.value(u"a"_s).toString();
        l.oppositeTurn = j.value(u"ot"_s).toBool();
        l.instrumental = j.value(u"i"_s).toBool();
        s.lines.append(l);
    }
    return s;
}

LyricsDiskCache::LyricsDiskCache(QString dir)
    : m_dir(std::move(dir)) { }

void LyricsDiskCache::setDir(QString dir) {
    m_dir = std::move(dir);
}

qint64 LyricsDiskCache::ttlFoundSecs() {
    return 30LL * 24 * 60 * 60;
}

qint64 LyricsDiskCache::ttlNoneSecs() {
    return 2LL * 24 * 60 * 60;
}

QString LyricsDiskCache::pathFor(const QString& videoId) const {
    const QByteArray hash
        = QCryptographicHash::hash(videoId.toUtf8(), QCryptographicHash::Sha1).toHex().left(40);
    return m_dir + u'/' + QString::fromLatin1(hash) + u".json.z"_s;
}

bool LyricsDiskCache::load(const QString& videoId, QVector<LyricSource>* out, bool* negative,
    QString* title, QString* artist) const {
    if (m_dir.isEmpty() || videoId.isEmpty()) {
        return false;
    }
    QFile f(pathFor(videoId));
    if (!f.open(QIODevice::ReadOnly)) {
        return false;
    }
    const QByteArray raw = qUncompress(f.readAll());
    f.close();
    if (raw.isEmpty()) {
        return false;
    }
    const QJsonDocument doc = QJsonDocument::fromJson(raw);
    if (!doc.isObject()) {
        return false;
    }
    const QJsonObject o = doc.object();
    if (o.value(u"version"_s).toInt() != kVersion) {
        return false;
    }
    const qint64 saved = static_cast<qint64>(o.value(u"saved"_s).toDouble());
    const QJsonArray arr = o.value(u"sources"_s).toArray();
    const qint64 ttl = arr.isEmpty() ? ttlNoneSecs() : ttlFoundSecs();
    const qint64 now = QDateTime::currentSecsSinceEpoch();
    if (now - saved >= ttl) {
        return false;
    }
    if (negative) {
        *negative = arr.isEmpty();
    }
    if (title) {
        *title = o.value(u"title"_s).toString();
    }
    if (artist) {
        *artist = o.value(u"artist"_s).toString();
    }
    if (out) {
        out->clear();
        for (const auto& x : arr) {
            out->append(lyricSourceFromJson(x.toObject()));
        }
    }
    return true;
}

void LyricsDiskCache::store(const QString& videoId, const QString& title, const QString& artist,
    qreal duration, const QString& neteaseId, const QVector<LyricSource>& sources) {
    if (m_dir.isEmpty() || videoId.isEmpty()) {
        return;
    }
    QDir().mkpath(m_dir);

    // If writing empty sources (negative cache), check if a non-empty cache already exists on disk.
    // Never destroy valid lyrics with a negative entry due to transient errors or timeouts.
    if (sources.isEmpty()) {
        QVector<LyricSource> existing;
        if (load(videoId, &existing, nullptr, nullptr, nullptr) && !existing.isEmpty()) {
            return;
        }
    }

    QVector<LyricSource> merged = sources;
    QString storeTitle = title;
    QString storeArtist = artist;

    if (!sources.isEmpty()) {
        QVector<LyricSource> existing;
        QString exTitle;
        QString exArtist;
        if (load(videoId, &existing, nullptr, &exTitle, &exArtist) && !existing.isEmpty()) {
            if (storeTitle.isEmpty()) {
                storeTitle = exTitle;
            }
            if (storeArtist.isEmpty()) {
                storeArtist = exArtist;
            }
            for (const auto& ex : existing) {
                const auto it = std::ranges::find_if(merged, [&ex](const LyricSource& s) {
                    return s.provider == ex.provider;
                });
                if (it == merged.end()) {
                    merged.append(ex);
                } else if (static_cast<int>(ex.sync) > static_cast<int>(it->sync)) {
                    *it = ex;
                }
            }
        }
    }

    QJsonArray arr;
    for (const auto& s : merged) {
        arr.append(lyricSourceToJson(s));
    }
    QJsonObject o;
    o.insert(u"version"_s, kVersion);
    o.insert(u"saved"_s, static_cast<double>(QDateTime::currentSecsSinceEpoch()));
    o.insert(u"videoId"_s, videoId);
    o.insert(u"title"_s, storeTitle);
    o.insert(u"artist"_s, storeArtist);
    o.insert(u"duration"_s, duration);
    if (!neteaseId.isEmpty()) {
        o.insert(u"netease"_s, neteaseId);
    }
    o.insert(u"sources"_s, arr);

    const QByteArray bytes = qCompress(QJsonDocument(o).toJson(QJsonDocument::Compact), 6);
    QSaveFile f(pathFor(videoId));
    if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        return;
    }
    if (f.write(bytes) != bytes.size()) {
        f.cancelWriting();
        return;
    }
    if (f.commit()) {
        maybeSweep();
    }
}

void LyricsDiskCache::maybeSweep() {
    if (++m_writes % kSweepEvery != 0) {
        return;
    }
    // Decompressing every entry to date it must not run on the GUI thread: a sweep can
    // walk tens of megabytes, and a frame dropped mid-song is visible.
    const QString dir = m_dir;
    QtConcurrent::run([dir] {
        LyricsDiskCache cache(dir);
        cache.sweep();
    });
}

void LyricsDiskCache::sweep(qint64 capBytes) {
    if (m_dir.isEmpty()) {
        return;
    }
    QDir dir(m_dir);
    const QFileInfoList files = dir.entryInfoList({ u"*.json.z"_s }, QDir::Files, QDir::Time);
    const qint64 now = QDateTime::currentSecsSinceEpoch();
    qint64 total = 0;
    for (const QFileInfo& fi : files) {
        total += fi.size();
        bool expired = false;
        QFile f(fi.absoluteFilePath());
        if (f.open(QIODevice::ReadOnly)) {
            const QByteArray raw = qUncompress(f.readAll());
            const QJsonDocument doc = QJsonDocument::fromJson(raw);
            if (doc.isObject()) {
                const QJsonObject o = doc.object();
                const qint64 saved = static_cast<qint64>(o.value(u"saved"_s).toDouble());
                const bool empty = o.value(u"sources"_s).toArray().isEmpty();
                const qint64 ttl = empty ? ttlNoneSecs() : ttlFoundSecs();
                expired = now - saved >= ttl;
            } else {
                expired = true;
            }
        } else {
            expired = true;
        }
        if (expired) {
            QFile::remove(fi.absoluteFilePath());
            total -= fi.size();
        }
    }
    if (total <= capBytes) {
        return;
    }
    // Oldest first (`QDir::Time` above is newest first).
    for (auto it = files.crbegin(); it != files.crend() && total > capBytes; ++it) {
        if (!it->exists()) {
            continue;
        }
        if (QFile::remove(it->absoluteFilePath())) {
            total -= it->size();
        }
    }
}

} // namespace caelestia::shell::services
