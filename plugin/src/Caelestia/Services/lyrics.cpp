#include "lyrics.hpp"
#include "ytmrsadapter.hpp"

#include <qcryptographichash.h>
#include <qdatetime.h>
#include <qdir.h>
#include <qprocess.h>
#include <qfile.h>
#include <qelapsedtimer.h>
#include <qfileinfo.h>
#include <qloggingcategory.h>
#include <qjsondocument.h>
#include <qjsonarray.h>
#include <qregularexpression.h>
#include <qsavefile.h>
#include <qstandardpaths.h>
#include <qurlquery.h>

#include <QtConcurrent/QtConcurrentRun>

#include <algorithm>
#include <cmath>
#include <functional>

#include "config/rootnodes.hpp"
#include "config/serviceconfig.hpp"
#include "config/userpaths.hpp"
#include "lyricsfetch.hpp"
#include "lyricsparsers.hpp"

namespace {

Q_LOGGING_CATEGORY(lcLyrics, "caelestia.lyrics", QtInfoMsg)

constexpr int k_loadDebounceMs = 50;
constexpr int k_autoGraceMs = 900;
constexpr int k_transferTimeoutMs = 10000;
constexpr qreal k_indexFudge = 0.1;

const QString kBetterLyricsApi = QStringLiteral("https://lyrics.api.dacubeking.com/");
const QString kUnisonApi = QStringLiteral("https://unison.betterlyrics.org/lyrics");
const QString kNetEaseApi = QStringLiteral("https://music.163.com");
const QString kLrclibApi = QStringLiteral("https://lrclib.net/api");
const QString kBoiduApi = QStringLiteral("https://lyrics-api.boidu.dev");
const QString kYtMusicApi = QStringLiteral("https://music.youtube.com/youtubei/v1/");

// The InnerTube key the web player ships; it is public and long-lived.
const QString kInnerTubeKey = QStringLiteral("AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8");
const QString kInnerTubeContext = QStringLiteral(
    R"({"client":{"clientName":"WEB_REMIX","clientVersion":"1.20240101.00.00","hl":"en","gl":"US"}})");

} // namespace

namespace caelestia::shell::services {

using Qt::StringLiterals::operator""_s;
using Qt::StringLiterals::operator""_ba;

namespace {

[[nodiscard]] bool sameSyllables(const QVector<LyricSyllable>& a, const QVector<LyricSyllable>& b) {
    if (a.size() != b.size()) {
        return false;
    }
    for (qsizetype i = 0; i < a.size(); ++i) {
        const auto& x = a.at(i);
        const auto& y = b.at(i);
        if (std::abs(x.start - y.start) > 1e-9 || std::abs(x.end - y.end) > 1e-9
            || x.text != y.text || x.trailingSpace != y.trailingSpace || x.bg != y.bg) {
            return false;
        }
    }
    return true;
}

[[nodiscard]] bool sameLyrics(const QVector<LyricLine>& a, const QVector<LyricLine>& b) {
    if (a.size() != b.size()) {
        return false;
    }
    for (qsizetype i = 0; i < a.size(); ++i) {
        const auto& x = a.at(i);
        const auto& y = b.at(i);
        if (std::abs(x.time - y.time) > 1e-9 || std::abs(x.endTime - y.endTime) > 1e-9
            || x.text != y.text || x.bgText != y.bgText || x.translation != y.translation
            || x.translations != y.translations || x.romanization != y.romanization
            || x.agent != y.agent || x.oppositeTurn != y.oppositeTurn
            || x.instrumental != y.instrumental || !sameSyllables(x.words, y.words)
            || !sameSyllables(x.bgWords, y.bgWords) || !sameSyllables(x.timedRoman, y.timedRoman)) {
            return false;
        }
    }
    return true;
}

[[nodiscard]] LyricsBackend backendFor(LyricProvider p) {
    switch (p) {
    case LyricProvider::LocalFile:
        return LyricsBackend::Local;
    case LyricProvider::BLyricsRich:
    case LyricProvider::BLyricsSynced:
        return LyricsBackend::Boidu;
    case LyricProvider::UnisonRich:
    case LyricProvider::UnisonWord:
    case LyricProvider::UnisonSynced:
    case LyricProvider::UnisonPlain:
        return LyricsBackend::Unison;
    case LyricProvider::BinimumRich:
    case LyricProvider::BinimumSynced:
        return LyricsBackend::BiniLyrics;
    case LyricProvider::PortatoRich:
        return LyricsBackend::Portato;
    case LyricProvider::LyricsPlusSynced:
        return LyricsBackend::LyricsPlus;
    case LyricProvider::NeteaseWord:
    case LyricProvider::NeteaseSynced:
    case LyricProvider::NeteasePlain:
        return LyricsBackend::NetEase;
    case LyricProvider::LrclibSynced:
    case LyricProvider::LrclibPlain:
        return LyricsBackend::LRCLIB;
    case LyricProvider::LegatoSynced:
        return LyricsBackend::Legato;
    case LyricProvider::OriginalRetimed:
        return LyricsBackend::OriginalRetimed;
    case LyricProvider::YoutubePlain:
        return LyricsBackend::Youtube;
    case LyricProvider::MusixmatchSaved:
        return LyricsBackend::Auto;
    }
    return LyricsBackend::Auto;
}

[[nodiscard]] QVector<LyricProvider> familyProviders(LyricsBackend b) {
    QVector<LyricProvider> out;
    for (const LyricProvider p : allProviders()) {
        if (backendFor(p) == b) {
            out.append(p);
        }
    }
    return out;
}

[[nodiscard]] LyricProvider familyDefault(LyricsBackend b) {
    switch (b) {
    case LyricsBackend::Local:
        return LyricProvider::LocalFile;
    case LyricsBackend::Boidu:
        return LyricProvider::BLyricsRich;
    case LyricsBackend::Unison:
        return LyricProvider::UnisonSynced;
    case LyricsBackend::BiniLyrics:
        return LyricProvider::BinimumRich;
    case LyricsBackend::Portato:
        return LyricProvider::PortatoRich;
    case LyricsBackend::LyricsPlus:
        return LyricProvider::LyricsPlusSynced;
    case LyricsBackend::NetEase:
        return LyricProvider::NeteaseSynced;
    case LyricsBackend::LRCLIB:
        return LyricProvider::LrclibSynced;
    case LyricsBackend::Legato:
        return LyricProvider::LegatoSynced;
    case LyricsBackend::OriginalRetimed:
        return LyricProvider::OriginalRetimed;
    case LyricsBackend::Youtube:
        return LyricProvider::YoutubePlain;
    case LyricsBackend::Auto:
    default:
        return LyricProvider::BLyricsRich;
    }
}

[[nodiscard]] QString syncTypeString(LyricSync s) {
    switch (s) {
    case LyricSync::Syllable:
    case LyricSync::Word:
        return u"word"_s;
    case LyricSync::Line:
        return u"line"_s;
    case LyricSync::Unsynced:
    default:
        return u"none"_s;
    }
}

[[nodiscard]] QVector<QPair<QByteArray, QByteArray>> netEaseHeaders() {
    return {
        { QByteArrayLiteral("Referer"), QByteArrayLiteral("https://music.163.com/") },
        { QByteArrayLiteral("User-Agent"),
            QByteArrayLiteral("Mozilla/5.0 (X11; Linux x86_64; rv:120.0) Gecko/20100101 Firefox/120.0") },
    };
}

/// A title stripped to what identifies a song: case, spacing and punctuation differ
/// between a player's metadata and its cache entry.
[[nodiscard]] QString normaliseTitle(const QString& title) {
    QString out;
    out.reserve(title.size());
    for (const QChar c : title) {
        if (c.isLetterOrNumber()) {
            out.append(c.toLower());
        }
    }
    return out;
}

[[nodiscard]] QString normaliseArtist(const QString& artist) {
    QString a = artist;
    static const QRegularExpression k_feat(
        uR"(\s*[\(\[]\s*(feat\.?|ft\.?|with)\s[^\)\]]*[\)\]])"_s,
        QRegularExpression::CaseInsensitiveOption);
    a.remove(k_feat);
    static const QRegularExpression k_topic(uR"(\s*-\s*Topic\s*$)"_s);
    a.remove(k_topic);
    return a.trimmed();
}

/// The renderer's word groups: a syllable list split where a syllable carries a space.
[[nodiscard]] QVariantList groupVariant(const QVector<LyricSyllable>& syllables) {
    QVariantList groups;
    QVariantList current;
    QString text;
    qreal start = 0.0;
    qreal end = 0.0;

    const auto flush = [&](bool trailingSpace) {
        if (current.isEmpty()) {
            return;
        }
        QVariantMap g;
        g.insert(u"text"_s, text);
        g.insert(u"start"_s, start);
        g.insert(u"end"_s, end);
        g.insert(u"trailingSpace"_s, trailingSpace);
        g.insert(u"syllables"_s, current);
        groups.append(g);
        current.clear();
        text.clear();
    };

    for (const auto& s : syllables) {
        if (current.isEmpty()) {
            start = s.start;
        }
        end = s.end;
        text += s.text;
        QVariantMap sm;
        sm.insert(u"text"_s, s.text);
        sm.insert(u"start"_s, s.start);
        sm.insert(u"end"_s, s.end);
        current.append(sm);
        if (s.trailingSpace) {
            flush(true);
        }
    }
    flush(false);
    return groups;
}

} // namespace

Lyrics::Lyrics(QObject* parent)
    : QObject(parent)
    , m_nam(new QNetworkAccessManager(this))
    , m_loadDebounce(new QTimer(this))
    , m_autoGrace(new QTimer(this))
    , m_capabilityRetry(new QTimer(this))
    , m_cacheStoreTimer(new QTimer(this))
    , m_translation(new LyricsTranslation(this)) {
    m_loadDebounce->setSingleShot(true);
    m_loadDebounce->setInterval(k_loadDebounceMs);
    connect(m_loadDebounce, &QTimer::timeout, this, &Lyrics::doLoad);

    m_autoGrace->setSingleShot(true);
    m_autoGrace->setInterval(k_autoGraceMs);
    connect(m_autoGrace, &QTimer::timeout, this, [this] {
        m_graceDone = true;
        evaluate();
    });

    m_capabilityRetry->setSingleShot(true);
    m_capabilityRetry->setInterval(1200);
    connect(m_capabilityRetry, &QTimer::timeout, this, [this] {
        maybeEnrichCapability(true);
        scheduleCapabilityRetry();
    });

    m_cacheStoreTimer->setSingleShot(true);
    m_cacheStoreTimer->setInterval(350);
    connect(m_cacheStoreTimer, &QTimer::timeout, this, &Lyrics::flushDiskStore);

    connect(m_translation, &LyricsTranslation::ready, this, &Lyrics::onExtras);

    // A stall on the GUI thread is what "the shell froze" looks like from here; record
    // how long it was and when, so a freeze can be tied to the work that caused it.
    auto* heartbeat = new QTimer(this);
    heartbeat->setInterval(500);
    auto* clock = new QElapsedTimer();
    clock->start();
    connect(heartbeat, &QTimer::timeout, this, [this, clock, previous = qint64(0)]() mutable {
        const qint64 now = clock->elapsed();
        // Only judge stalls once a track is loaded: the first seconds of shell startup
        // (QML load, images, shader compilation) are not a freeze of the lyrics view.
        if (now > 15000 && m_loading && now - previous > 2000) {
            qCWarning(lcLyrics) << "GUI thread stalled for" << now - previous << "ms";
        }
        previous = now;
    });
    heartbeat->start();

    m_translation->setCacheDir(stateDir() + u"/translations"_s);
    m_disk.setDir(cacheDir() + u"/lyrics"_s);

    // Optional ytm-rs adapter: it owns every session/token/binary path detail and
    // degrades to "not available" when ytm-rs is absent, so the service keeps working
    // standalone with MPRIS metadata and the internal providers.
    m_ytm = new YtmRsAdapter(this);
    connect(m_ytm, &YtmRsAdapter::sessionChanged, this, &Lyrics::onYtmSessionChanged);

    // Refresh an expiring Better Lyrics token before the first track needs it, so the
    // stream does not answer 403 and fall back to a coarser provider while the Turnstile
    // window (10-15 s) is solved.
    QTimer::singleShot(4000, this, &Lyrics::refreshBetterLyricsTokenIfNeeded);

    const auto* cfg = config::ConfigSingleton::instance();
    const auto* svcCfg = cfg->services();
    const auto* paths = cfg->paths();

    loadPrefs();
    m_preferredBackend = svcCfg->lyricsBackend();

    connect(svcCfg, &config::ServiceConfig::lyricsBackendChanged, this,
        &Lyrics::onPreferredBackendConfigChanged);
    connect(svcCfg, &config::ServiceConfig::lyricsProviderOrderChanged, this, [this] {
        const QString stored = config::ConfigSingleton::instance()->services()->lyricsProviderOrder();
        if (stored.isEmpty()) {
            return;
        }
        const auto merged = LyricsPrefs::mergeOrder(stored);
        if (merged == m_prefs.order) {
            return;
        }
        m_prefs.order = merged;
        savePrefs();
        emit providerOrderChanged();
        emit providerStatesChanged();
        scheduleLoad();
    });
    connect(paths, &config::UserPaths::lyricsDirChanged, this, &Lyrics::onLyricsDirChanged);
}

Lyrics::~Lyrics() {
    cancelInFlight();
    if (m_authProc) {
        m_authProc->kill();
        m_authProc->waitForFinished(500);
        delete m_authProc;
        m_authProc = nullptr;
    }
}

QStringList Lyrics::lyrics() const {
    return m_lyrics;
}

QVariantList Lyrics::richLines() const {
    return m_richLines;
}

bool Lyrics::isWordSynced() const {
    return m_isWordSynced;
}

bool Lyrics::hasTranslation() const {
    return m_hasTranslation;
}

bool Lyrics::hasRomanization() const {
    return m_hasRomanization;
}

QString Lyrics::lyricsLanguage() const {
    return m_language;
}

QVariantMap Lyrics::credits() const {
    QVariantMap out;
    const auto it = std::ranges::find_if(
        m_sources, [this](const LyricSource& s) { return s.provider == m_active; });
    if (it == m_sources.end()) {
        return out;
    }
    out.insert(u"provider"_s, providerLabel(it->provider));
    out.insert(u"key"_s, providerKey(it->provider));
    out.insert(u"language"_s, it->language);
    out.insert(u"songwriters"_s, it->songwriters);
    out.insert(u"unisonVideoId"_s, it->credit.videoId);
    out.insert(u"unisonSubmitter"_s, it->credit.submitterName);
    out.insert(u"sync"_s, syncTypeString(it->sync));
    return out;
}

LyricsBackend Lyrics::backend() const {
    return m_backend;
}

QString Lyrics::sourceKey() const {
    return providerKey(m_active);
}

QString Lyrics::sourceLabel() const {
    return providerLabel(m_active);
}

LyricsBackend Lyrics::preferredBackend() const {
    return m_preferredBackend;
}

void Lyrics::setPreferredBackend(LyricsBackend value) {
    if (m_preferredBackend == value) {
        return;
    }
    m_preferredBackend = value;
    emit preferredBackendChanged();
    config::ConfigSingleton::instance()->services()->set_lyricsBackend(value);
    if (!m_sources.isEmpty()) {
        evaluate();
    }
    scheduleLoad();
}

QStringList Lyrics::providerOrder() const {
    return m_prefs.orderString().split(u',', Qt::SkipEmptyParts);
}

void Lyrics::setProviderOrder(const QStringList& value) {
    const auto merged = LyricsPrefs::mergeOrder(value.join(u','));
    if (merged == m_prefs.order) {
        return;
    }
    m_prefs.order = merged;
    savePrefs();
    emit providerOrderChanged();
    emit providerStatesChanged();
    // A source may have just been switched on and never been asked for.
    scheduleLoad();
}

QString Lyrics::translationTarget() const {
    return m_prefs.target;
}

void Lyrics::setTranslationTarget(const QString& value) {
    const QString target = value.trimmed().isEmpty() ? u"en"_s : value.trimmed();
    if (target == m_prefs.target) {
        return;
    }
    m_prefs.target = target;
    savePrefs();
    emit translationTargetChanged();
    if (!m_sources.isEmpty()) {
        applySource(m_active, false);
    }
}

bool Lyrics::translating() const {
    return m_translating;
}

QList<LyricCandidate> Lyrics::lyricCandidates() const {
    return m_candidates;
}

LyricCandidate Lyrics::selectedCandidate() const {
    return m_selected;
}

void Lyrics::setSelectedCandidate(const LyricCandidate& value) {
    if (m_selected == value) {
        return;
    }
    m_selected = value;
    emit selectedCandidateChanged();
    if (!value.isValid()) {
        return;
    }
    LyricProvider p = LyricProvider::BLyricsSynced;
    if (!providerFromKey(value.id(), &p)) {
        const auto family = familyProviders(value.backend());
        p = family.isEmpty() ? LyricProvider::BLyricsSynced : family.first();
    }
    applySource(p, true);
}

bool Lyrics::manualSource() const {
    return m_manualSource;
}

QVariantList Lyrics::providerStates() const {
    QVariantList list;

    // One row per source family, in the listener's order, showing its best loaded source.
    QVector<LyricsBackend> seen;
    for (const auto& [p, on] : m_prefs.order) {
        const LyricsBackend family = backendFor(p);
        if (family == LyricsBackend::Auto || seen.contains(family)) {
            continue;
        }
        seen.append(family);

        LyricProvider best = p;
        QString status = on ? u"idle"_s : u"off"_s;
        QString detail;
        LyricSync sync = LyricSync::Unsynced;
        // The family may be loading as one timing and ready as another.
        bool familyLoading = false;
        for (auto it = m_status.begin(); it != m_status.end(); ++it) {
            if (backendFor(it.key()) != family) {
                continue;
            }
            if (it.value() == u"loading"_s) {
                familyLoading = true;
            }
            if (status == u"idle"_s || status == u"off"_s) {
                status = it.value();
                detail = m_detail.value(it.key());
            }
            if (it.value() == u"error"_s || it.value() == u"not_found"_s) {
                status = it.value();
                detail = m_detail.value(it.key());
            }
        }
        if (familyLoading) {
            status = u"loading"_s;
        }
        bool hasTr = false;
        bool hasRo = false;
        for (const auto& s : m_sources) {
            if (backendFor(s.provider) != family || !usable(s)) {
                continue;
            }
            best = s.provider;
            status = u"ready"_s;
            sync = s.sync;
            detail = providerLabel(s.provider);
            hasTr = std::ranges::any_of(s.lines, [](const LyricLine& l) {
                return !l.translations.isEmpty() || !l.translation.isEmpty();
            });
            hasRo = std::ranges::any_of(
                s.lines, [](const LyricLine& l) { return !l.romanization.isEmpty(); });
            break;
        }
        if (!on && status == u"ready"_s) {
            status = u"off"_s;
        }

        QVariantMap item;
        item.insert(u"backend"_s, static_cast<int>(family));
        item.insert(u"key"_s, providerKey(best));
        item.insert(u"label"_s, backendLabel(family));
        item.insert(u"sublabel"_s, detail.isEmpty() ? providerLabel(best) : detail);
        item.insert(u"status"_s, status);
        item.insert(u"syncType"_s, status == u"ready"_s ? syncTypeString(sync) : u"none"_s);
        item.insert(u"granularity"_s, static_cast<int>(sync));
        item.insert(u"hasTranslation"_s, hasTr);
        item.insert(u"hasRomanization"_s, hasRo);
        item.insert(u"active"_s, m_hasLyrics && backendFor(m_active) == family);
        list.append(item);
    }
    return list;
}

bool Lyrics::loading() const {
    return m_loading;
}

bool Lyrics::hasLyrics() const {
    return m_hasLyrics;
}

qreal Lyrics::offset() const {
    return m_offset;
}

void Lyrics::setOffset(qreal value) {
    if (qFuzzyCompare(m_offset + 1.0, value + 1.0)) {
        return;
    }
    const QString id = bestKey();
    m_prefs.setSongOffset(id, m_active,
        value - m_prefs.globalOffset - (m_isWordSynced ? m_prefs.wordTrim : m_prefs.lineTrim));
    m_offset = value;
    savePrefs();
    emit offsetChanged();
}

QString Lyrics::trackArtist() const {
    return m_artist;
}

QString Lyrics::trackTitle() const {
    return m_title;
}

QString Lyrics::trackVideoId() const {
    return m_videoId;
}

int Lyrics::indexForTime(qreal time) const {
    if (m_lines.isEmpty()) {
        return -1;
    }
    const qreal target = time - m_offset + k_indexFudge;
    qsizetype lo = 0;
    qsizetype hi = m_lines.size();
    while (lo < hi) {
        const qsizetype mid = lo + (hi - lo) / 2;
        if (m_lines.at(mid).time <= target) {
            lo = mid + 1;
        } else {
            hi = mid;
        }
    }
    return static_cast<int>(lo - 1);
}

qreal Lyrics::timeForIndex(int index) const {
    if (index < 0 || index >= m_lines.size()) {
        return -1.0;
    }
    return m_lines.at(index).time + m_offset;
}

QVariantMap Lyrics::instrumentalGapAt(qreal time) const {
    QVariantMap out;
    out.insert(u"active"_s, false);
    out.insert(u"start"_s, 0.0);
    out.insert(u"end"_s, 0.0);
    out.insert(u"progress"_s, 0.0);

    if (m_lines.isEmpty()) {
        return out;
    }
    const qreal t = time - m_offset;
    const int idx = indexForTime(time);
    if (idx < 0) {
        return out;
    }
    const LyricLine& cur = m_lines.at(idx);
    if (!cur.instrumental && !cur.text.trimmed().isEmpty()) {
        return out;
    }
    const qreal start = std::max(0.0, cur.time);
    const qreal end = cur.endTime > cur.time ? cur.endTime : start;
    if (end - start <= 0.0 || t < start || t >= end) {
        return out;
    }
    out.insert(u"active"_s, true);
    out.insert(u"start"_s, start);
    out.insert(u"end"_s, end);
    out.insert(u"progress"_s, std::clamp((t - start) / (end - start), 0.0, 1.0));
    return out;
}

void Lyrics::selectProvider(int backendEnum) {
    const auto family = static_cast<LyricsBackend>(backendEnum);
    if (family == LyricsBackend::Auto) {
        m_prefs.pins.remove(bestKey());
        m_prefs.pins.remove(trackKey());
        savePrefs();
        setManualSource(false);
        evaluate();
        return;
    }

    for (const auto& s : m_sources) {
        if (backendFor(s.provider) == family && usable(s)) {
            applySource(s.provider, true);
            return;
        }
    }

    // Not loaded: ask just that family.
    setLoading(true);
    const LyricProvider p = familyDefault(family);
    setStatus(p, u"loading"_s);
    switch (family) {
    case LyricsBackend::Local:
        fetchLocal();
        break;
    case LyricsBackend::Boidu:
        fetchStream();
        fetchBoiduDirect();
        break;
    case LyricsBackend::Unison:
        fetchUnison();
        break;
    case LyricsBackend::Portato:
        fetchPortatoDirect();
        break;
    case LyricsBackend::LyricsPlus:
        fetchLyricsPlus();
        break;
    case LyricsBackend::NetEase:
        fetchNetease();
        break;
    case LyricsBackend::LRCLIB:
    case LyricsBackend::OriginalRetimed:
        fetchLrclibSearch();
        break;
    case LyricsBackend::BiniLyrics:
    case LyricsBackend::Legato:
        fetchStream();
        break;
    case LyricsBackend::Youtube:
        fetchYoutube();
        break;
    default:
        break;
    }
    m_manualSource = true;
    emit sourceStateChanged();
}

bool Lyrics::selectSource(const QString& key) {
    LyricProvider p = LyricProvider::BLyricsSynced;
    if (!providerFromKey(key, &p)) {
        return false;
    }
    for (const auto& s : m_sources) {
        if (s.provider == p && usable(s)) {
            applySource(p, true);
            return true;
        }
    }
    return false;
}

void Lyrics::moveProvider(const QString& key, int index) {
    LyricProvider p = LyricProvider::BLyricsSynced;
    if (!providerFromKey(key, &p)) {
        return;
    }
    m_prefs.moveTo(p, index);
    savePrefs();
    emit providerOrderChanged();
    emit providerStatesChanged();
}

void Lyrics::setProviderEnabled(const QString& key, bool on) {
    LyricProvider p = LyricProvider::BLyricsSynced;
    if (!providerFromKey(key, &p)) {
        return;
    }
    m_prefs.setEnabled(p, on);
    savePrefs();
    emit providerOrderChanged();
    emit providerStatesChanged();
    // A source may have just been switched on and never been asked for.
    scheduleLoad();
}

QString Lyrics::lyricsAsLrc() {
    const auto it = std::ranges::find_if(
        m_sources, [this](const LyricSource& s) { return s.provider == m_active; });
    if (it == m_sources.end()) {
        return {};
    }
    return toLrc(*it, m_prefs.songOffset(bestKey(), m_active));
}

void Lyrics::setTrack(const QString& artist, const QString& title, const QString& album, qreal duration,
    const QString& videoId) {
    const QString a = artist.trimmed();
    const QString t = title.trimmed();
    const QString v = videoId.trimmed();

    // Identity is artist+title: album/duration/art URL often arrive a moment after the
    // title and must not be treated as a new track (that cleared lyrics and re-fetched
    // on every metadata tick).
    const bool sameTrack = a == m_artist && t == m_title;
    if (sameTrack) {
        // MPRIS live streams (e.g. Firefox/YouTube) republish wildly oscillating
        // mpris:length indefinitely; use a usable length only to settle a missing
        // or non-positive one. Never let that metadata jitter retrigger a lyric load
        // once a usable duration is known.
        bool metadataChanged = false;
        if (duration >= 1.0 && std::abs(duration - m_duration) > 1.0) {
            m_duration = duration;
            metadataChanged = true;
        }
        if (album != m_album) {
            m_album = album;
            metadataChanged = true;
        }
        if (!v.isEmpty() && v != m_videoId) {
            const QString cached = cachedTitleFor(v);
            if (cached.isEmpty() || normaliseTitle(cached) == normaliseTitle(m_title)) {
                m_videoId = v;
                m_resolvedTitle.clear();
                m_resolvedArtist.clear();
                m_resolvedId.clear();
                m_lastStreamVideoId.clear();
                metadataChanged = true;
            }
        }
        // Metadata often arrives after the first line-synced answer. Mark the affected
        // provider evidence stale and run only the specific lookups that can improve the
        // current result instead of reloading everything from scratch.
        if (metadataChanged) {
            onTrackMetadataChanged();
        }
        return;
    }

    m_artist = a;
    m_title = t;
    m_album = album;
    m_duration = duration;
    m_videoId = v;

    m_resolvedTitle.clear();
    m_resolvedArtist.clear();
    m_resolvedId.clear();
    m_lastStreamVideoId.clear();

    if (!sameTrack) {
        // A new track must not inherit the previous one's state or accept its late
        // replies: bump the request generation and drop everything immediately (the
        // debounced load starts a fresh fetch for this track).
        ++m_req;
        if (m_loadDebounce) {
            m_loadDebounce->stop();
        }
        if (m_autoGrace) {
            m_autoGrace->stop();
        }
        m_graceDone = false;
        m_wroteCache = false;
        m_writtenSources = 0;
        m_cachedWord = false;
        if (m_capabilityRetry) {
            m_capabilityRetry->stop();
        }
        if (m_cacheStoreTimer) {
            m_cacheStoreTimer->stop();
        }
        m_preserveOnLoad = false;
        m_capabilityCheckQueued = false;
        m_capability.reset({});
        m_lastCapabilityLog.clear();
        cancelInFlight();
        m_sources.clear();
        m_status.clear();
        m_detail.clear();
        m_candidates.clear();
        m_selected = LyricCandidate();
        setManualSource(false);
        clearLines();
        emit lyricCandidatesChanged();
        emit providerStatesChanged();
        if (!m_title.isEmpty() || !m_artist.isEmpty()) {
            setLoading(true);
        }
    }
    emit trackChanged();

    scheduleLoad();
}

void Lyrics::clearTrack() {
    m_artist.clear();
    m_title.clear();
    m_album.clear();
    m_duration = 0.0;
    m_videoId.clear();
    m_resolvedTitle.clear();
    m_resolvedArtist.clear();
    m_resolvedId.clear();
    m_lastStreamVideoId.clear();
    m_offset = 0.0;
    emit offsetChanged();
    emit trackChanged();

    ++m_req;
    if (m_loadDebounce) {
        m_loadDebounce->stop();
    }
    if (m_autoGrace) {
        m_autoGrace->stop();
    }
    m_graceDone = false;
    m_wroteCache = false;
    m_writtenSources = 0;
    m_cachedWord = false;
    m_loadedKey.clear();
    if (m_capabilityRetry) {
        m_capabilityRetry->stop();
    }
    if (m_cacheStoreTimer) {
        m_cacheStoreTimer->stop();
    }
    m_preserveOnLoad = false;
    m_capabilityCheckQueued = false;
    m_capability.reset({});
    m_lastCapabilityLog.clear();
    cancelInFlight();
    m_sources.clear();
    m_status.clear();
    m_detail.clear();
    m_candidates.clear();
    m_selected = LyricCandidate();
    setManualSource(false);
    emit selectedCandidateChanged();
    emit lyricCandidatesChanged();
    emit providerStatesChanged();
    clearLines();
    setLoading(false);
}

void Lyrics::refresh() {
    m_preserveOnLoad = true;
    scheduleLoad();
}

void Lyrics::setBackend(LyricsBackend value) {
    if (m_backend == value) {
        return;
    }
    m_backend = value;
    emit backendChanged();
}

void Lyrics::setLoading(bool value) {
    if (m_loading == value) {
        return;
    }
    m_loading = value;
    emit loadingChanged();
}

void Lyrics::setManualSource(bool value) {
    if (m_manualSource == value) {
        return;
    }
    m_manualSource = value;
    emit sourceStateChanged();
}

void Lyrics::clearLines() {
    m_lines.clear();
    m_lyrics.clear();
    m_richLines.clear();
    m_isWordSynced = false;
    m_hasTranslation = false;
    m_hasRomanization = false;
    m_language.clear();
    emit lyricsChanged();

    if (m_hasLyrics) {
        m_hasLyrics = false;
        emit hasLyricsChanged();
    }
}

void Lyrics::scheduleLoad() {
    m_loadDebounce->start();
}

CapabilityIdentity Lyrics::capabilityIdentity() const {
    CapabilityIdentity id;
    id.artist = m_artist;
    id.title = m_title;
    id.album = m_album;
    id.videoId = resolveVideoId();
    id.duration = m_duration;
    id.tokenGeneration = m_tokenGeneration;
    QString token;
    {
        QFile f(stateDir() + u"/lyrics_jwt"_s);
        if (f.open(QIODevice::ReadOnly | QIODevice::Text)) {
            token = QString::fromUtf8(f.readAll()).trimmed();
        }
    }
    if (token.isEmpty() && m_ytm) {
        token = m_ytm->readSharedToken();
    }
    if (!token.isEmpty()) {
        id.tokenFingerprint = QString::fromLatin1(
            QCryptographicHash::hash(token.toUtf8(), QCryptographicHash::Sha1).toHex().left(16));
    }
    return id;
}

LyricSync Lyrics::activeSync() const {
    if (!m_hasLyrics) {
        return LyricSync::Unsynced;
    }
    const auto it = std::ranges::find_if(
        m_sources, [this](const LyricSource& s) { return s.provider == m_active; });
    return it == m_sources.end() ? LyricSync::Unsynced : it->sync;
}

quint64 Lyrics::beginCapability(CapabilityEndpoint endpoint) {
    const auto id = capabilityIdentity();
    m_capability.updateIdentity(id);
    return m_capability.begin(endpoint);
}

void Lyrics::completeCapability(quint64 token, bool found, LyricSync sync) {
    m_capability.complete(token, found, sync);
    requestCapabilityCheck();
}

void Lyrics::failCapability(quint64 token, bool retryable) {
    m_capability.fail(token, retryable);
    requestCapabilityCheck();
}

void Lyrics::blockCapability(quint64 token, const QString& reason) {
    m_capability.block(token, reason);
    requestCapabilityCheck();
}

void Lyrics::requestCapabilityCheck() {
    if (m_capabilityCheckQueued) {
        return;
    }
    m_capabilityCheckQueued = true;
    const qint64 req = m_req;
    QTimer::singleShot(0, this, [this, req] {
        if (req != m_req) {
            return;
        }
        m_capabilityCheckQueued = false;
        maybeEnrichCapability(false);
        scheduleCapabilityRetry();
    });
}

void Lyrics::scheduleCapabilityRetry() {
    if ((m_artist.isEmpty() && m_title.isEmpty()) || m_authProc) {
        m_capabilityRetry->stop();
        return;
    }
    const auto id = capabilityIdentity();
    m_capability.updateIdentity(id);
    const auto retryable = m_capability.retryableEndpoints(activeSync(), m_prefs, id);
    if (retryable.isEmpty()) {
        m_capabilityRetry->stop();
        return;
    }
    if (!m_capabilityRetry->isActive()) {
        m_capabilityRetry->start();
    }
}

void Lyrics::probeCapabilityEndpoint(CapabilityEndpoint endpoint) {
    switch (endpoint) {
    case CapabilityEndpoint::LocalFile:
        fetchLocal();
        break;
    case CapabilityEndpoint::BetterLyricsStream:
        fetchStream(false);
        break;
    case CapabilityEndpoint::BoiduDirect:
        fetchBoiduDirect();
        break;
    case CapabilityEndpoint::Unison:
        fetchUnison();
        break;
    case CapabilityEndpoint::LrclibSearch:
        fetchLrclibSearch();
        break;
    case CapabilityEndpoint::Youtube:
        fetchYoutube();
        break;
    case CapabilityEndpoint::LyricsPlus:
        fetchLyricsPlus(0);
        break;
    case CapabilityEndpoint::PortatoDirect:
        fetchPortatoDirect();
        break;
    case CapabilityEndpoint::Netease:
        fetchNetease();
        break;
    case CapabilityEndpoint::Count:
        break;
    }
}

void Lyrics::maybeEnrichCapability(bool includeRetries) {
    if (m_artist.isEmpty() && m_title.isEmpty()) {
        return;
    }
    if (m_loadDebounce && m_loadDebounce->isActive()) {
        return; // doLoad will reset the checker and start the fresh searches.
    }
    const auto id = capabilityIdentity();
    m_capability.updateIdentity(id);
    if (m_loadedKey.isEmpty()) {
        return;
    }
    // A user pin is an explicit choice only while that provider is actually active and
    // available. Stale pins to disabled/missing providers must not block enrichment.
    const auto pin = pinnedProvider();
    if (pin && m_hasLyrics && *pin == m_active) {
        const auto it = std::ranges::find_if(
            m_sources, [&pin](const LyricSource& s) { return s.provider == *pin; });
        if (it != m_sources.end() && usable(*it) && m_prefs.available(m_sources).contains(*pin)) {
            logCapabilityAssessment();
            return;
        }
    }
    const LyricSync active = activeSync();
    const auto endpoints = m_capability.endpointsToProbe(active, m_prefs, id, includeRetries);
    for (const auto endpoint : endpoints) {
        probeCapabilityEndpoint(endpoint);
    }
    logCapabilityAssessment();
}

void Lyrics::logCapabilityAssessment() {
    if (m_artist.isEmpty() && m_title.isEmpty()) {
        return;
    }
    const auto id = capabilityIdentity();
    const auto a = m_capability.assess(activeSync(), m_prefs, id);
    const auto names = [](const QVector<CapabilityEndpoint>& endpoints) {
        QStringList out;
        for (const auto endpoint : endpoints) {
            out.append(LyricCapabilityChecker::endpointKey(endpoint));
        }
        return out.join(u',');
    };
    const auto syncName = [](LyricSync s) {
        switch (s) {
        case LyricSync::Syllable:
            return u"syllable"_s;
        case LyricSync::Word:
            return u"word"_s;
        case LyricSync::Line:
            return u"line"_s;
        case LyricSync::Unsynced:
            return u"none"_s;
        }
        return u"none"_s;
    };
    const QString summary = QStringLiteral("active=%1 best=%2 potential=%3 found=%4 better=%5 pending=%6 work=%7 retry=%8 blocked=%9 tempFailure=%10 permFailure=%11 exhausted=%12 reason=%13")
                                .arg(syncName(a.activeSync))
                                .arg(syncName(a.bestFoundSync))
                                .arg(syncName(a.maxPotentialSync))
                                .arg(a.found ? u"1"_s : u"0"_s)
                                .arg(a.betterFound ? u"1"_s : u"0"_s)
                                .arg(names(a.pendingEndpoints))
                                .arg(names(a.workEndpoints))
                                .arg(names(a.retryEndpoints))
                                .arg(a.blocked ? u"1"_s : u"0"_s)
                                .arg(a.temporaryFailure ? u"1"_s : u"0"_s)
                                .arg(a.permanentFailure ? u"1"_s : u"0"_s)
                                .arg(a.exhausted ? u"1"_s : u"0"_s)
                                .arg(a.reason);
    if (summary == m_lastCapabilityLog) {
        return;
    }
    m_lastCapabilityLog = summary;
    qCInfo(lcLyrics) << "capability" << summary;
}

void Lyrics::onTrackMetadataChanged() {
    if (m_artist.isEmpty() && m_title.isEmpty()) {
        return;
    }
    m_capability.updateIdentity(capabilityIdentity());
    if (m_loadDebounce && m_loadDebounce->isActive()) {
        return; // doLoad will reset the checker with the settled metadata.
    }
    if (m_loadedKey.isEmpty()) {
        return;
    }
    requestCapabilityCheck();
}

void Lyrics::onBetterLyricsTokenRefreshed(bool tokenStored) {
    if (tokenStored) {
        ++m_tokenGeneration;
        m_capability.updateIdentity(capabilityIdentity());
    }
    if (m_title.isEmpty() || (m_loadDebounce && m_loadDebounce->isActive())) {
        return;
    }
    const auto id = capabilityIdentity();
    const LyricSync active = activeSync();
    if (tokenStored) {
        if (m_capability.endpointNeedsProbe(
                CapabilityEndpoint::BetterLyricsStream, active, m_prefs, id, false)) {
            fetchStream(true);
        } else {
            requestCapabilityCheck();
        }
        return;
    }
    // Auth failed (no fresh token): retry the stream once with the existing token, the
    // same bounded behaviour as before; the checker records any further temporary error.
    if (active < LyricSync::Syllable) {
        fetchStream(true);
    }
}

void Lyrics::scheduleDiskStore() {
    if (m_cacheStoreTimer) {
        m_cacheStoreTimer->start();
    }
}

void Lyrics::flushDiskStore() {
    if ((m_artist.isEmpty() && m_title.isEmpty()) || m_sources.isEmpty()) {
        return;
    }
    const QString key = bestKey();
    if (key.isEmpty()) {
        return;
    }
    const QString title = m_title;
    const QString artist = m_artist;
    const qreal duration = m_duration;
    const QVector<LyricSource> sources = m_sources;
    const QString dir = m_disk.dir();
    rememberTitle(key, title);
    // Compression and the read-merge-write happen off the GUI thread; a refresh must
    // never freeze the shell while provider results arrive.
    (void)QtConcurrent::run([dir, key, title, artist, duration, sources] {
        LyricsDiskCache cache(dir);
        cache.store(key, title, artist, duration, QString(), sources);
    });
}

void Lyrics::cancelInFlight() {
    // `abort()` can run a finished handler synchronously, which would mutate the set
    // while it is being walked: move it out first and keep the handlers blocked.
    const QSet<QNetworkReply*> replies = m_inflight;
    m_inflight.clear();
    for (auto* reply : replies) {
        if (!reply) {
            continue;
        }
        const QSignalBlocker blocker(reply);
        reply->abort();
        reply->deleteLater();
    }
    ++m_txId;
    if (m_translation) {
        m_translation->cancel();
    }
    if (m_translating) {
        m_translating = false;
        emit translationStateChanged();
    }
}

void Lyrics::dropReply(QNetworkReply* reply) {
    m_inflight.remove(reply);
    reply->deleteLater();
}

bool Lyrics::anyLoading() const {
    for (const QString& status : m_status) {
        if (status == u"loading"_s) {
            return true;
        }
    }
    return false;
}

void Lyrics::setStatus(LyricProvider p, const QString& status, const QString& detail,
    const QString& detailExtra) {
    m_status.insert(p, status);
    if (!detail.isEmpty()) {
        m_detail.insert(p, detailExtra.isEmpty() ? detail : detail + u" · "_s + detailExtra);
    }
    emit providerStatesChanged();
}

void Lyrics::addSource(LyricSource source) {
    upsertSource(m_sources, std::move(source));
}

void Lyrics::addSources(const QVector<LyricSource>& sources) {
    bool added = false;
    for (const auto& s : sources) {
        if (!s.lines.isEmpty()) {
            addSource(s);
            added = true;
        }
    }
    if (added) {
        emit lyricCandidatesChanged();
    }
}

void Lyrics::evaluate() {
    if (m_sources.isEmpty()) {
        if (m_graceDone) {
            // The grace window is the whole answer's deadline: a straggler must not leave
            // the view spinning forever.
            for (auto it = m_status.begin(); it != m_status.end(); ++it) {
                if (it.value() == u"loading"_s) {
                    it.value() = u"not_found"_s;
                }
            }
            setLoading(false);
            m_disk.store(bestKey(), m_title, m_artist, m_duration, QString(), {});
            emit providerStatesChanged();
        }
        return;
    }

    const QVector<LyricProvider> avail = m_prefs.available(m_sources);
    if (avail.isEmpty()) {
        setLoading(false);
        return;
    }

    LyricProvider chosen = avail.first();
    const auto pin = pinnedProvider();
    const bool pinned = pin && avail.contains(*pin);
    if (pinned) {
        chosen = *pin;
    } else {
        // Provider priority breaks ties; a finer sync format always beats a coarser
        // one, so an early line-synced answer is never treated as final while a
        // word/syllable provider is still (or has become) available.
        const auto syncOf = [this](LyricProvider p) {
            const auto it = std::ranges::find_if(
                m_sources, [p](const LyricSource& s) { return s.provider == p; });
            return it == m_sources.end() ? LyricSync::Unsynced : it->sync;
        };
        QVector<LyricProvider> pool = avail;
        if (m_preferredBackend != LyricsBackend::Auto) {
            const auto backendMatch = std::ranges::find_if(
                avail, [this](LyricProvider p) { return backendFor(p) == m_preferredBackend; });
            if (backendMatch != avail.end()) {
                pool = { *backendMatch };
            }
        }
        chosen = pool.first();
        LyricSync best = syncOf(chosen);
        for (const LyricProvider p : pool) {
            const LyricSync s = syncOf(p);
            if (static_cast<int>(s) > static_cast<int>(best)) {
                chosen = p;
                best = s;
            }
        }
    }

    // Preferred order first, but never trade word timing for line timing: a source that
    // is timed more finely still takes over, and a coarser one waits (pins excepted).
    // Same-provider replacements are handled in upsertSource, so a later line-only
    // answer cannot overwrite a word-timed source even when it is already active.
    if (chosen != m_active && !m_manualSource && m_hasLyrics && !pinned) {
        const auto current = std::ranges::find_if(
            m_sources, [this](const LyricSource& s) { return s.provider == m_active; });
        const auto next = std::ranges::find_if(
            m_sources, [&chosen](const LyricSource& s) { return s.provider == chosen; });
        if (current != m_sources.end() && next != m_sources.end()
            && static_cast<int>(next->sync) < static_cast<int>(current->sync)) {
            if (!anyLoading()) {
                setLoading(false);
            }
            return;
        }
    }

    applySource(chosen, false);
}

void Lyrics::applySource(LyricProvider provider, bool manual) {
    const auto it = std::ranges::find_if(
        m_sources, [provider](const LyricSource& s) { return s.provider == provider; });
    if (it == m_sources.end() || it->lines.isEmpty()) {
        return;
    }

    QVector<LyricLine> lines = it->lines;
    for (auto& l : lines) {
        const QString shipped = shippedTranslation(l, m_prefs.target);
        if (!shipped.isEmpty()) {
            l.translation = shipped;
        }
    }

    // Refresh/enrichment often re-applies the exact same result from the active source.
    // Keep the existing QML lyric models untouched in that case; rebuilding them made
    // the dashboard and desktop lyrics hitch on every provider reply.
    if (!manual && provider == m_active && m_hasLyrics && m_language == it->language
        && sameLyrics(m_lines, lines)) {
        setBackend(backendFor(provider));
        const auto pin = pinnedProvider();
        setManualSource(pin && *pin == provider);
        const bool anyWord = m_isWordSynced;
        const bool anyTrans = m_hasTranslation;
        const bool anyRoma = m_hasRomanization;
        const qreal nextOffset = offsetFor(provider, anyWord);
        if (!qFuzzyCompare(m_offset + 1.0, nextOffset + 1.0)) {
            m_offset = nextOffset;
            emit offsetChanged();
        }
        const LyricCandidate cand(backendFor(provider), providerKey(provider), m_title, m_artist,
            m_album, m_duration, syncTypeString(it->sync), anyTrans, anyRoma,
            providerLabel(provider));
        if (cand != m_selected) {
            m_selected = cand;
            emit selectedCandidateChanged();
        }
        if (!m_wroteCache || (anyWord && !m_cachedWord) || m_writtenSources != m_sources.size()) {
            m_wroteCache = true;
            m_cachedWord = anyWord;
            m_writtenSources = m_sources.size();
            scheduleDiskStore();
        }
        QList<LyricCandidate> candidates;
        for (const auto& s : std::as_const(m_sources)) {
            if (!usable(s)) {
                continue;
            }
            const bool tr = std::ranges::any_of(
                s.lines, [](const LyricLine& l) { return !l.translations.isEmpty(); });
            candidates.append(LyricCandidate(backendFor(s.provider), providerKey(s.provider),
                m_title, m_artist, m_album, m_duration, syncTypeString(s.sync), tr,
                std::ranges::any_of(s.lines, [](const LyricLine& l) { return !l.romanization.isEmpty(); }),
                providerLabel(s.provider)));
        }
        if (m_candidates != candidates) {
            m_candidates = std::move(candidates);
            emit lyricCandidatesChanged();
        }
        setLoading(false);
        maybeTranslate();
        requestCapabilityCheck();
        return;
    }

    m_active = provider;
    m_language = it->language;
    qCInfo(lcLyrics) << "applied" << providerLabel(provider) << syncTypeString(it->sync)
                     << it->lines.size() << "lines";
    setBackend(backendFor(provider));

    m_lines = std::move(lines);
    m_lyrics.clear();
    m_lyrics.reserve(m_lines.size());
    bool anyWord = false;
    bool anyTrans = false;
    bool anyRoma = false;
    for (const auto& l : m_lines) {
        m_lyrics.append(l.text);
        anyWord = anyWord || !l.words.isEmpty();
        anyTrans = anyTrans || !l.translation.isEmpty();
        anyRoma = anyRoma || !l.romanization.isEmpty();
    }
    m_richLines = buildRichLines(m_lines);
    m_isWordSynced = anyWord;
    m_hasTranslation = anyTrans;
    m_hasRomanization = anyRoma;

    m_offset = offsetFor(provider, anyWord);
    emit offsetChanged();

    const auto pin = pinnedProvider();
    setManualSource(manual || (pin && *pin == provider));
    emit sourceStateChanged();
    setLoading(false);
    emit lyricsChanged();
    emit providerStatesChanged();

    if (!m_hasLyrics) {
        m_hasLyrics = true;
        emit hasLyricsChanged();
    }

    m_selected = LyricCandidate(backendFor(provider), providerKey(provider), m_title, m_artist,
        m_album, m_duration, syncTypeString(it->sync), anyTrans, anyRoma, providerLabel(provider));
    emit selectedCandidateChanged();

    if (manual) {
        m_prefs.pins.insert(bestKey(), provider);
        savePrefs();
    }

    if (!m_wroteCache || (anyWord && !m_cachedWord) || m_writtenSources != m_sources.size()) {
        m_wroteCache = true;
        m_cachedWord = anyWord;
        m_writtenSources = m_sources.size();
        scheduleDiskStore();
    }

    // Candidates: one per source, so the picker can offer everything that was found.
    m_candidates.clear();
    for (const auto& s : std::as_const(m_sources)) {
        if (!usable(s)) {
            continue;
        }
        const bool tr = std::ranges::any_of(
            s.lines, [](const LyricLine& l) { return !l.translations.isEmpty(); });
        m_candidates.append(LyricCandidate(backendFor(s.provider), providerKey(s.provider), m_title,
            m_artist, m_album, m_duration, syncTypeString(s.sync), tr,
            std::ranges::any_of(s.lines, [](const LyricLine& l) { return !l.romanization.isEmpty(); }),
            providerLabel(s.provider)));
    }
    emit lyricCandidatesChanged();

    maybeTranslate();
    requestCapabilityCheck();
}

void Lyrics::maybeTranslate() {
    const bool shipped = std::ranges::any_of(m_lines, [this](const LyricLine& l) {
        return !shippedTranslation(l, m_prefs.target).isEmpty();
    });
    const bool hasNonLatin = std::ranges::any_of(m_lines, [](const LyricLine& l) {
        return !l.text.isEmpty() && nonLatin(l.text);
    });
    if (m_prefs.target.isEmpty() || shipped
        || (!hasNonLatin && sameLang(m_language, m_prefs.target))) {
        return;
    }

    QStringList texts;
    texts.reserve(m_lines.size());
    for (const auto& l : m_lines) {
        texts.append(l.instrumental ? QString() : l.text);
    }

    ++m_txId;
    const QString key = bestKey() + u'|' + providerKey(m_active);
    m_translating = true;
    emit translationStateChanged();
    m_translation->request(m_txId, key, texts, m_language, m_prefs.target);
}

void Lyrics::onExtras(qint64 id, const QStringList& roman, const QStringList& trans, bool complete,
    bool fromCache) {
    Q_UNUSED(complete)
    Q_UNUSED(fromCache)
    if (id != m_txId) {
        return;
    }
    if (m_translating) {
        m_translating = false;
        emit translationStateChanged();
    }
    if (roman.size() != m_lines.size() || trans.size() != m_lines.size()) {
        return;
    }

    bool changed = false;
    for (qsizetype i = 0; i < m_lines.size(); ++i) {
        if (!trans.at(i).isEmpty() && m_lines[i].translation.isEmpty()) {
            m_lines[i].translation = trans.at(i);
            m_lines[i].translations.insert(m_prefs.target, trans.at(i));
            changed = true;
        }
        if (!roman.at(i).isEmpty() && m_lines[i].romanization.isEmpty()) {
            m_lines[i].romanization = roman.at(i);
            changed = true;
        }
    }
    if (!changed) {
        return;
    }
    m_richLines = buildRichLines(m_lines);
    m_hasTranslation = std::ranges::any_of(
        m_lines, [](const LyricLine& l) { return !l.translation.isEmpty(); });
    m_hasRomanization = std::ranges::any_of(
        m_lines, [](const LyricLine& l) { return !l.romanization.isEmpty(); });
    emit lyricsChanged();
}

// ------------------------------------------------------------------ loading

void Lyrics::doLoad() {
    if (m_artist.isEmpty() && m_title.isEmpty()) {
        clearTrack();
        return;
    }

    ++m_req;
    cancelInFlight();
    if (m_autoGrace) {
        m_autoGrace->stop();
    }
    if (m_capabilityRetry) {
        m_capabilityRetry->stop();
    }
    if (m_cacheStoreTimer) {
        m_cacheStoreTimer->stop();
    }
    const bool preserve = m_preserveOnLoad && m_hasLyrics;
    m_preserveOnLoad = false;
    m_capabilityCheckQueued = false;
    m_graceDone = false;
    m_wroteCache = false;
    m_writtenSources = 0;
    m_cachedWord = false;
    m_capability.reset(capabilityIdentity());
    m_lastCapabilityLog.clear();

    // A different song must not keep the last one's lyrics while this one loads. A manual
    // refresh of the same song keeps the visible lyrics until an upgraded result arrives.
    const QString key = bestKey();
    if (key != m_loadedKey) {
        m_loadedKey = key;
        if (!preserve) {
            clearLines();
        }
    }

    if (preserve) {
        QVector<LyricSource> kept;
        const auto activeIt = std::ranges::find_if(
            m_sources, [this](const LyricSource& s) { return s.provider == m_active; });
        if (activeIt != m_sources.end()) {
            kept.append(*activeIt);
        }
        m_sources = std::move(kept);
        m_status.clear();
        m_detail.clear();
        setManualSource(false);
    } else {
        m_sources.clear();
        m_status.clear();
        m_detail.clear();
        m_candidates.clear();
        m_selected = LyricCandidate();
        setManualSource(false);
        emit selectedCandidateChanged();
        emit lyricCandidatesChanged();
    }

    setLoading(true);

    // Whatever the cache has applies at once; the network may still improve on it. An
    // entry written for another song is a stale key, not this song's lyrics.
    QVector<LyricSource> cached;
    bool negative = false;
    QString cachedTitle;
    const QString bKey = bestKey();
    bool loaded = m_disk.load(bKey, &cached, &negative, &cachedTitle, nullptr);
    if (loaded && !cachedTitle.isEmpty() && !m_title.isEmpty()
        && normaliseTitle(cachedTitle) != normaliseTitle(m_title)) {
        qCInfo(lcLyrics) << "cache entry" << bKey << "belongs to" << cachedTitle;
        rememberTitle(bKey, cachedTitle);
        loaded = false;
        cached.clear();
    }
    if (!loaded || cached.isEmpty()) {
        const QString tKey = trackKey();
        if (!tKey.isEmpty() && tKey != bKey) {
            QVector<LyricSource> fallbackCached;
            QString fallbackTitle;
            if (m_disk.load(tKey, &fallbackCached, nullptr, &fallbackTitle, nullptr)) {
                if (fallbackTitle.isEmpty() || normaliseTitle(fallbackTitle) == normaliseTitle(m_title)) {
                    cached = std::move(fallbackCached);
                    loaded = true;
                }
            }
        }
    }
    if (loaded && !cached.isEmpty()) {
        addSources(cached);
        if (preserve) {
            m_wroteCache = true;
            m_writtenSources = m_sources.size();
            m_cachedWord = std::ranges::any_of(m_sources, [](const LyricSource& s) {
                return std::ranges::any_of(s.lines, [](const LyricLine& l) { return !l.words.isEmpty(); });
            });
        }
    }

    fetchLocal();
    fetchStream();
    fetchUnison();
    fetchLrclibSearch();
    fetchYoutube();
    fetchLyricsPlus();
    fetchBoiduDirect();
    fetchPortatoDirect();
    if (std::ranges::any_of(m_prefs.order, [](const auto& p) {
            return providerIsNetease(p.first) && p.second;
        })) {
        fetchNetease();
    }

    if (!m_sources.isEmpty()) {
        evaluate();
    }
    if (!anyLoading()) {
        m_graceDone = true;
        evaluate();
    }
    m_autoGrace->start();
    requestCapabilityCheck();
}

void Lyrics::fetchLocal() {
    setStatus(LyricProvider::LocalFile, u"loading"_s);
    const quint64 cap = beginCapability(CapabilityEndpoint::LocalFile);
    const QString path = findLocalLyricsFile(lyricsDir(), m_artist, m_title);
    if (path.isEmpty()) {
        setStatus(LyricProvider::LocalFile, u"not_found"_s);
        completeCapability(cap, false);
        return;
    }
    const QFileInfo info(path);
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly)) {
        setStatus(LyricProvider::LocalFile, u"error"_s, u"unreadable"_s);
        failCapability(cap, false);
        return;
    }
    const QString text = QString::fromUtf8(f.readAll());
    f.close();

    QVector<LyricLine> lines;
    if (info.suffix() == u"ttml"_s) {
        lines = parseTtml(text, m_duration).lines;
    } else if (info.suffix() == u"elrc"_s || info.suffix() == u"lrc"_s) {
        lines = parseLrc(text, m_duration);
    } else {
        lines = parsePlain(text);
    }
    if (lines.isEmpty()) {
        setStatus(LyricProvider::LocalFile, u"error"_s, u"empty file"_s);
        failCapability(cap, false);
        return;
    }
    LyricSource s;
    s.provider = LyricProvider::LocalFile;
    s.lines = lines;
    s.sync = deriveSync(lines);
    addSource(s);
    setStatus(LyricProvider::LocalFile, u"ready"_s, info.fileName());
    completeCapability(cap, true, s.sync);
    if (m_sources.size() == 1) {
        evaluate();
    }
}

QString Lyrics::findLocalLyricsFile(const QString& dir, const QString& artist, const QString& title) {
    if (dir.isEmpty()) {
        return {};
    }
    QDir d(dir);
    if (!d.exists()) {
        return {};
    }
    static const QStringList k_exts = { u"ttml"_s, u"elrc"_s, u"lrc"_s };

    QStringList names;
    for (const QString& a : { artist, primaryArtistQuery(artist) }) {
        for (const QString& t : { title, cleanTitleQuery(title) }) {
            if (!a.isEmpty() && !t.isEmpty()) {
                names.append(u"%1 - %2"_s.arg(a, t));
            }
        }
    }
    if (!title.isEmpty()) {
        names.append(title);
    }
    for (const QString& name : std::as_const(names)) {
        for (const QString& ext : k_exts) {
            const QString path = d.filePath(name + u'.' + ext);
            if (QFile::exists(path)) {
                return path;
            }
        }
    }
    const QString needle = (artist + u" - "_s + title).toLower();
    const QFileInfoList files
        = d.entryInfoList({ u"*.lrc"_s, u"*.elrc"_s, u"*.ttml"_s }, QDir::Files);
    for (const auto& fi : files) {
        if (fi.completeBaseName().toLower() == needle) {
            return fi.absoluteFilePath();
        }
    }
    return {};
}

void Lyrics::onYtmSessionChanged() {
    if (m_title.isEmpty() && m_artist.isEmpty()) {
        return;
    }
    // The session just moved: whatever id was resolved before belongs to the previous
    // entry, so drop it and resolve again from the new session. The checker marks
    // video-id-dependent lookups stale and only repeats those, instead of assuming a
    // line-synced answer means every provider is done.
    forgetResolved();
    m_capability.updateIdentity(capabilityIdentity());
    const QString resolved = resolveVideoId();
    if (!resolved.isEmpty() && resolved != m_lastStreamVideoId) {
        qCInfo(lcLyrics) << "ytm session changed - rechecking capability for" << m_title;
    }
    requestCapabilityCheck();
}

void Lyrics::fetchStream(bool retried) {
    const quint64 cap = beginCapability(CapabilityEndpoint::BetterLyricsStream);
    const QString videoId = resolveVideoId();
    if (videoId.isEmpty()) {
        setStatus(LyricProvider::BLyricsRich, u"not_found"_s, u"no video id"_s);
        blockCapability(cap, u"no video id"_s);
        return;
    }
    m_lastStreamVideoId = videoId;

    QString token;
    {
        QFile f(stateDir() + u"/lyrics_jwt"_s);
        if (f.open(QIODevice::ReadOnly | QIODevice::Text)) {
            token = QString::fromUtf8(f.readAll()).trimmed();
        }
    }
    if (token.isEmpty() && m_ytm) {
        token = m_ytm->readSharedToken();
    }

    QUrlQuery form;
    form.addQueryItem(u"videoId"_s, videoId);
    if (!m_title.isEmpty()) {
        form.addQueryItem(u"song"_s, m_title);
    }
    if (!m_artist.isEmpty()) {
        form.addQueryItem(u"artist"_s, m_artist);
    }
    if (m_duration > 0.0) {
        form.addQueryItem(u"duration"_s, QString::number(qRound(m_duration)));
    }
    if (!m_album.isEmpty()) {
        form.addQueryItem(u"album"_s, m_album);
    }
    form.addQueryItem(u"alwaysFetchMetadata"_s, u"false"_s);
    if (!token.isEmpty()) {
        form.addQueryItem(u"token"_s, token);
    }

    setStatus(LyricProvider::BLyricsRich, u"loading"_s);
    QNetworkRequest request(QUrl(kBetterLyricsApi + u"v2/lyrics"_s));
    request.setHeader(QNetworkRequest::ContentTypeHeader, u"application/x-www-form-urlencoded"_s);
    request.setRawHeader("Accept"_ba, "text/event-stream"_ba);
    request.setRawHeader("User-Agent"_ba, "caelestia-shell/lyrics"_ba);
    request.setTransferTimeout(20000);
    // The stream answers 200 and closes; over HTTP/2 Qt reported "Host requires
    // authentication" and left the reply hanging in loading. HTTP/1.1 finishes it.
    request.setAttribute(QNetworkRequest::Http2AllowedAttribute, false);

    const qint64 req = m_req;
    auto* reply = m_nam->post(request, form.toString(QUrl::FullyEncoded).toUtf8());
    m_inflight.insert(reply);
    connect(reply, &QNetworkReply::finished, this, [this, reply, req, retried, cap] {
        dropReply(reply);
        if (req != m_req) {
            return;
        }
        if (reply->error() != QNetworkReply::NoError) {
            // The token expired (or was rejected): run the Turnstile helper once to mint a
            // fresh JWT into lyrics_jwt, then retry with it.
            const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
            if (!retried && (status == 403 || status == 401)) {
                failCapability(cap, true);
                mintBetterLyricsToken();
                return;
            }
            setStatus(LyricProvider::BLyricsRich, u"error"_s, reply->errorString());
            failCapability(cap, true);
            return;
        }
        const QString body = QString::fromUtf8(reply->readAll());

        StreamContext ctx;
        ctx.title = m_title;
        ctx.artist = m_artist;
        ctx.durationSecs = m_duration;
        const QVector<LyricSource> sources = sourcesFromStream(body, &ctx);
        const bool clean = streamClean(body);

        if (sources.isEmpty()) {
            setStatus(LyricProvider::BLyricsRich, clean ? u"not_found"_s : u"error"_s,
                clean ? u"no lyrics"_s : u"unclean answer"_s);
            if (clean) {
                completeCapability(cap, false);
            } else {
                failCapability(cap, true);
            }
        } else {
            LyricSync best = LyricSync::Unsynced;
            for (const auto& s : sources) {
                addSource(s);
                setStatus(s.provider, u"ready"_s, providerLabel(s.provider), syncTypeString(s.sync));
                if (static_cast<int>(s.sync) > static_cast<int>(best)) {
                    best = s.sync;
                }
            }
            emit lyricCandidatesChanged();
            completeCapability(cap, true, best);
        }
        if (!clean && !body.isEmpty()) {
            qCInfo(lcLyrics) << "better lyrics: unclean answer" << body.left(160);
        }
        // Sources the stream never mentioned were looked up and had nothing.
        for (const LyricProvider p : { LyricProvider::BinimumRich, LyricProvider::BinimumSynced,
                 LyricProvider::LegatoSynced }) {
            const QString status = m_status.value(p);
            if (status.isEmpty() || status == u"loading"_s || status == u"idle"_s) {
                setStatus(p, u"not_found"_s);
            }
        }
        if (!anyLoading()) {
            m_graceDone = true;
        }
        evaluate();
    });
}

void Lyrics::storeBetterLyricsJwt(const QString& jwt) {
    const QString dataDir = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation);
    QSaveFile state(stateDir() + u"/lyrics_jwt"_s);
    if (state.open(QIODevice::WriteOnly | QIODevice::Text)) {
        state.write(jwt.toUtf8());
        state.commit();
    }
    if (m_ytm) {
        m_ytm->writeSharedToken(jwt);
    }
    qCInfo(lcLyrics) << "better lyrics token refreshed" << jwt.size();
}

namespace {
qint64 jwtExpirySeconds(const QString& jwt) {
    const QStringList parts = jwt.split(u'.');
    if (parts.size() < 2) {
        return 0;
    }
    QByteArray payload = QByteArray::fromBase64(parts.at(1).toLatin1(), QByteArray::Base64UrlEncoding);
    const QJsonDocument doc = QJsonDocument::fromJson(payload);
    return doc.object().value(u"exp"_s).toVariant().toLongLong();
}
} // namespace

void Lyrics::refreshBetterLyricsTokenIfNeeded() {
    if (m_authProc) {
        return;
    }
    QString token;
    QFile f(stateDir() + u"/lyrics_jwt"_s);
    if (f.open(QIODevice::ReadOnly | QIODevice::Text)) {
        token = QString::fromUtf8(f.readAll()).trimmed();
    }
    if (token.isEmpty() && m_ytm) {
        token = m_ytm->readSharedToken();
    }
    const qint64 exp = jwtExpirySeconds(token);
    const qint64 now = QDateTime::currentSecsSinceEpoch();
    if (!token.isEmpty() && exp > now + 3600) {
        return;
    }
    qCInfo(lcLyrics) << "better lyrics token" << (token.isEmpty() ? "missing" : "expires soon")
                     << "- minting in background (" << (exp - now) << "s left )";
    mintBetterLyricsToken();
}

void Lyrics::mintBetterLyricsToken() {
    if (m_authProc) {
        return;
    }
    const auto minter = config::ConfigSingleton::instance()->services()->lyricsTokenMinter();
    if (minter == config::LyricsTokenMinter::YtmRs) {
        mintWithYtmRs();
        return;
    }
    // Standalone minter (tools/better-lyrics-token): Qt WebEngine loads the Better
    // Lyrics challenge page, collects the Turnstile token and exchanges it for a JWT,
    // printing "jwt <t>". Falls back to ytm-rs --turnstile if the tool is not installed.
    QString tool;
    const QStringList candidates{
        QStandardPaths::findExecutable(u"better-lyrics-token"_s),
        QDir::homePath() + QStringLiteral("/.local/lib/caelestia/better-lyrics-token"),
        u"/usr/lib/caelestia/better-lyrics-token"_s,
        QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation)
            + QStringLiteral("/quickshell/caelestia/assets/bin/better-lyrics-token"),
    };
    for (const QString& c : candidates) {
        if (!c.isEmpty() && QFileInfo(c).isExecutable()) {
            tool = c;
            break;
        }
    }
    if (tool.isEmpty()) {
        if (minter == config::LyricsTokenMinter::Standalone) {
            qCWarning(lcLyrics) << "better-lyrics-token not installed (token minter is Standalone)";
            onBetterLyricsTokenRefreshed(false);
            return;
        }
        mintWithYtmRs();
        return;
    }
    const QString profile = QDir::homePath() + QStringLiteral("/.cache/caelestia/better-lyrics-token-profile");
    QDir().mkpath(profile);
    qCInfo(lcLyrics) << "better lyrics token expired, minting with better-lyrics-token";
    m_authProc = new QProcess(this);
    auto* timer = new QTimer(m_authProc);
    timer->setSingleShot(true);
    timer->setInterval(30000);
    connect(timer, &QTimer::timeout, this, [this] {
        if (m_authProc && m_authProc->state() != QProcess::NotRunning) {
            qCWarning(lcLyrics) << "better-lyrics-token timed out, killing";
            m_authProc->kill();
        }
    });
    connect(m_authProc, &QProcess::finished, this, [this, minter](int code, QProcess::ExitStatus) {
        const QString out = QString::fromUtf8(m_authProc->readAllStandardOutput());
        const QString err = QString::fromUtf8(m_authProc->readAllStandardError());
        m_authProc->deleteLater();
        m_authProc = nullptr;
        QString jwt;
        for (const QString& line : out.split(u'\n', Qt::SkipEmptyParts)) {
            if (line.startsWith(u"jwt "_s)) {
                jwt = line.mid(4).trimmed();
            }
        }
        for (const QString& line : err.split(u'\n', Qt::SkipEmptyParts)) {
            const QString trimmed = line.trimmed();
            if (trimmed.startsWith(u"[bl-token"_s)) {
                qCInfo(lcLyrics) << trimmed;
            }
        }
        if (code != 0 || jwt.isEmpty()) {
            qCWarning(lcLyrics) << "better-lyrics-token failed" << code << out.trimmed()
                                << err.trimmed().right(1500);
            if (minter == config::LyricsTokenMinter::Standalone) {
                onBetterLyricsTokenRefreshed(false);
                return;
            }
            mintWithYtmRs();
            return;
        }
        storeBetterLyricsJwt(jwt);
        onBetterLyricsTokenRefreshed(true);
    });
    timer->start();
    m_authProc->start(tool, {profile});
}

void Lyrics::mintWithYtmRs() {
    if (m_authProc) {
        return;
    }
    const QString exe = m_ytm ? m_ytm->executable() : QString();
    if (exe.isEmpty()) {
        qCWarning(lcLyrics) << "no Better Lyrics token minter available";
        onBetterLyricsTokenRefreshed(false);
        return;
    }
    const QString profile = m_ytm->webviewProfilePath();
    QDir().mkpath(profile);
    qCInfo(lcLyrics) << "minting with ytm-rs --turnstile";
    m_authProc = new QProcess(this);
    auto* timer = new QTimer(m_authProc);
    timer->setSingleShot(true);
    timer->setInterval(30000);
    connect(timer, &QTimer::timeout, this, [this] {
        if (m_authProc && m_authProc->state() != QProcess::NotRunning) {
            qCWarning(lcLyrics) << "ytm-rs --turnstile timed out, killing";
            m_authProc->kill();
        }
    });
    connect(m_authProc, &QProcess::finished, this, [this](int code, QProcess::ExitStatus) {
        const QString out = QString::fromUtf8(m_authProc->readAllStandardOutput());
        const QString err = QString::fromUtf8(m_authProc->readAllStandardError());
        m_authProc->deleteLater();
        m_authProc = nullptr;
        QString token;
        for (const QString& line : out.split(u'\n', Qt::SkipEmptyParts)) {
            if (line.startsWith(u"token "_s)) {
                token = line.mid(6).trimmed();
            }
        }
        if (code != 0 || token.isEmpty()) {
            qCWarning(lcLyrics) << "turnstile failed" << code << out.trimmed() << err.trimmed();
            onBetterLyricsTokenRefreshed(false);
            return;
        }
        QNetworkRequest request(QUrl(QStringLiteral("https://lyrics.api.dacubeking.com/verify-turnstile")));
        request.setHeader(QNetworkRequest::ContentTypeHeader, u"application/json"_s);
        request.setTransferTimeout(15000);
        const QJsonObject payload{{u"token"_s, token}};
        auto* reply = m_nam->post(request, QJsonDocument(payload).toJson(QJsonDocument::Compact));
        m_inflight.insert(reply);
        connect(reply, &QNetworkReply::finished, this, [this, reply] {
            dropReply(reply);
            const QString body = QString::fromUtf8(reply->readAll());
            const QJsonDocument doc = QJsonDocument::fromJson(body.toUtf8());
            const QString jwt = doc.object().value(u"jwt"_s).toString();
            bool stored = false;
            if (reply->error() != QNetworkReply::NoError || jwt.isEmpty()) {
                qCWarning(lcLyrics) << "verify-turnstile failed" << reply->error() << body.left(120);
            } else {
                storeBetterLyricsJwt(jwt);
                stored = true;
            }
            onBetterLyricsTokenRefreshed(stored);
        });
    });
    timer->start();
    m_authProc->start(exe, {QStringLiteral("--turnstile"), profile});
}

void Lyrics::fetchUnison() {
    const quint64 cap = beginCapability(CapabilityEndpoint::Unison);
    if (m_artist.isEmpty() || m_title.isEmpty()) {
        blockCapability(cap, u"missing artist/title"_s);
        return;
    }
    QUrl url(kUnisonApi);
    QUrlQuery q;
    q.addQueryItem(u"v"_s, resolveVideoId());
    q.addQueryItem(u"song"_s, m_title);
    q.addQueryItem(u"artist"_s, m_artist);
    if (m_duration > 0.0) {
        q.addQueryItem(u"duration"_s, QString::number(qRound(m_duration)));
    }
    if (!m_album.isEmpty()) {
        q.addQueryItem(u"album"_s, m_album);
    }
    url.setQuery(q);

    setStatus(LyricProvider::UnisonSynced, u"loading"_s);
    const qint64 req = m_req;
    auto* reply = get(url);
    connect(reply, &QNetworkReply::finished, this, [this, reply, req, cap] {
        dropReply(reply);
        if (req != m_req) {
            return;
        }
        if (reply->error() == QNetworkReply::ContentNotFoundError) {
            setStatus(LyricProvider::UnisonSynced, u"not_found"_s);
            completeCapability(cap, false);
            return;
        }
        if (reply->error() != QNetworkReply::NoError) {
            setStatus(LyricProvider::UnisonSynced, u"error"_s, reply->errorString());
            failCapability(cap, true);
            return;
        }
        // The API wraps its payload: {"success":true,"data":{...}} (and
        // {"success":false,"error":"...","code":"NOT_FOUND"} on a miss).
        const QJsonObject root = QJsonDocument::fromJson(reply->readAll()).object();
        if (root.contains(u"error"_s) || !root.value(u"success"_s).toBool(true)) {
            setStatus(LyricProvider::UnisonSynced, u"not_found"_s, root.value(u"error"_s).toString());
            completeCapability(cap, false);
            return;
        }
        const QJsonObject data = root.value(u"data"_s).toObject();
        const QVector<LyricSource> sources = sourcesFromUnison(data, resolveVideoId(), m_duration);
        if (sources.isEmpty()) {
            setStatus(LyricProvider::UnisonSynced, u"not_found"_s);
            completeCapability(cap, false);
            return;
        }
        LyricSync best = LyricSync::Unsynced;
        for (const auto& s : sources) {
            addSource(s);
            setStatus(s.provider, u"ready"_s, providerLabel(s.provider), syncTypeString(s.sync));
            if (static_cast<int>(s.sync) > static_cast<int>(best)) {
                best = s.sync;
            }
        }
        emit lyricCandidatesChanged();
        completeCapability(cap, true, best);
        if (!anyLoading()) {
            m_graceDone = true;
        }
        evaluate();
    });
}

void Lyrics::fetchLrclibSearch() {
    const quint64 cap = beginCapability(CapabilityEndpoint::LrclibSearch);
    if (m_artist.isEmpty() || m_title.isEmpty()) {
        blockCapability(cap, u"missing artist/title"_s);
        return;
    }
    QUrl url(kLrclibApi + u"/search"_s);
    QUrlQuery q;
    q.addQueryItem(u"track_name"_s, m_title);
    q.addQueryItem(u"artist_name"_s, normaliseArtist(m_artist));
    url.setQuery(q);

    setStatus(LyricProvider::LrclibSynced, u"loading"_s);
    const qint64 req = m_req;
    const QVector<QPair<QByteArray, QByteArray>> headers
        = { { "User-Agent"_ba, "caelestia-shell/lyrics"_ba } };
    auto* reply = get(url, headers);
    connect(reply, &QNetworkReply::finished, this, [this, reply, req, headers, cap] {
        dropReply(reply);
        if (req != m_req) {
            return;
        }
        if (reply->error() != QNetworkReply::NoError) {
            setStatus(LyricProvider::LrclibSynced, u"error"_s, reply->errorString());
            failCapability(cap, true);
            return;
        }
        const QJsonArray hits = QJsonDocument::fromJson(reply->readAll()).array();
        const QVector<LyricSource> sources = sourcesFromLrclib(hits, m_duration);
        LyricSync best = LyricSync::Unsynced;
        bool found = false;
        for (const auto& s : sources) {
            addSource(s);
            setStatus(s.provider, u"ready"_s, providerLabel(s.provider), syncTypeString(s.sync));
            found = true;
            if (static_cast<int>(s.sync) > static_cast<int>(best)) {
                best = s.sync;
            }
        }
        if (sources.isEmpty()) {
            setStatus(LyricProvider::LrclibSynced, u"not_found"_s);
        }

        // A speed edit's own sheet: the original's, retimed.
        if (isSpeedEditedTitle(m_title)) {
            const QVector<LyricSource> retimed
                = sourcesFromLrclibOriginal(hits, m_title, normaliseArtist(m_artist), m_duration);
            if (!retimed.isEmpty()) {
                found = true;
                for (const auto& s : retimed) {
                    addSource(s);
                    setStatus(s.provider, u"ready"_s, u"retimed from the original"_s);
                    if (static_cast<int>(s.sync) > static_cast<int>(best)) {
                        best = s.sync;
                    }
                }
                if (!anyLoading()) {
                    m_graceDone = true;
                }
                evaluate();
            }
        }
        if (found) {
            completeCapability(cap, true, best);
            emit lyricCandidatesChanged();
            if (!anyLoading()) {
                m_graceDone = true;
            }
            evaluate();
        } else {
            completeCapability(cap, false);
        }
    });
}

void Lyrics::fetchBoiduDirect() {
    const quint64 cap = beginCapability(CapabilityEndpoint::BoiduDirect);
    if (m_artist.isEmpty() || m_title.isEmpty()) {
        blockCapability(cap, u"missing artist/title"_s);
        return;
    }
    QUrl url(kBoiduApi + u"/getLyrics"_s);
    QUrlQuery q;
    q.addQueryItem(u"artist"_s, m_artist);
    q.addQueryItem(u"title"_s, m_title);
    if (m_duration > 0.0) {
        q.addQueryItem(u"duration"_s, QString::number(qRound(m_duration * 1000.0)));
    }
    if (!m_album.isEmpty()) {
        q.addQueryItem(u"album"_s, m_album);
    }
    url.setQuery(q);

    const qint64 req = m_req;
    auto* reply = get(url);
    connect(reply, &QNetworkReply::finished, this, [this, reply, req, cap] {
        dropReply(reply);
        if (req != m_req) {
            return;
        }
        if (reply->error() != QNetworkReply::NoError) {
            if (reply->error() == QNetworkReply::ContentNotFoundError) {
                completeCapability(cap, false);
            } else {
                failCapability(cap, true);
            }
            return;
        }
        const TtmlResult t = parseTtml(QString::fromUtf8(reply->readAll()), m_duration);
        if (t.lines.isEmpty()) {
            completeCapability(cap, false);
            return;
        }
        LyricSource s;
        s.provider = t.wordSynced ? LyricProvider::BLyricsRich : LyricProvider::BLyricsSynced;
        s.lines = t.lines;
        s.sync = t.wordSynced ? LyricSync::Syllable : LyricSync::Line;
        s.language = t.language;
        s.songwriters = t.songwriters;
        addSource(s);
        setStatus(s.provider, u"ready"_s, providerLabel(s.provider), syncTypeString(s.sync));
        completeCapability(cap, true, s.sync);
        emit lyricCandidatesChanged();
        if (!anyLoading()) {
            m_graceDone = true;
        }
        evaluate();
    });
}

void Lyrics::fetchPortatoDirect() {
    const quint64 cap = beginCapability(CapabilityEndpoint::PortatoDirect);
    if (m_artist.isEmpty() || m_title.isEmpty()) {
        blockCapability(cap, u"missing artist/title"_s);
        return;
    }
    QUrl url(kBoiduApi + u"/qq/getLyrics"_s);
    QUrlQuery q;
    q.addQueryItem(u"artist"_s, m_artist);
    q.addQueryItem(u"title"_s, m_title);
    if (m_duration > 0.0) {
        q.addQueryItem(u"duration"_s, QString::number(qRound(m_duration * 1000.0)));
    }
    url.setQuery(q);

    setStatus(LyricProvider::PortatoRich, u"loading"_s);
    const qint64 req = m_req;
    auto* reply = get(url);
    connect(reply, &QNetworkReply::finished, this, [this, reply, req, cap] {
        dropReply(reply);
        if (req != m_req) {
            return;
        }
        if (reply->error() != QNetworkReply::NoError) {
            // The public endpoint only serves cached entries now; the authenticated
            // Better Lyrics `qq` event is the real lookup.
            const int code = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
            if (code == 401 || code == 403) {
                setStatus(LyricProvider::PortatoRich, u"not_found"_s, u"needs Better Lyrics sign-in"_s);
                completeCapability(cap, false);
            } else {
                setStatus(LyricProvider::PortatoRich, u"error"_s, reply->errorString());
                failCapability(cap, true);
            }
            return;
        }
        const QByteArray raw = reply->readAll();
        QString text = QString::fromUtf8(raw);
        const QJsonDocument doc = QJsonDocument::fromJson(raw);
        if (doc.isObject()) {
            text = doc.object().value(u"lyrics"_s).toString();
            if (text.trimmed().isEmpty()) {
                text = doc.object().value(u"data"_s).toObject().value(u"lyrics"_s).toString();
            }
        }
        const auto lines = parseQrc(text, m_duration, m_title, m_artist);
        if (lines.isEmpty()) {
            setStatus(LyricProvider::PortatoRich, u"not_found"_s);
            completeCapability(cap, false);
            return;
        }
        LyricSource s;
        s.provider = LyricProvider::PortatoRich;
        s.lines = lines;
        s.sync = deriveSync(lines);
        s.songwriters = qrcSongwriters(text);
        addSource(s);
        setStatus(s.provider, u"ready"_s, providerLabel(s.provider), syncTypeString(s.sync));
        completeCapability(cap, true, s.sync);
        emit lyricCandidatesChanged();
        if (!anyLoading()) {
            m_graceDone = true;
        }
        evaluate();
    });
}

void Lyrics::fetchLyricsPlus(int mirror) {
    static const QStringList k_mirrors = { u"https://lyricsplus.prjktla.my.id"_s,
        u"https://lyricsplus.binimum.org"_s };
    const quint64 cap = beginCapability(CapabilityEndpoint::LyricsPlus);
    if (mirror < 0 || mirror >= k_mirrors.size()) {
        failCapability(cap, false);
        return;
    }
    if (m_artist.isEmpty() || m_title.isEmpty()) {
        blockCapability(cap, u"missing artist/title"_s);
        return;
    }
    QUrl url(k_mirrors.at(mirror) + u"/v2/lyrics/get"_s);
    QUrlQuery q;
    q.addQueryItem(u"artist"_s, m_artist);
    q.addQueryItem(u"title"_s, m_title);
    if (m_duration > 0.0) {
        q.addQueryItem(u"duration"_s, QString::number(qRound(m_duration * 1000.0)));
    }
    if (!m_album.isEmpty()) {
        q.addQueryItem(u"album"_s, m_album);
    }
    url.setQuery(q);

    setStatus(LyricProvider::LyricsPlusSynced, u"loading"_s);
    const qint64 req = m_req;
    auto* reply = get(url);
    connect(reply, &QNetworkReply::finished, this, [this, reply, req, mirror, cap] {
        dropReply(reply);
        if (req != m_req) {
            return;
        }
        if (reply->error() != QNetworkReply::NoError) {
            if (mirror == 0) {
                fetchLyricsPlus(1);
            } else {
                setStatus(LyricProvider::LyricsPlusSynced, u"error"_s, reply->errorString());
                failCapability(cap, true);
            }
            return;
        }
        const QJsonObject o = QJsonDocument::fromJson(reply->readAll()).object();
        const QJsonObject data = o.value(u"data"_s).toObject();
        const QJsonObject inner = data.isEmpty() ? o : data;
        if (inner.isEmpty()) {
            setStatus(LyricProvider::LyricsPlusSynced, u"not_found"_s);
            completeCapability(cap, false);
            return;
        }

        QString ttml = inner.value(u"ttml"_s).toString();
        if (ttml.isEmpty()) {
            ttml = inner.value(u"lyrics"_s).toString();
        }
        const QString source = inner.value(u"source"_s).toString();
        const QString syncType = inner.value(u"syncType"_s).toString();

        QVector<LyricLine> lines;
        LyricSync sync = LyricSync::Line;
        QStringList writers;
        if (ttml.contains(u"<tt"_s)) {
            const TtmlResult t = parseTtml(ttml, m_duration);
            lines = t.lines;
            sync = t.wordSynced ? LyricSync::Syllable : LyricSync::Line;
            writers = t.songwriters;
        } else if (!ttml.trimmed().isEmpty()) {
            lines = parseLrc(ttml, m_duration);
            sync = deriveSync(lines);
            writers = lrcSongwriters(ttml);
        }
        if (lines.isEmpty()) {
            setStatus(LyricProvider::LyricsPlusSynced, u"not_found"_s);
            completeCapability(cap, false);
            return;
        }
        LyricSource s;
        s.provider = LyricProvider::LyricsPlusSynced;
        s.lines = lines;
        s.sync = sync;
        s.songwriters = writers;
        s.language = inner.value(u"language"_s).toString();
        addSource(s);
        setStatus(s.provider, u"ready"_s,
            source.isEmpty() ? providerLabel(s.provider) : source,
            syncType.isEmpty() ? syncTypeString(sync) : syncType);
        completeCapability(cap, true, sync);
        emit lyricCandidatesChanged();
        if (!anyLoading()) {
            m_graceDone = true;
        }
        evaluate();
    });
}

void Lyrics::fetchNetease() {
    const quint64 cap = beginCapability(CapabilityEndpoint::Netease);
    if (m_artist.isEmpty() || m_title.isEmpty()) {
        blockCapability(cap, u"missing artist/title"_s);
        return;
    }
    QUrl url(kNetEaseApi + u"/api/cloudsearch/pc"_s);
    QUrlQuery q;
    q.addQueryItem(u"s"_s, neteaseSearchQuery(m_title, normaliseArtist(m_artist)));
    q.addQueryItem(u"type"_s, u"1"_s);
    q.addQueryItem(u"limit"_s, u"10"_s);
    url.setQuery(q);

    setStatus(LyricProvider::NeteaseSynced, u"loading"_s);
    const qint64 req = m_req;
    auto* reply = get(url, netEaseHeaders());
    connect(reply, &QNetworkReply::finished, this, [this, reply, req, cap] {
        dropReply(reply);
        if (req != m_req) {
            return;
        }
        if (reply->error() != QNetworkReply::NoError) {
            setStatus(LyricProvider::NeteaseSynced, u"error"_s, reply->errorString());
            failCapability(cap, true);
            return;
        }
        const QJsonObject root = QJsonDocument::fromJson(reply->readAll()).object();
        const QJsonArray songs = root.value(u"result"_s).toObject().value(u"songs"_s).toArray();
        const QVector<qint64> ids
            = neteaseMatches(songs, m_title, normaliseArtist(m_artist), m_duration);
        if (ids.isEmpty()) {
            setStatus(LyricProvider::NeteaseSynced, u"not_found"_s);
            completeCapability(cap, false);
            return;
        }
        fetchNeteaseLyrics(ids.first(), cap);
    });
}

void Lyrics::fetchNeteaseLyrics(qint64 id, quint64 capabilityToken) {
    QUrl url(kNetEaseApi + u"/api/song/lyric/v1"_s);
    QUrlQuery q;
    q.addQueryItem(u"id"_s, QString::number(id));
    q.addQueryItem(u"lv"_s, u"-1"_s);
    q.addQueryItem(u"tv"_s, u"-1"_s);
    q.addQueryItem(u"rv"_s, u"-1"_s);
    q.addQueryItem(u"yv"_s, u"-1"_s);
    url.setQuery(q);

    const qint64 req = m_req;
    auto* reply = get(url, netEaseHeaders());
    connect(reply, &QNetworkReply::finished, this, [this, reply, req, capabilityToken] {
        dropReply(reply);
        if (req != m_req) {
            return;
        }
        if (reply->error() != QNetworkReply::NoError) {
            setStatus(LyricProvider::NeteaseSynced, u"error"_s, reply->errorString());
            failCapability(capabilityToken, true);
            return;
        }
        const QJsonObject o = QJsonDocument::fromJson(reply->readAll()).object();
        const QVector<LyricSource> sources = sourcesFromNetease(o, m_duration);
        if (sources.isEmpty()) {
            setStatus(LyricProvider::NeteaseSynced, u"not_found"_s);
            completeCapability(capabilityToken, false);
            return;
        }
        LyricSync best = LyricSync::Unsynced;
        for (const auto& s : sources) {
            addSource(s);
            setStatus(s.provider, u"ready"_s, providerLabel(s.provider), syncTypeString(s.sync));
            if (static_cast<int>(s.sync) > static_cast<int>(best)) {
                best = s.sync;
            }
        }
        completeCapability(capabilityToken, true, best);
        emit lyricCandidatesChanged();
        if (!anyLoading()) {
            m_graceDone = true;
        }
        evaluate();
    });
}

void Lyrics::fetchYoutube() {
    const quint64 cap = beginCapability(CapabilityEndpoint::Youtube);
    const QString videoId = resolveVideoId();
    if (videoId.isEmpty()) {
        setStatus(LyricProvider::YoutubePlain, u"not_found"_s, u"no video id"_s);
        blockCapability(cap, u"no video id"_s);
        return;
    }
    QUrl url(kYtMusicApi + u"next"_s);
    QUrlQuery q;
    q.addQueryItem(u"key"_s, kInnerTubeKey);
    q.addQueryItem(u"prettyPrint"_s, u"false"_s);
    url.setQuery(q);

    QJsonObject body;
    body.insert(u"context"_s, QJsonDocument::fromJson(kInnerTubeContext.toUtf8()).object());
    body.insert(u"videoId"_s, videoId);

    setStatus(LyricProvider::YoutubePlain, u"loading"_s);
    const qint64 req = m_req;
    auto* reply = post(url, QJsonDocument(body).toJson(QJsonDocument::Compact),
        { { "Content-Type"_ba, "application/json"_ba } });
    connect(reply, &QNetworkReply::finished, this, [this, reply, req, cap] {
        dropReply(reply);
        if (req != m_req) {
            return;
        }
        if (reply->error() != QNetworkReply::NoError) {
            setStatus(LyricProvider::YoutubePlain, u"error"_s, reply->errorString());
            failCapability(cap, true);
            return;
        }
        const QJsonObject root = QJsonDocument::fromJson(reply->readAll()).object();
        QString browseId;
        std::function<void(const QJsonValue&)> walk = [&](const QJsonValue& v) {
            if (!browseId.isEmpty()) {
                return;
            }
            if (v.isObject()) {
                const QJsonObject o = v.toObject();
                const QString id = o.value(u"browseId"_s).toString();
                if (id.startsWith(u"MPLY"_s)) {
                    browseId = id;
                    return;
                }
                for (auto it = o.begin(); it != o.end(); ++it) {
                    walk(it.value());
                }
            } else if (v.isArray()) {
                for (const auto& x : v.toArray()) {
                    walk(x);
                }
            }
        };
        walk(root);
        if (browseId.isEmpty()) {
            setStatus(LyricProvider::YoutubePlain, u"not_found"_s);
            completeCapability(cap, false);
            return;
        }

        QUrl b(kYtMusicApi + u"browse"_s);
        QUrlQuery bq;
        bq.addQueryItem(u"key"_s, kInnerTubeKey);
        bq.addQueryItem(u"prettyPrint"_s, u"false"_s);
        b.setQuery(bq);
        QJsonObject body2;
        body2.insert(u"context"_s, QJsonDocument::fromJson(kInnerTubeContext.toUtf8()).object());
        body2.insert(u"browseId"_s, browseId);

        const qint64 inner = m_req;
        auto* r2 = post(b, QJsonDocument(body2).toJson(QJsonDocument::Compact),
            { { "Content-Type"_ba, "application/json"_ba } });
        connect(r2, &QNetworkReply::finished, this, [this, r2, inner, cap] {
            dropReply(r2);
            if (inner != m_req) {
                return;
            }
            if (r2->error() != QNetworkReply::NoError) {
                setStatus(LyricProvider::YoutubePlain, u"error"_s, r2->errorString());
                failCapability(cap, true);
                return;
            }
            const QJsonObject page = QJsonDocument::fromJson(r2->readAll()).object();
            QString text;
            std::function<void(const QJsonValue&)> gather = [&](const QJsonValue& v) {
                if (v.isObject()) {
                    const QJsonObject o = v.toObject();
                    if (!o.value(u"musicDescriptionShelfRenderer"_s).isUndefined()) {
                        const QJsonObject shelf
                            = o.value(u"musicDescriptionShelfRenderer"_s).toObject();
                        for (const auto& run :
                            shelf.value(u"description"_s).toObject().value(u"runs"_s).toArray()) {
                            text += run.toObject().value(u"text"_s).toString();
                        }
                    }
                    for (auto it = o.begin(); it != o.end(); ++it) {
                        gather(it.value());
                    }
                } else if (v.isArray()) {
                    for (const auto& x : v.toArray()) {
                        gather(x);
                    }
                }
            };
            gather(page);
            if (text.trimmed().isEmpty()) {
                setStatus(LyricProvider::YoutubePlain, u"not_found"_s);
                completeCapability(cap, false);
                return;
            }
            LyricSource s;
            s.provider = LyricProvider::YoutubePlain;
            s.lines = parsePlain(text);
            s.sync = LyricSync::Unsynced;
            addSource(s);
            setStatus(s.provider, u"ready"_s, providerLabel(s.provider), u"none"_s);
            completeCapability(cap, true, s.sync);
            emit lyricCandidatesChanged();
            if (!anyLoading()) {
                m_graceDone = true;
            }
            evaluate();
        });
    });
}

// ------------------------------------------------------------------ prefs

void Lyrics::loadPrefs() {
    bool loaded = false;
    const QString path = stateDir() + u"/lyrics_prefs.json"_s;
    QFile f(path);
    if (f.open(QIODevice::ReadOnly)) {
        const QJsonDocument doc = QJsonDocument::fromJson(f.readAll());
        f.close();
        if (doc.isObject()) {
            m_prefs = LyricsPrefs::fromJson(doc.object());
            loaded = true;
        }
    }
    if (!loaded) {
        // First run: take the settings the shell's config already offers.
        const auto* svc = config::ConfigSingleton::instance()->services();
        m_prefs.order = LyricsPrefs::mergeOrder(svc->lyricsProviderOrder());
        if (!svc->lyricsTargetLang().trimmed().isEmpty()) {
            m_prefs.target = svc->lyricsTargetLang().trimmed();
        }
        m_prefs.globalOffset = svc->lyricsOffset();
        m_prefs.wordTrim = svc->lyricsTrimWord();
        m_prefs.lineTrim = svc->lyricsTrimLine();
    }
    if (m_prefs.order.isEmpty()) {
        m_prefs.order = LyricsPrefs::mergeOrder(QString());
    }
    migrateLegacyMap();
}

void Lyrics::savePrefs() {
    QDir().mkpath(stateDir());
    QSaveFile f(stateDir() + u"/lyrics_prefs.json"_s);
    if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        return;
    }
    const QByteArray bytes = QJsonDocument(m_prefs.toJson()).toJson(QJsonDocument::Compact);
    if (f.write(bytes) == bytes.size()) {
        f.commit();
    }
}

void Lyrics::migrateLegacyMap() {
    // The shell's own `lyrics_map.json`: per-track offsets and pins keyed "artist - title".
    QFile f(stateDir() + u"/lyrics_map.json"_s);
    if (!f.open(QIODevice::ReadOnly)) {
        return;
    }
    const QJsonDocument doc = QJsonDocument::fromJson(f.readAll());
    f.close();
    if (!doc.isObject()) {
        return;
    }
    bool migrated = false;
    const QJsonObject map = doc.object();
    for (auto it = map.begin(); it != map.end(); ++it) {
        const QJsonObject entry = it.value().toObject();
        if (entry.contains(u"offset"_s)) {
            m_prefs.legacyOffsets.insert(it.key(), entry.value(u"offset"_s).toDouble());
            migrated = true;
        }
        if (entry.value(u"manual"_s).toBool() && entry.contains(u"backend"_s)) {
            LyricProvider p = LyricProvider::BLyricsSynced;
            if (providerFromKey(entry.value(u"backend"_s).toString(), &p)) {
                m_prefs.legacyPins.insert(it.key(), p);
                migrated = true;
            }
        }
    }
    if (migrated) {
        savePrefs();
    }
}

QString Lyrics::trackKey() const {
    if (m_artist.isEmpty() && m_title.isEmpty()) {
        return {};
    }
    return u"%1 - %2"_s.arg(m_artist.trimmed(), m_title.trimmed());
}

QString Lyrics::bestKey() const {
    const QString videoId = resolveVideoId();
    return videoId.isEmpty() ? trackKey() : videoId;
}

QString Lyrics::resolveVideoId() const {
    if (m_title.isEmpty()) {
        return m_videoId;
    }
    // The cache is keyed on title+artist and only ever holds a real id: an empty
    // answer is never remembered, because the metadata that produces one (the
    // player's art URL, or ytm-rs's session) usually arrives after the title and
    // must still be able to resolve later.
    if (!m_resolvedId.isEmpty() && m_resolvedTitle == m_title && m_resolvedArtist == m_artist) {
        return m_resolvedId;
    }

    // Optional ytm-rs enrichment: its session can identify the live track when the
    // player's metadata lags. Without ytm-rs the adapter simply yields nothing.
    const QVector<QPair<QString, QString>> queue = m_ytm ? m_ytm->queue()
                                                         : QVector<QPair<QString, QString>>();
    const QString want = normaliseTitle(m_title);

    if (!want.isEmpty()) {
        for (const auto& [id, title] : queue) {
            if (normaliseTitle(title) == want) {
                rememberResolved(id);
                return id;
            }
        }
    }

    QString candidate = m_videoId;
    if (candidate.isEmpty()) {
        const int at = m_ytm ? m_ytm->queueIndex() : -1;
        if (at >= 0 && at < queue.size()) {
            candidate = queue.at(at).first;
        }
    }

    const auto queueTitleFor = [&queue](const QString& id) -> QString {
        for (const auto& [qid, qtitle] : queue) {
            if (qid == id) {
                return qtitle;
            }
        }
        return {};
    };
    const auto queueIndexId = [this, &queue]() -> QString {
        const int at = m_ytm ? m_ytm->queueIndex() : -1;
        return (at >= 0 && at < queue.size()) ? queue.at(at).first.trimmed() : QString();
    };

    // A cached entry or ytm queue entry for another song means this id is stale: title
    // lookups only. Both are evidence that the player's metadata (art URL / xesam:url)
    // lagged the track change, which is how a track ended up with the previous track's
    // lyrics.
    if (!candidate.isEmpty()) {
        const QString cached = cachedTitleFor(candidate);
        const QString qtitle = queueTitleFor(candidate);
        const bool cachedStale = !cached.isEmpty() && normaliseTitle(cached) != want;
        const bool queueStale = !qtitle.isEmpty() && normaliseTitle(qtitle) != want;
        if (cachedStale || queueStale) {
            qCInfo(lcLyrics) << "stale video id" << candidate
                             << "(" << (!cached.isEmpty() ? cached : qtitle) << ") for" << m_title;
            // The ytm-rs queue's current entry is the live track: use it when its
            // queue title matches (strongest evidence) or its cached title is
            // unknown/matching, instead of giving up and leaving word-synced
            // providers without a video id.
            const QString qid = queueIndexId();
            if (!qid.isEmpty() && qid != candidate) {
                const QString qat = queueTitleFor(qid);
                const QString qcached = cachedTitleFor(qid);
                if (normaliseTitle(qat) == want || qcached.isEmpty() || normaliseTitle(qcached) == want) {
                    qCInfo(lcLyrics) << "using ytm queue id" << qid << "for" << m_title;
                    rememberResolved(qid);
                    return qid;
                }
            }
            // Do not cache the empty answer: the session may still update (or already
            // has), and a later refresh/resolve must be able to find the id.
            forgetResolved();
            return {};
        }
    }
    // Prefer the queue's current entry when the player gave us nothing usable, but only
    // if the queue's own title does not contradict the playing track.
    if (candidate.isEmpty() || normaliseTitle(queueTitleFor(candidate)) != want) {
        const QString qid = queueIndexId();
        const QString qat = queueTitleFor(qid);
        if (!qid.isEmpty() && (qat.isEmpty() || normaliseTitle(qat) == want)) {
            candidate = qid;
        }
    }
    if (candidate.isEmpty()) {
        forgetResolved();
        return {};
    }
    rememberResolved(candidate);
    return candidate;
}

void Lyrics::rememberResolved(const QString& id) const {
    m_resolvedTitle = m_title;
    m_resolvedArtist = m_artist;
    m_resolvedId = id;
}

void Lyrics::forgetResolved() const {
    m_resolvedTitle.clear();
    m_resolvedArtist.clear();
    m_resolvedId.clear();
}

std::optional<LyricProvider> Lyrics::pinnedProvider() const {
    const QString videoId = resolveVideoId();
    if (!videoId.isEmpty()) {
        const auto at = m_prefs.pins.constFind(videoId);
        if (at != m_prefs.pins.constEnd()) {
            return at.value();
        }
    }
    const QString key = trackKey();
    if (!key.isEmpty()) {
        const auto at = m_prefs.pins.constFind(key);
        if (at != m_prefs.pins.constEnd()) {
            return at.value();
        }
    }
    return std::nullopt;
}

qreal Lyrics::offsetFor(LyricProvider provider, bool wordSynced) const {
    const QString videoId = resolveVideoId();
    qreal song = videoId.isEmpty() ? 0.0 : m_prefs.songOffset(videoId, provider);
    if (qFuzzyIsNull(song)) {
        const QString key = trackKey();
        if (!key.isEmpty() && key != videoId) {
            song = m_prefs.songOffset(key, provider);
        }
    }
    return m_prefs.globalOffset + song + (wordSynced ? m_prefs.wordTrim : m_prefs.lineTrim);
}

void Lyrics::rememberTitle(const QString& videoId, const QString& title) const {
    if (videoId.isEmpty())
        return;
    // The id-title map only exists to avoid repeated disk lookups for the current
    // session; keep it bounded so long-running sessions do not grow forever.
    if (m_idTitleCache.size() >= 512)
        m_idTitleCache.clear();
    m_idTitleCache.insert(videoId, title);
}

QString Lyrics::cachedTitleFor(const QString& videoId) const {
    const auto at = m_idTitleCache.constFind(videoId);
    if (at != m_idTitleCache.constEnd()) {
        return at.value();
    }
    QString title;
    m_disk.load(videoId, nullptr, nullptr, &title, nullptr);
    rememberTitle(videoId, title);
    return title;
}

// ------------------------------------------------------------------ plumbing

QNetworkReply* Lyrics::get(const QUrl& url,
    const QVector<QPair<QByteArray, QByteArray>>& headers) {
    QNetworkRequest req(url);
    req.setTransferTimeout(k_transferTimeoutMs);
    // Qt's HTTP/2 stack completes these provider requests with "Host requires
    // authentication" even when the server answers normally; HTTP/1.1 is clean.
    req.setAttribute(QNetworkRequest::Http2AllowedAttribute, false);
    for (const auto& [k, v] : headers) {
        req.setRawHeader(k, v);
    }
    auto* reply = m_nam->get(req);
    m_inflight.insert(reply);
    return reply;
}

QNetworkReply* Lyrics::post(const QUrl& url, const QByteArray& body,
    const QVector<QPair<QByteArray, QByteArray>>& headers) {
    QNetworkRequest req(url);
    req.setTransferTimeout(k_transferTimeoutMs);
    req.setAttribute(QNetworkRequest::Http2AllowedAttribute, false);
    for (const auto& [k, v] : headers) {
        req.setRawHeader(k, v);
    }
    auto* reply = m_nam->post(req, body);
    m_inflight.insert(reply);
    return reply;
}

void Lyrics::onPreferredBackendConfigChanged() {
    const LyricsBackend desired = config::ConfigSingleton::instance()->services()->lyricsBackend();
    if (desired == m_preferredBackend) {
        return;
    }
    m_preferredBackend = desired;
    emit preferredBackendChanged();
    scheduleLoad();
}

void Lyrics::onLyricsDirChanged() {
    scheduleLoad();
}

const QString& Lyrics::stateDir() {
    static const QString dir = [] {
        QString base = QStandardPaths::writableLocation(QStandardPaths::GenericStateLocation);
        if (base.isEmpty()) {
            base = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation);
        }
        return base + u"/caelestia-shell"_s;
    }();
    return dir;
}

const QString& Lyrics::cacheDir() {
    static const QString dir = [] {
        return QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation)
            + u"/caelestia-shell"_s;
    }();
    return dir;
}

QString Lyrics::lyricsDir() {
    QString dir = config::ConfigSingleton::instance()->paths()->lyricsDir();
    if (dir.isEmpty()) {
        return {};
    }
    if (dir == u"~"_s) {
        dir = QDir::homePath();
    } else if (dir.startsWith(u"~/"_s)) {
        dir.replace(0, 1, QDir::homePath());
    }
    while (dir.endsWith(u'/') && dir.size() > 1) {
        dir.chop(1);
    }
    return dir;
}

QString Lyrics::cleanArtistQuery(const QString& artist) {
    return normaliseArtist(artist);
}

QString Lyrics::primaryArtistQuery(const QString& artist) {
    const QString a = normaliseArtist(artist);
    static const QRegularExpression k_sep(
        uR"(\s*(,|&|/|;|\bfeat\.?\b|\bft\.?\b)\s*)"_s, QRegularExpression::CaseInsensitiveOption);
    const qsizetype at = a.indexOf(k_sep);
    return (at > 0 ? a.left(at) : a).trimmed();
}

QString Lyrics::cleanTitleQuery(const QString& title) {
    QString t = title.trimmed();
    static const QRegularExpression k_brackets(
        uR"(\s*[\(\[]\s*(feat\.?|ft\.?|with|prod\.?|remix|live|version|radio edit)[^\)\]]*[\)\]]$)"_s,
        QRegularExpression::CaseInsensitiveOption);
    t.remove(k_brackets);
    return t.trimmed();
}

QString Lyrics::backendKey(LyricsBackend value) {
    switch (value) {
    case LyricsBackend::Local:
        return u"Local"_s;
    case LyricsBackend::Boidu:
        return u"Boidu"_s;
    case LyricsBackend::LyricsPlus:
        return u"LyricsPlus"_s;
    case LyricsBackend::Unison:
        return u"Unison"_s;
    case LyricsBackend::Portato:
        return u"Portato"_s;
    case LyricsBackend::LRCLIB:
        return u"LRCLIB"_s;
    case LyricsBackend::NetEase:
        return u"NetEase"_s;
    case LyricsBackend::BiniLyrics:
        return u"BiniLyrics"_s;
    case LyricsBackend::Legato:
        return u"Legato"_s;
    case LyricsBackend::Youtube:
        return u"Youtube"_s;
    case LyricsBackend::OriginalRetimed:
        return u"OriginalRetimed"_s;
    case LyricsBackend::Auto:
    default:
        return u"Auto"_s;
    }
}

QString Lyrics::backendLabel(LyricsBackend value) {
    switch (value) {
    case LyricsBackend::Local:
        return u"Local file"_s;
    case LyricsBackend::Boidu:
        return u"Apple Music (Better Lyrics)"_s;
    case LyricsBackend::LyricsPlus:
        return u"LyricsPlus"_s;
    case LyricsBackend::Unison:
        return u"Unison"_s;
    case LyricsBackend::Portato:
        return u"QQ Music (Portato)"_s;
    case LyricsBackend::LRCLIB:
        return u"LRCLib"_s;
    case LyricsBackend::NetEase:
        return u"NetEase Cloud Music"_s;
    case LyricsBackend::BiniLyrics:
        return u"BiniLyrics"_s;
    case LyricsBackend::Legato:
        return u"KuGou (Legato)"_s;
    case LyricsBackend::Youtube:
        return u"YouTube Music"_s;
    case LyricsBackend::OriginalRetimed:
        return u"Original (retimed)"_s;
    case LyricsBackend::Auto:
    default:
        return u"Automatic"_s;
    }
}

QVariantList Lyrics::buildRichLines(const QVector<LyricLine>& lines) {
    QVariantList out;
    out.reserve(lines.size());
    for (const LyricLine& l : lines) {
        QVariantMap m;
        m.insert(u"time"_s, l.time);
        m.insert(u"endTime"_s, l.endTime);
        m.insert(u"text"_s, l.text);
        m.insert(u"isWordSynced"_s, !l.words.isEmpty());
        m.insert(u"groups"_s, groupVariant(l.words));
        m.insert(u"bgGroups"_s, groupVariant(l.bgWords));
        m.insert(u"bgText"_s, l.bgText);
        m.insert(u"translation"_s, l.translation);
        m.insert(u"romanization"_s, l.romanization);
        m.insert(u"agent"_s, l.agent);
        m.insert(u"oppositeTurn"_s, l.oppositeTurn);
        m.insert(u"instrumental"_s, l.instrumental);
        out.append(m);
    }
    return out;
}

} // namespace caelestia::shell::services
