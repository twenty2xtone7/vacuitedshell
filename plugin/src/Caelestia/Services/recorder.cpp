#include "recorder.hpp"

#include <qdatetime.h>
#include <qdir.h>
#include <qfile.h>
#include <qfileinfo.h>
#include <qjsonarray.h>
#include <qjsondocument.h>
#include <qjsonobject.h>
#include <qloggingcategory.h>
#include <qpointer.h>
#include <qurl.h>
#include <QtConcurrent/QtConcurrentRun>

#include <caelestia/config/config.hpp>
#include <caelestia/record/record.hpp>
#include <caelestia/utils/process.hpp>

namespace caelestia::shell::services {

using Qt::StringLiterals::operator""_s;

namespace {

Q_LOGGING_CATEGORY(lcRecorder, "caelestia.services.recorder", QtInfoMsg)

constexpr int k_tickMs = 1000;

} // namespace

Recorder::Recorder(QObject* parent)
    : TickingService(k_tickMs, parent)
    , m_watcher(record::statePath()) {
    QObject::connect(&m_watcher, &utils::FileWatcher::changed, this, &Recorder::refresh);

    utils::isolateProcess(m_startProc);
    QObject::connect(&m_startProc, &QProcess::finished, this,
        [this](int exitCode, QProcess::ExitStatus exitStatus) {
            const QString region = QString::fromUtf8(m_startProc.readAllStandardOutput()).trimmed();
            const bool sound = m_pendingSound;
            m_pendingSound = false;
            setStarting(false);
            if (exitStatus == QProcess::NormalExit && exitCode == 0 && !region.isEmpty()) {
                beginRecording(region, sound);
            }
        });

    refresh();
}

Recorder::~Recorder() {
    m_startProc.disconnect(this);
    if (m_startProc.state() != QProcess::NotRunning) {
        m_startProc.kill();
        m_startProc.waitForFinished(500);
    }
}

bool Recorder::running() const {
    return m_running;
}

bool Recorder::starting() const {
    return m_starting;
}

bool Recorder::stopping() const {
    return m_stopping;
}

bool Recorder::paused() const {
    return m_paused;
}

qint64 Recorder::elapsed() const {
    return m_elapsed;
}

void Recorder::startRecording(bool region, bool sound) {
    if (m_starting || m_stopping || m_running || record::state().running) {
        return;
    }

    if (region) {
        m_pendingSound = sound;
        setStarting(true);
        m_startProc.start(u"slurp"_s, { u"-f"_s, u"%wx%h+%x+%y"_s });
        if (!m_startProc.waitForStarted(500)) {
            qCWarning(lcRecorder) << "Unable to run slurp for region recording";
            m_pendingSound = false;
            setStarting(false);
        }
        return;
    }

    setStarting(true);
    beginRecording({}, sound);
    setStarting(false);
}

void Recorder::stopRecording() {
    if (m_stopping) {
        return;
    }

    setStopping(true);
    QPointer<Recorder> self(this);
    auto future = QtConcurrent::run([self] {
        const auto output = record::stop();
        if (!self) {
            return;
        }
        QMetaObject::invokeMethod(self, [self, output] {
            if (self) {
                self->finishStop(output);
            }
        }, Qt::QueuedConnection);
    });
    Q_UNUSED(future)
}

void Recorder::togglePause() {
    (void)record::togglePause();
}

void Recorder::tick() {
    refresh();
}

void Recorder::refresh() {
    const auto state = record::state();
    const auto elapsed = state.elapsedMs / k_tickMs;

    // Tick just after each second boundary
    applyInterval(k_tickMs - static_cast<int>(state.elapsedMs % k_tickMs));

    if (state.running != m_running) {
        m_running = state.running;
        emit runningChanged();
    }
    if (state.paused != m_paused) {
        m_paused = state.paused;
        emit pausedChanged();
    }
    if (elapsed != m_elapsed) {
        m_elapsed = elapsed;
        emit elapsedChanged();
    }
}

void Recorder::setStarting(bool value) {
    if (m_starting == value) {
        return;
    }
    m_starting = value;
    emit startingChanged();
}

void Recorder::setStopping(bool value) {
    if (m_stopping == value) {
        return;
    }
    m_stopping = value;
    emit stoppingChanged();
}

void Recorder::beginRecording(const QString& region, bool sound) {
    record::Options opts;
    opts.output = outputPath();
    opts.monitor = region.isEmpty() ? u"portal"_s : QString();
    opts.region = region;
    opts.audio = sound;
    opts.fps = 0;
    opts.extraArgs = extraArgs();
    if (region.isEmpty()) {
        opts.extraArgs << u"-restore-portal-session"_s << u"yes"_s;
    }

    QDir().mkpath(QFileInfo(opts.output).absolutePath());
    if (!record::state().running) {
        QFile::remove(opts.output);
    }

    if (record::start(opts)) {
        notifyStart();
    } else {
        qCWarning(lcRecorder) << "Unable to start gpu-screen-recorder";
        utils::execDetached(u"notify-send"_s,
            { u"-a"_s, u"caelestia-cli"_s, u"-u"_s, u"critical"_s, u"Recording failed"_s,
                u"An error occurred attempting to start recorder"_s });
    }
    refresh();
}

void Recorder::finishStop(const std::optional<QString>& output) {
    if (output && QFile::exists(*output)) {
        const QString dir = config::Config::instance().paths().recordingsDir();
        QDir().mkpath(dir);
        const QString stamp = QDateTime::currentDateTime().toString(u"yyyyMMdd_HH-mm-ss"_s);
        QString dest = QDir(dir).filePath(u"recording_%1.mp4"_s.arg(stamp));
        int suffix = 1;
        while (QFile::exists(dest)) {
            dest = QDir(dir).filePath(u"recording_%1_%2.mp4"_s.arg(stamp).arg(suffix++));
        }
        if (!QFile::rename(*output, dest)) {
            qCWarning(lcRecorder) << "Unable to move recording to" << dest;
        } else {
            closeStartNotification();
            notifyStopped(dest);
        }
    }

    setStopping(false);
    refresh();
}

void Recorder::notifyStart() {
    QFile::remove(notificationIdPath());

    auto* proc = new QProcess(this);
    proc->setProgram(u"notify-send"_s);
    proc->setArguments({ u"-a"_s, u"caelestia-cli"_s, u"-p"_s, u"Recording started"_s, u"Recording..."_s });
    QObject::connect(proc, &QProcess::finished, this, [proc](int exitCode, QProcess::ExitStatus exitStatus) {
        if (exitStatus == QProcess::NormalExit && exitCode == 0) {
            const QString id = QString::fromUtf8(proc->readAllStandardOutput()).trimmed();
            if (!id.isEmpty()) {
                QFile f(notificationIdPath());
                if (f.open(QIODevice::WriteOnly)) {
                    f.write(id.toUtf8());
                }
            }
        }
        proc->deleteLater();
    });
    QObject::connect(proc, &QProcess::errorOccurred, this, [proc](QProcess::ProcessError) {
        proc->deleteLater();
    });
    proc->start();
}

void Recorder::closeStartNotification() {
    QFile f(notificationIdPath());
    if (!f.open(QIODevice::ReadOnly)) {
        return;
    }
    const QString id = QString::fromUtf8(f.readAll()).trimmed();
    f.close();
    QFile::remove(notificationIdPath());
    if (id.isEmpty()) {
        return;
    }
    utils::execDetached(u"gdbus"_s,
        { u"call"_s, u"--session"_s, u"--dest=org.freedesktop.Notifications"_s,
            u"--object-path=/org/freedesktop/Notifications"_s,
            u"--method=org.freedesktop.Notifications.CloseNotification"_s, id });
}

void Recorder::notifyStopped(const QString& path) {
    // Keep the action notification alive until the user interacts with it.
    static const QString handler = uR"sh(
path=$1
uri=$2
directory=$3

action=$(notify-send -a caelestia-cli     --action=watch=Watch     --action=open=Open     --action=delete=Delete     "Recording stopped"     "Recording saved in $path") || exit 0

case "$action" in
    watch)
        exec xdg-open "$path"
        ;;
    open)
        if ! dbus-send --session             --dest=org.freedesktop.FileManager1             --type=method_call             /org/freedesktop/FileManager1             org.freedesktop.FileManager1.ShowItems             "array:string:$uri"             "string:"; then
            exec xdg-open "$directory"
        fi
        ;;
    delete)
        rm -f -- "$path"
        ;;
esac
)sh"_s;

    const QString uri = QUrl::fromLocalFile(path).toString(QUrl::FullyEncoded);
    const QString dir = QFileInfo(path).absolutePath();
    utils::execDetached(u"sh"_s, { u"-c"_s, handler, u"sh"_s, path, uri, dir });
}

QStringList Recorder::extraArgs() {
    QStringList out;
    QFile f(config::Config::configDir() + u"/cli.json"_s);
    if (!f.open(QIODevice::ReadOnly)) {
        return out;
    }
    const auto doc = QJsonDocument::fromJson(f.readAll());
    const auto arr = doc.object().value(u"record"_s).toObject().value(u"extraArgs"_s).toArray();
    for (const auto& v : arr) {
        out << v.toString();
    }
    return out;
}

QString Recorder::outputPath() {
    return config::ConfigPaths::stateDir() + u"/record/recording.mp4"_s;
}

QString Recorder::notificationIdPath() {
    return config::ConfigPaths::stateDir() + u"/record/notifid.txt"_s;
}

} // namespace caelestia::shell::services
