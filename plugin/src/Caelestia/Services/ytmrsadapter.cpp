#include "ytmrsadapter.hpp"

#include <qdir.h>
#include <qfile.h>
#include <qfileinfo.h>
#include <qsavefile.h>
#include <qstandardpaths.h>

#include "lyricsparsers.hpp"

namespace caelestia::shell::services {

    YtmRsAdapter::YtmRsAdapter(QObject* parent)
        : QObject(parent)
        , m_watcher(new QFileSystemWatcher(this))
        , m_sessionPath(QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation)
              + QStringLiteral("/ytm-rs/app.ron"))
        , m_tokenPath(QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation)
              + QStringLiteral("/ytm-rs/lyrics_jwt")) {
        const auto ensureWatched = [this] {
            for (const QString& path : { m_sessionPath, m_tokenPath }) {
                if (QFile::exists(path) && !m_watcher->files().contains(path)) {
                    m_watcher->addPath(path);
                }
                const QString dir = QFileInfo(path).absolutePath();
                if (QDir(dir).exists() && !m_watcher->directories().contains(dir)) {
                    m_watcher->addPath(dir);
                }
            }
        };
        ensureWatched();
        const auto changed = [this, ensureWatched](const QString&) {
            ensureWatched();
            emit sessionChanged();
        };
        connect(m_watcher, &QFileSystemWatcher::fileChanged, this, changed);
        connect(m_watcher, &QFileSystemWatcher::directoryChanged, this, changed);
    }

    bool YtmRsAdapter::available() const {
        return !executable().isEmpty() || hasSession();
    }

    bool YtmRsAdapter::hasSession() const {
        return QFile::exists(m_sessionPath);
    }

    QByteArray YtmRsAdapter::sessionBytes() const {
        QFile f(m_sessionPath);
        if (!f.open(QIODevice::ReadOnly | QIODevice::Text)) {
            return {};
        }
        return f.readAll();
    }

    QString YtmRsAdapter::sessionJson() const {
        const QByteArray bytes = sessionBytes();
        return bytes.isEmpty() ? QString() : ytmSessionJson(QString::fromUtf8(bytes));
    }

    QVector<QPair<QString, QString>> YtmRsAdapter::queue() const {
        const QString json = sessionJson();
        return json.isEmpty() ? QVector<QPair<QString, QString>>() : ytmQueue(json);
    }

    int YtmRsAdapter::queueIndex() const {
        const QString json = sessionJson();
        return json.isEmpty() ? -1 : ytmQueueIndex(json);
    }

    QString YtmRsAdapter::tokenPath() const {
        return m_tokenPath;
    }

    QString YtmRsAdapter::readSharedToken() const {
        QFile f(m_tokenPath);
        if (!f.open(QIODevice::ReadOnly | QIODevice::Text)) {
            return {};
        }
        return QString::fromUtf8(f.readAll()).trimmed();
    }

    void YtmRsAdapter::writeSharedToken(const QString& jwt) const {
        // Only mirror the token into ytm-rs's directory when that integration actually
        // exists; a standalone install must not gain an empty ~/.local/share/ytm-rs tree.
        if (!QFileInfo(m_tokenPath).dir().exists() && executable().isEmpty()) {
            return;
        }
        QDir().mkpath(QFileInfo(m_tokenPath).absolutePath());
        QSaveFile f(m_tokenPath);
        if (f.open(QIODevice::WriteOnly | QIODevice::Text)) {
            f.write(jwt.toUtf8());
            f.commit();
        }
    }

    QString YtmRsAdapter::executable() const {
        return QStandardPaths::findExecutable(QStringLiteral("ytm-rs"));
    }

    QString YtmRsAdapter::webviewProfilePath() const {
        return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation)
            + QStringLiteral("/ytm-rs/webview-lyrics");
    }

} // namespace caelestia::shell::services
