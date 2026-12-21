#pragma once

#include <qfilesystemwatcher.h>
#include <qobject.h>
#include <qpair.h>
#include <qstring.h>
#include <qvector.h>

// Optional integration with ytm-rs. The lyrics service only talks to this adapter:
// everything that reads ytm-rs's session file, shared token, webview profile or binary
// lives here, and every call degrades to "not available" when ytm-rs is absent, so the
// shell keeps working standalone with MPRIS metadata and the internal providers.
namespace caelestia::shell::services {

    class YtmRsAdapter : public QObject {
        Q_OBJECT

    public:
        explicit YtmRsAdapter(QObject* parent = nullptr);

        [[nodiscard]] bool available() const;
        [[nodiscard]] bool hasSession() const;
        [[nodiscard]] QByteArray sessionBytes() const;
        [[nodiscard]] QString sessionJson() const;
        [[nodiscard]] QVector<QPair<QString, QString>> queue() const;
        [[nodiscard]] int queueIndex() const;

        [[nodiscard]] QString tokenPath() const;
        [[nodiscard]] QString readSharedToken() const;
        void writeSharedToken(const QString& jwt) const;

        [[nodiscard]] QString executable() const;
        [[nodiscard]] QString webviewProfilePath() const;

    signals:
        void sessionChanged();

    private:
        QFileSystemWatcher* m_watcher = nullptr;
        QString m_sessionPath;
        QString m_tokenPath;
    };

} // namespace caelestia::shell::services
