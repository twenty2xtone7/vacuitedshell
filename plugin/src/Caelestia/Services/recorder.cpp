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

    if (!record::start(opts)) {
        qCWarning(lcRecorder) << "Unable to start gpu-screen-recorder";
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
        }
    }

    setStopping(false);
    refresh();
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

} // namespace caelestia::shell::services
