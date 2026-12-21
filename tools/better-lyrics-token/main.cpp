// Standalone Better Lyrics token minter.
//
// Loads https://lyrics.api.dacubeking.com/challenge in Qt WebEngine (the same page the
// Better Lyrics browser extension uses), waits for the Turnstile widget to post its token,
// exchanges it at /verify-turnstile inside the page session and prints the JWT:
//
//   jwt <jwt>          on success
//   failed <reason>    on failure
//
// The profile directory is passed as argv[1] so the Cloudflare cookies and the cleared
// challenge survive between runs. The window stays hidden while Turnstile passes
// invisibly (appearance=interaction-only) and is shown if Cloudflare wants a click.
//
// Reference behaviour: ytm-rs src/turnstile.rs (same bridge script and timeouts).

#include <QApplication>
#include <QDir>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMetaObject>
#include <QTimer>
#include <QVariant>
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
} // namespace

int main(int argc, char** argv) {
    QApplication app(argc, argv);
    const QString profileDir = argc > 1 ? QString::fromLocal8Bit(argv[1]) : QString();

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

    auto* page = new QWebEnginePage(profile, view);
    view->setPage(page);
    page->settings()->setAttribute(QWebEngineSettings::JavascriptEnabled, true);
    page->settings()->setAttribute(QWebEngineSettings::LocalStorageEnabled, true);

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
    auto finish = [&](const QString& line) {
        if (finished) {
            return;
        }
        finished = true;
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
                    return;
                }
                const QString token = state.at(0).toString();
                const QString res = state.at(1).toString();
                const QString err = state.at(2).toString();
                if (!res.isEmpty()) {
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
        page->runJavaScript(QStringLiteral("window.__blErr || ''"), [&](const QVariant& e) {
            const QString err = e.toString();
            finish(err.isEmpty() ? QStringLiteral("failed timeout")
                                 : QStringLiteral("failed turnstile error ") + err);
        });
    });
    giveUp.start(kGiveUpMs);

    page->load(QUrl(QString::fromLatin1(kChallenge)));
    const int rc = app.exec();
    (void)shown;
    return rc;
}