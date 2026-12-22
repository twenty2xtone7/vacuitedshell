#pragma once

#include <qprocess.h>
#include <qqmlintegration.h>

#include <optional>

#include <caelestia/utils/filewatcher.hpp>

#include "tickingservice.hpp"

namespace caelestia::shell::services {

class Recorder : public TickingService {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(bool running READ running NOTIFY runningChanged)
    Q_PROPERTY(bool starting READ starting NOTIFY startingChanged)
    Q_PROPERTY(bool stopping READ stopping NOTIFY stoppingChanged)
    Q_PROPERTY(bool paused READ paused NOTIFY pausedChanged)
    Q_PROPERTY(qint64 elapsed READ elapsed NOTIFY elapsedChanged)

public:
    explicit Recorder(QObject* parent = nullptr);
    ~Recorder() override;

    [[nodiscard]] bool running() const;
    [[nodiscard]] bool starting() const;
    [[nodiscard]] bool stopping() const;
    [[nodiscard]] bool paused() const;
    [[nodiscard]] qint64 elapsed() const;

    Q_INVOKABLE void startRecording(bool region = false, bool sound = false);
    Q_INVOKABLE void stopRecording();
    Q_INVOKABLE static void togglePause();

signals:
    void runningChanged();
    void startingChanged();
    void stoppingChanged();
    void pausedChanged();
    void elapsedChanged();

protected:
    void tick() override;

private:
    void refresh();
    void setStarting(bool value);
    void setStopping(bool value);
    void beginRecording(const QString& region, bool sound);
    void finishStop(const std::optional<QString>& output);
    void notifyStart();
    void closeStartNotification();
    static void notifyStopped(const QString& path);
    [[nodiscard]] static QStringList extraArgs();
    [[nodiscard]] static QString outputPath();
    [[nodiscard]] static QString notificationIdPath();

    utils::FileWatcher m_watcher;
    QProcess m_startProc;
    bool m_running = false;
    bool m_starting = false;
    bool m_stopping = false;
    bool m_paused = false;
    bool m_pendingSound = false;
    qint64 m_elapsed = 0;
};

} // namespace caelestia::shell::services
