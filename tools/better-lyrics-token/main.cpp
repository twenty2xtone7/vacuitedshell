// Standalone Better Lyrics token minter.
//
// Loads https://lyrics.api.dacubeking.com/challenge in Qt WebEngine (the same page the
// Better Lyrics browser extension uses), waits for the Turnstile widget to post its token,
// exchanges it at /verify-turnstile inside the page session and prints the JWT:
//
//   jwt <jwt>          on success                     (stdout, last line)
//   failed <reason>    on failure                     (stdout, last line)
//
// Every step is logged to stderr as `[bl-token +<ms>] ...` (page load, JS console, widget
// events, exchange result, timeouts) so a failure is diagnosable from the shell log.
//
// The profile directory is passed as argv[1] so the Cloudflare cookies and the cleared
// challenge survive between runs. The window stays hidden while Turnstile passes
// invisibly (appearance=interaction-only) and is shown if Cloudflare wants a click.
//
// Reference behaviour: ytm-rs src/turnstile.rs (same bridge script and timeouts).

#include <QApplication>
#include <QDir>
#include <QElapsedTimer>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMetaObject>
#include <QTimer>
#include <QVariant>
#include <QWebEnginePage>
#include <QWebEngineProfile>
#include <QWebEngineScript>
#include <QWebEngineScriptCollection>
#include <QWebEngineSettings>
#include <QWebEngineView>

#include <cstdio>

namespace {
constexpr auto kChallenge = "https://lyrics.api.dacubeking.com/challenge";
constexpr auto kVerify = "https://lyrics.api.dacubeking.com/verify-turnstile";
constexpr int kShowAfterMs = 12000;
constexpr int kGiveUpMs = 120000;
constexpr int kPollMs = 250;

QElapsedTimer gClock;

void log(const QString& msg) {
    std::fprintf(stderr, "[bl-token +%lldms] %s\n", static_cast<long long>(gClock.elapsed()),
                 msg.toUtf8().constData());
    std::fflush(stderr);
}

constexpr auto kBridge = R"JS(
window.__blTok = null;
window.__blErr = null;
window.addEventListener('message', function (e) {
  if (!e.data || typeof e.data.type !== 'string') return;
  if (e.data.type === 'turnstile-token') window.__blTok = e.data.token;
  else if (e.data.type === 'turnstile-error') window.__blErr = String(e.data.error || 'error');
});
)JS";

constexpr auto kExchange = R"JS(
window.__blRes = null;
fetch('https://lyrics.api.dacubeking.com/verify-turnstile', {
  method: 'POST',
  headers: {'Content-Type': 'application/json'},
  body: JSON.stringify({token: window.__blTok}),
  credentials: 'include'
}).then(function (r) { return r.text(); })
  .then(function (t) { window.__blRes = t; })
  .catch(function (e) { window.__blRes = 'ERR ' + e; });
)JS";

/// Forwards the page's console to stderr: Turnstile logs its errors there before they
/// reach the message bridge, so a silent timeout still leaves a trace.
class LoggingPage : public QWebEnginePage {
public:
    using QWebEnginePage::QWebEnginePage;

protected:
    void javaScriptConsoleMessage(JavaScriptConsoleMessageLevel level, const QString& message,
                                  int lineNumber, const QString& sourceId) override {
        const char* tag = "info";
        if (level == WarningMessageLevel) {
            tag = "warn";
        } else if (level == ErrorMessageLevel) {
            tag = "error";
        }
        log(QStringLiteral("js[%1] %2 (%3:%4)")
                .arg(QLatin1StringView(tag), message, sourceId.section(u'/', -1), QString::number(lineNumber)));
    }
};
} // namespace

int main(int argc, char** argv) {
    gClock.start();
    QApplication app(argc, argv);
    const QString profileDir = argc > 1 ? QString::fromLocal8Bit(argv[1]) : QString();
    log(QStringLiteral("start challenge=%1 profile=%2 webengine=%3")
            .arg(QLatin1StringView(kChallenge), profileDir.isEmpty() ? QStringLiteral("<default>") : profileDir,
                 QLatin1StringView(qVersion())));

    auto* view = new QWebEngineView();
    view->resize(360, 160);
    view->setWindowTitle(QStringLiteral("Better Lyrics verification"));

    QWebEngineProfile* profile = QWebEngineProfile::defaultProfile();
    if (!profileDir.isEmpty()) {
        QDir().mkpath(profileDir);
        profile = new QWebEngineProfile(QStringLiteral("better-lyrics"), &app);
        profile->setPersistentStoragePath(profileDir);
        profile->setCachePath(profileDir + QStringLiteral("/cache"));
        profile->setPersistentCookiesPolicy(QWebEngineProfile::ForcePersistentCookies);
    }

    auto* page = new LoggingPage(profile, view);
    view->setPage(page);
    page->settings()->setAttribute(QWebEngineSettings::JavascriptEnabled, true);
    page->settings()->setAttribute(QWebEngineSettings::LocalStorageEnabled, true);

    QObject::connect(page, &QWebEnginePage::loadStarted, page, [&] { log(QStringLiteral("load started")); });
    QObject::connect(page, &QWebEnginePage::loadProgress, page,
        [&](int progress) { log(QStringLiteral("load progress %1%").arg(progress)); });
    QObject::connect(page, &QWebEnginePage::loadFinished, page, [&](bool ok) {
        log(QStringLiteral("load finished ok=%1 url=%2 title=\"%3\"")
                .arg(ok ? QStringLiteral("true") : QStringLiteral("false"), page->url().toString(), page->title()));
    });
    QObject::connect(page, &QWebEnginePage::renderProcessTerminated, page,
        [&](QWebEnginePage::RenderProcessTerminationStatus status, int code) {
            log(QStringLiteral("render process terminated status=%1 exit=%2").arg(status).arg(code));
        });
    QObject::connect(page, &QWebEnginePage::authenticationRequired, page, [&](const QUrl& url, QAuthenticator*) {
        log(QStringLiteral("authentication required for %1").arg(url.toString()));
    });

    QWebEngineScript bridge;
    bridge.setName(QStringLiteral("better-lyrics-bridge"));
    bridge.setInjectionPoint(QWebEngineScript::DocumentCreation);
    bridge.setWorldId(QWebEngineScript::MainWorld);
    bridge.setRunsOnSubFrames(true);
    bridge.setSourceCode(QString::fromLatin1(kBridge));
    page->scripts().insert(bridge);

    bool shown = false;
    bool finished = false;
    bool exchanging = false;
    bool sawToken = false;
    bool sawError = false;
    auto finish = [&](const QString& line) {
        if (finished) {
            return;
        }
        finished = true;
        log(QStringLiteral("result: %1").arg(line.left(120)));
        std::printf("%s\n", line.toUtf8().constData());
        std::fflush(stdout);
        QCoreApplication::quit();
    };

    QTimer poll;
    poll.setInterval(kPollMs);
    QObject::connect(&poll, &QTimer::timeout, page, [&, page] {
        if (finished) {
            return;
        }
        page->runJavaScript(QStringLiteral("[window.__blTok || '', window.__blRes || '', window.__blErr || '']"),
            [&, page](const QVariant& value) {
                if (finished) {
                    return;
                }
                const QVariantList state = value.toList();
                if (state.size() < 3) {
                    log(QStringLiteral("poll returned unusable state size=%1").arg(state.size()));
                    return;
                }
                const QString token = state.at(0).toString();
                const QString res = state.at(1).toString();
                const QString err = state.at(2).toString();
                if (!token.isEmpty() && !sawToken) {
                    sawToken = true;
                    log(QStringLiteral("turnstile token received (len %1)").arg(token.size()));
                }
                if (!err.isEmpty() && !sawError) {
                    sawError = true;
                    log(QStringLiteral("turnstile error event: %1").arg(err));
                }
                if (!res.isEmpty()) {
                    log(QStringLiteral("exchange response (%1 bytes): %2").arg(res.size()).arg(res.left(300)));
                    const QJsonObject obj = QJsonDocument::fromJson(res.toUtf8()).object();
                    const QString jwt = obj.value(QStringLiteral("jwt")).toString();
                    finish(jwt.isEmpty() ? QStringLiteral("failed verify-turnstile: ") + res.left(200)
                                         : QStringLiteral("jwt ") + jwt);
                    return;
                }
                if (token.isEmpty()) {
                    return;
                }
                if (!exchanging) {
                    exchanging = true;
                    log(QStringLiteral("exchanging token at %1").arg(QLatin1StringView(kVerify)));
                    page->runJavaScript(QString::fromLatin1(kExchange));
                }
            });
    });
    poll.start();

    QTimer showTimer;
    showTimer.setSingleShot(true);
    QObject::connect(&showTimer, &QTimer::timeout, view, [&] {
        if (!finished) {
            shown = true;
            log(QStringLiteral("no token after %1 ms, showing the verification window").arg(kShowAfterMs));
            view->show();
            view->raise();
        }
    });
    showTimer.start(kShowAfterMs);

    QTimer giveUp;
    giveUp.setSingleShot(true);
    QObject::connect(&giveUp, &QTimer::timeout, &app, [&, page] {
        if (finished) {
            return;
        }
        log(QStringLiteral("giving up after %1 ms (shown=%2)")
                .arg(kGiveUpMs)
                .arg(shown ? QStringLiteral("true") : QStringLiteral("false")));
        page->runJavaScript(QStringLiteral("window.__blErr || ''"), [&](const QVariant& e) {
            const QString err = e.toString();
            finish(err.isEmpty() ? QStringLiteral("failed timeout")
                                 : QStringLiteral("failed turnstile error ") + err);
        });
    });
    giveUp.start(kGiveUpMs);

    page->load(QUrl(QString::fromLatin1(kChallenge)));
    const int rc = app.exec();
    log(QStringLiteral("exit %1").arg(rc));
    (void)shown;
    return rc;
}