#pragma once

// Lyrics for the song that's playing: every provider the better-lyrics extension has,
// the listener's order and per-song pins, per-source offsets, translations and the disk
// cache. The provider client is a port of ytm-rs `src/lyrics.rs`; the pieces it builds on
// live next to this file (parsers, stream, prefs, translation, cache).

#include <qhash.h>
#include <qjsonobject.h>
#include <qnetworkaccessmanager.h>
#include <qnetworkreply.h>
#include <qpointer.h>
#include <qset.h>
#include <qtimer.h>
#include <qvariant.h>

#include <optional>

#include "lyriccandidate.hpp"
#include "lyriccapability.hpp"
#include "lyricscache.hpp"
#include "lyricsmodel.hpp"
#include "lyricsprefs.hpp"
#include "lyricstranslate.hpp"

class QProcess;

namespace caelestia::shell::services {

class YtmRsAdapter;

class Lyrics : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(QStringList lyrics READ lyrics NOTIFY lyricsChanged)
    Q_PROPERTY(QVariantList richLines READ richLines NOTIFY lyricsChanged)
    Q_PROPERTY(bool isWordSynced READ isWordSynced NOTIFY lyricsChanged)
    Q_PROPERTY(bool hasTranslation READ hasTranslation NOTIFY lyricsChanged)
    Q_PROPERTY(bool hasRomanization READ hasRomanization NOTIFY lyricsChanged)
    Q_PROPERTY(QString lyricsLanguage READ lyricsLanguage NOTIFY lyricsChanged)
    Q_PROPERTY(QVariantMap credits READ credits NOTIFY lyricsChanged)
    Q_PROPERTY(caelestia::shell::config::LyricsBackend::Enum backend READ backend NOTIFY backendChanged)
    Q_PROPERTY(QString sourceKey READ sourceKey NOTIFY backendChanged)
    Q_PROPERTY(QString sourceLabel READ sourceLabel NOTIFY backendChanged)
    Q_PROPERTY(caelestia::shell::config::LyricsBackend::Enum preferredBackend READ preferredBackend WRITE
            setPreferredBackend NOTIFY preferredBackendChanged)
    Q_PROPERTY(QStringList providerOrder READ providerOrder WRITE setProviderOrder NOTIFY
            providerOrderChanged)
    Q_PROPERTY(QString translationTarget READ translationTarget WRITE setTranslationTarget NOTIFY
            translationTargetChanged)
    Q_PROPERTY(bool translating READ translating NOTIFY translationStateChanged)
    Q_PROPERTY(QList<caelestia::shell::services::LyricCandidate> lyricCandidates READ lyricCandidates NOTIFY
            lyricCandidatesChanged)
    Q_PROPERTY(caelestia::shell::services::LyricCandidate selectedCandidate READ selectedCandidate WRITE
            setSelectedCandidate NOTIFY selectedCandidateChanged)
    Q_PROPERTY(bool manualSource READ manualSource NOTIFY sourceStateChanged)
    Q_PROPERTY(QVariantList providerStates READ providerStates NOTIFY providerStatesChanged)
    Q_PROPERTY(bool loading READ loading NOTIFY loadingChanged)
    Q_PROPERTY(bool hasLyrics READ hasLyrics NOTIFY hasLyricsChanged)
    Q_PROPERTY(qreal offset READ offset WRITE setOffset NOTIFY offsetChanged)
    Q_PROPERTY(QString trackArtist READ trackArtist NOTIFY trackChanged)
    Q_PROPERTY(QString trackTitle READ trackTitle NOTIFY trackChanged)
    Q_PROPERTY(QString trackVideoId READ trackVideoId NOTIFY trackChanged)
    Q_PROPERTY(QString resolvedVideoId READ resolvedVideoId NOTIFY trackChanged)

public:
    explicit Lyrics(QObject* parent = nullptr);
    ~Lyrics() override;

    [[nodiscard]] QStringList lyrics() const;
    [[nodiscard]] QVariantList richLines() const;
    [[nodiscard]] bool isWordSynced() const;
    [[nodiscard]] bool hasTranslation() const;
    [[nodiscard]] bool hasRomanization() const;
    [[nodiscard]] QString lyricsLanguage() const;
    [[nodiscard]] QVariantMap credits() const;
    [[nodiscard]] LyricsBackend backend() const;
    [[nodiscard]] QString sourceKey() const;
    [[nodiscard]] QString sourceLabel() const;
    [[nodiscard]] LyricsBackend preferredBackend() const;
    void setPreferredBackend(LyricsBackend value);
    [[nodiscard]] QStringList providerOrder() const;
    void setProviderOrder(const QStringList& value);
    [[nodiscard]] QString translationTarget() const;
    void setTranslationTarget(const QString& value);
    [[nodiscard]] bool translating() const;
    [[nodiscard]] QList<LyricCandidate> lyricCandidates() const;
    [[nodiscard]] LyricCandidate selectedCandidate() const;
    void setSelectedCandidate(const LyricCandidate& value);
    [[nodiscard]] bool manualSource() const;
    [[nodiscard]] QVariantList providerStates() const;
    [[nodiscard]] bool loading() const;
    [[nodiscard]] bool hasLyrics() const;
    [[nodiscard]] qreal offset() const;
    void setOffset(qreal value);
    [[nodiscard]] QString trackArtist() const;
    [[nodiscard]] QString trackTitle() const;
    [[nodiscard]] QString trackVideoId() const;
    /// The id actually used for lookups: the session's entry for this title, not the
    /// player's (which can lag a track behind).
    [[nodiscard]] QString resolvedVideoId() const { return resolveVideoId(); }

    [[nodiscard]] Q_INVOKABLE int indexForTime(qreal time) const;
    [[nodiscard]] Q_INVOKABLE qreal timeForIndex(int index) const;
    [[nodiscard]] Q_INVOKABLE QVariantMap instrumentalGapAt(qreal time) const;

    Q_INVOKABLE void selectProvider(int backendEnum);
    /// Pick a source by its provider key ("lrclib-synced"); answers whether it is loaded.
    Q_INVOKABLE bool selectSource(const QString& key);
    Q_INVOKABLE void moveProvider(const QString& key, int index);
    Q_INVOKABLE void setProviderEnabled(const QString& key, bool on);
    Q_INVOKABLE QString lyricsAsLrc();
    Q_INVOKABLE void setTrack(const QString& artist, const QString& title, const QString& album = {},
        qreal duration = 0.0, const QString& videoId = {});
    Q_INVOKABLE void clearTrack();
    Q_INVOKABLE void refresh();

signals:
    void lyricsChanged();
    void backendChanged();
    void preferredBackendChanged();
    void providerOrderChanged();
    void translationTargetChanged();
    void translationStateChanged();
    void lyricCandidatesChanged();
    void selectedCandidateChanged();
    void sourceStateChanged();
    void providerStatesChanged();
    void loadingChanged();
    void hasLyricsChanged();
    void offsetChanged();
    void trackChanged();

private:
    void setBackend(LyricsBackend value);
    void setLoading(bool value);
    void setManualSource(bool value);
    void clearLines();
    void onYtmSessionChanged();

    void scheduleLoad();
    void doLoad();
    void cancelInFlight();
    void addSources(const QVector<LyricSource>& sources);
    void addSource(LyricSource source);
    void evaluate();
    void applySource(LyricProvider provider, bool manual);
    void setStatus(LyricProvider p, const QString& status, const QString& detail = {},
        const QString& detailExtra = {});
    [[nodiscard]] bool anyLoading() const;

    void fetchLocal();
    void fetchStream(bool retried = false);
    void mintBetterLyricsToken();
    void mintWithYtmRs();
    void refreshBetterLyricsTokenIfNeeded();
    void storeBetterLyricsJwt(const QString& jwt);
    void fetchUnison();
    void fetchLrclibSearch();
    void fetchNetease();
    void fetchNeteaseLyrics(qint64 id, quint64 capabilityToken);
    void fetchYoutube();
    void fetchLyricsPlus(int mirror = 0);
    void fetchBoiduDirect();
    void fetchPortatoDirect();

    // Capability discovery lifecycle: independent from parsing/rendering. Each fetch
    // starts a checker probe and reports its outcome; when metadata settles or a
    // provider fails temporarily the checker decides which specific lookups to repeat.
    [[nodiscard]] CapabilityIdentity capabilityIdentity() const;
    [[nodiscard]] LyricSync activeSync() const;
    [[nodiscard]] quint64 beginCapability(CapabilityEndpoint endpoint);
    void completeCapability(quint64 token, bool found, LyricSync sync = LyricSync::Unsynced);
    void failCapability(quint64 token, bool retryable = true);
    void blockCapability(quint64 token, const QString& reason);
    void requestCapabilityCheck();
    void maybeEnrichCapability(bool includeRetries = false);
    void scheduleCapabilityRetry();
    void probeCapabilityEndpoint(CapabilityEndpoint endpoint);
    void logCapabilityAssessment();
    void onTrackMetadataChanged();
    void onBetterLyricsTokenRefreshed(bool tokenStored);
    void scheduleDiskStore();
    void flushDiskStore();

    void maybeTranslate();
    void onExtras(qint64 id, const QStringList& roman, const QStringList& trans, bool complete,
        bool fromCache);

    void loadPrefs();
    void savePrefs();
    void migrateLegacyMap();
    [[nodiscard]] QString trackKey() const;
    [[nodiscard]] QString resolveVideoId() const;
    void rememberResolved(const QString& id) const;
    void forgetResolved() const;
    // A pin (and a per-song offset) is stored under whichever key was current when it
    // was set: the video id once one resolved, the title key otherwise. Look both up so
    // a track does not lose its pinned provider or its offset when the id lags.
    [[nodiscard]] std::optional<LyricProvider> pinnedProvider() const;
    [[nodiscard]] qreal offsetFor(LyricProvider provider, bool wordSynced) const;
    [[nodiscard]] QString cachedTitleFor(const QString& videoId) const;
    void rememberTitle(const QString& videoId, const QString& title) const;
    [[nodiscard]] QString bestKey() const;

    [[nodiscard]] QNetworkReply* get(const QUrl& url,
        const QVector<QPair<QByteArray, QByteArray>>& headers = {});
    [[nodiscard]] QNetworkReply* post(const QUrl& url, const QByteArray& body,
        const QVector<QPair<QByteArray, QByteArray>>& headers = {});
    void dropReply(QNetworkReply* reply);

    void onPreferredBackendConfigChanged();
    void onLyricsDirChanged();

    [[nodiscard]] static const QString& stateDir();
    [[nodiscard]] static const QString& cacheDir();
    [[nodiscard]] static QString lyricsDir();
    [[nodiscard]] static QString findLocalLyricsFile(const QString& dir, const QString& artist,
        const QString& title);

    [[nodiscard]] static QString cleanArtistQuery(const QString& artist);
    [[nodiscard]] static QString primaryArtistQuery(const QString& artist);
    [[nodiscard]] static QString cleanTitleQuery(const QString& title);
    [[nodiscard]] static QString backendKey(LyricsBackend value);
    [[nodiscard]] static QString backendLabel(LyricsBackend value);
    [[nodiscard]] static QVariantList buildRichLines(const QVector<LyricLine>& lines);

    QNetworkAccessManager* m_nam = nullptr;
    QProcess* m_authProc = nullptr;
    YtmRsAdapter* m_ytm = nullptr;
    QString m_lastStreamVideoId;
    QTimer* m_loadDebounce = nullptr;
    QTimer* m_autoGrace = nullptr;
    QTimer* m_capabilityRetry = nullptr;
    QTimer* m_cacheStoreTimer = nullptr;
    LyricCapabilityChecker m_capability;
    bool m_capabilityCheckQueued = false;
    bool m_preserveOnLoad = false;
    quint64 m_tokenGeneration = 0;
    QString m_lastCapabilityLog;

    QVector<LyricLine> m_lines;
    QStringList m_lyrics;
    QVariantList m_richLines;
    bool m_isWordSynced = false;
    bool m_hasTranslation = false;
    bool m_hasRomanization = false;
    QString m_language;

    LyricsBackend m_backend = LyricsBackend::Auto;
    LyricsBackend m_preferredBackend = LyricsBackend::Auto;
    QList<LyricCandidate> m_candidates;
    LyricCandidate m_selected;
    bool m_manualSource = false;
    bool m_loading = false;
    bool m_hasLyrics = false;
    qreal m_offset = 0.0;
    bool m_settingOffset = false;

    QString m_artist;
    QString m_title;
    QString m_album;
    qreal m_duration = 0.0;
    QString m_videoId;
    QString m_loadedKey;
    mutable QHash<QString, QString> m_idTitleCache;
    // Resolving the id reads and parses ytm-rs's whole session; it only changes with the
    // title/artist, so keep the answer instead of doing that on every lookup.
    mutable QString m_resolvedTitle;
    mutable QString m_resolvedArtist;
    mutable QString m_resolvedId;

    QVector<LyricSource> m_sources;
    LyricProvider m_active = LyricProvider::LyricsPlusSynced;
    QHash<LyricProvider, QString> m_status;
    QHash<LyricProvider, QString> m_detail;

    LyricsPrefs m_prefs;
    LyricsDiskCache m_disk;
    LyricsTranslation* m_translation = nullptr;
    qint64 m_txId = 0;
    bool m_translating = false;

    qint64 m_req = 0;
    QSet<QNetworkReply*> m_inflight;
    bool m_graceDone = false;
    bool m_wroteCache = false;
    bool m_cachedWord = false;
    qsizetype m_writtenSources = 0;
};

} // namespace caelestia::shell::services
