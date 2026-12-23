#include "lyriccapability.hpp"

#include <algorithm>
#include <cmath>
#include <initializer_list>

namespace caelestia::shell::services {

using Qt::StringLiterals::operator""_s;

namespace {

constexpr int kMaxAttempts = 3;

bool sameIdentity(const CapabilityIdentity& a, const CapabilityIdentity& b) {
    return a.artist == b.artist && a.title == b.title && a.album == b.album
           && a.videoId == b.videoId && std::abs(a.duration - b.duration) < 0.01
           && a.tokenGeneration == b.tokenGeneration
           && a.tokenFingerprint == b.tokenFingerprint;
}

QString durKey(qreal duration) {
    return QString::number(qRound(duration * 100.0));
}

} // namespace

LyricCapabilityChecker::LyricCapabilityChecker() {
    for (int i = 0; i < kCapabilityEndpointCount; ++i) {
        m_probes[static_cast<std::size_t>(i)].endpoint = static_cast<CapabilityEndpoint>(i);
    }
}

LyricCapabilityChecker::Probe& LyricCapabilityChecker::probe(CapabilityEndpoint endpoint) {
    return m_probes[static_cast<std::size_t>(endpoint)];
}

const LyricCapabilityChecker::Probe& LyricCapabilityChecker::probe(CapabilityEndpoint endpoint) const {
    return m_probes[static_cast<std::size_t>(endpoint)];
}

LyricCapabilityChecker::Probe* LyricCapabilityChecker::probeForToken(quint64 token) {
    if (token == 0) {
        return nullptr;
    }
    for (auto& p : m_probes) {
        if (p.token == token) {
            return &p;
        }
    }
    return nullptr;
}

int LyricCapabilityChecker::maxAttempts() {
    return kMaxAttempts;
}

QString LyricCapabilityChecker::endpointKey(CapabilityEndpoint endpoint) {
    switch (endpoint) {
    case CapabilityEndpoint::LocalFile:
        return u"local"_s;
    case CapabilityEndpoint::BetterLyricsStream:
        return u"better-lyrics-stream"_s;
    case CapabilityEndpoint::BoiduDirect:
        return u"boidu-direct"_s;
    case CapabilityEndpoint::Unison:
        return u"unison"_s;
    case CapabilityEndpoint::LrclibSearch:
        return u"lrclib-search"_s;
    case CapabilityEndpoint::Youtube:
        return u"youtube"_s;
    case CapabilityEndpoint::LyricsPlus:
        return u"lyricsplus"_s;
    case CapabilityEndpoint::PortatoDirect:
        return u"portato-direct"_s;
    case CapabilityEndpoint::Netease:
        return u"netease"_s;
    case CapabilityEndpoint::Count:
        break;
    }
    return {};
}

QString LyricCapabilityChecker::endpointLabel(CapabilityEndpoint endpoint) {
    switch (endpoint) {
    case CapabilityEndpoint::LocalFile:
        return u"Local file"_s;
    case CapabilityEndpoint::BetterLyricsStream:
        return u"Better Lyrics/BiniLyrics/Legato"_s;
    case CapabilityEndpoint::BoiduDirect:
        return u"Better Lyrics (Boidu direct)"_s;
    case CapabilityEndpoint::Unison:
        return u"Unison"_s;
    case CapabilityEndpoint::LrclibSearch:
        return u"LRCLib"_s;
    case CapabilityEndpoint::Youtube:
        return u"YouTube Music"_s;
    case CapabilityEndpoint::LyricsPlus:
        return u"LyricsPlus"_s;
    case CapabilityEndpoint::PortatoDirect:
        return u"QQ Music (Portato)"_s;
    case CapabilityEndpoint::Netease:
        return u"NetEase Cloud Music"_s;
    case CapabilityEndpoint::Count:
        break;
    }
    return {};
}

LyricSync LyricCapabilityChecker::maxSync(CapabilityEndpoint endpoint) {
    switch (endpoint) {
    case CapabilityEndpoint::LocalFile:
        return LyricSync::Line;
    case CapabilityEndpoint::BetterLyricsStream:
        return LyricSync::Syllable;
    case CapabilityEndpoint::BoiduDirect:
        return LyricSync::Syllable;
    case CapabilityEndpoint::Unison:
        return LyricSync::Syllable;
    case CapabilityEndpoint::LrclibSearch:
        return LyricSync::Line;
    case CapabilityEndpoint::Youtube:
        return LyricSync::Unsynced;
    case CapabilityEndpoint::LyricsPlus:
        return LyricSync::Syllable;
    case CapabilityEndpoint::PortatoDirect:
        return LyricSync::Word;
    case CapabilityEndpoint::Netease:
        return LyricSync::Word;
    case CapabilityEndpoint::Count:
        break;
    }
    return LyricSync::Unsynced;
}

bool LyricCapabilityChecker::isEnabled(CapabilityEndpoint endpoint, const LyricsPrefs& prefs) {
    const auto any = [&prefs](std::initializer_list<LyricProvider> providers) {
        return std::ranges::any_of(providers, [&prefs](LyricProvider p) { return prefs.enabled(p); });
    };
    switch (endpoint) {
    case CapabilityEndpoint::LocalFile:
        return prefs.enabled(LyricProvider::LocalFile);
    case CapabilityEndpoint::BetterLyricsStream:
        return any({ LyricProvider::BLyricsRich, LyricProvider::BLyricsSynced,
            LyricProvider::BinimumRich, LyricProvider::BinimumSynced, LyricProvider::LegatoSynced,
            LyricProvider::PortatoRich, LyricProvider::LrclibSynced, LyricProvider::LrclibPlain });
    case CapabilityEndpoint::BoiduDirect:
        return any({ LyricProvider::BLyricsRich, LyricProvider::BLyricsSynced });
    case CapabilityEndpoint::Unison:
        return any({ LyricProvider::UnisonRich, LyricProvider::UnisonWord,
            LyricProvider::UnisonSynced, LyricProvider::UnisonPlain });
    case CapabilityEndpoint::LrclibSearch:
        return any({ LyricProvider::LrclibSynced, LyricProvider::LrclibPlain });
    case CapabilityEndpoint::Youtube:
        return prefs.enabled(LyricProvider::YoutubePlain);
    case CapabilityEndpoint::LyricsPlus:
        return prefs.enabled(LyricProvider::LyricsPlusSynced);
    case CapabilityEndpoint::PortatoDirect:
        return prefs.enabled(LyricProvider::PortatoRich);
    case CapabilityEndpoint::Netease:
        return any({ LyricProvider::NeteaseWord, LyricProvider::NeteaseSynced,
            LyricProvider::NeteasePlain });
    case CapabilityEndpoint::Count:
        break;
    }
    return false;
}

QString LyricCapabilityChecker::signature(
    CapabilityEndpoint endpoint, const CapabilityIdentity& identity) {
    const QString id = identity.videoId.trimmed();
    const QString title = identity.title.trimmed();
    const QString artist = identity.artist.trimmed();
    const QString album = identity.album.trimmed();
    const QString dur = durKey(identity.duration);
    const QChar sep(0x1f);
    switch (endpoint) {
    case CapabilityEndpoint::LocalFile:
        return artist + sep + title;
    case CapabilityEndpoint::BetterLyricsStream:
        return id + sep + title + sep + artist + sep + dur + sep + album + sep
               + QString::number(identity.tokenGeneration) + sep + identity.tokenFingerprint;
    case CapabilityEndpoint::BoiduDirect:
        return title + sep + artist + sep + dur + sep + album;
    case CapabilityEndpoint::Unison:
        return id + sep + title + sep + artist + sep + dur + sep + album;
    case CapabilityEndpoint::LrclibSearch:
        return title + sep + artist + sep + dur;
    case CapabilityEndpoint::Youtube:
        return id;
    case CapabilityEndpoint::LyricsPlus:
        return title + sep + artist + sep + dur + sep + album;
    case CapabilityEndpoint::PortatoDirect:
        return title + sep + artist + sep + dur;
    case CapabilityEndpoint::Netease:
        return title + sep + artist + sep + dur;
    case CapabilityEndpoint::Count:
        break;
    }
    return {};
}

bool LyricCapabilityChecker::relevant(
    CapabilityEndpoint endpoint, LyricSync activeSync, const LyricsPrefs& prefs) {
    if (!isEnabled(endpoint, prefs)) {
        return false;
    }
    // With no lyrics at all every enabled source matters; once a source is active only
    // endpoints capable of a strictly finer class can improve the result.
    return activeSync == LyricSync::Unsynced
           || static_cast<int>(maxSync(endpoint)) > static_cast<int>(activeSync);
}

CapabilityProbeState LyricCapabilityChecker::effectiveState(
    const Probe& p, CapabilityEndpoint endpoint, const CapabilityIdentity& identity) const {
    if (p.state == CapabilityProbeState::Idle) {
        return CapabilityProbeState::Idle;
    }
    if (p.signature != signature(endpoint, identity)) {
        // An in-flight request for old metadata is still pending; its completion will
        // mark the evidence stale instead of completing the current probe.
        return p.state == CapabilityProbeState::Pending ? CapabilityProbeState::Pending
                                                         : CapabilityProbeState::Stale;
    }
    return p.state;
}

void LyricCapabilityChecker::reset(const CapabilityIdentity& identity) {
    for (int i = 0; i < kCapabilityEndpointCount; ++i) {
        Probe p;
        p.endpoint = static_cast<CapabilityEndpoint>(i);
        m_probes[static_cast<std::size_t>(i)] = p;
    }
    m_identity = identity;
    m_initialized = true;
}

void LyricCapabilityChecker::updateIdentity(const CapabilityIdentity& identity) {
    if (!m_initialized) {
        reset(identity);
        return;
    }
    if (sameIdentity(m_identity, identity)) {
        return;
    }
    m_identity = identity;
    for (int i = 0; i < kCapabilityEndpointCount; ++i) {
        auto& p = m_probes[static_cast<std::size_t>(i)];
        if (p.state == CapabilityProbeState::Idle
            || p.state == CapabilityProbeState::Pending) {
            continue;
        }
        const auto endpoint = static_cast<CapabilityEndpoint>(i);
        if (p.signature == signature(endpoint, identity)) {
            continue;
        }
        p.state = CapabilityProbeState::Stale;
        p.foundSync = LyricSync::Unsynced;
        p.attempts = 0;
        p.failures = 0;
        p.retryable = false;
        p.blockedReason.clear();
        p.signature.clear();
    }
}

quint64 LyricCapabilityChecker::begin(CapabilityEndpoint endpoint) {
    if (!m_initialized) {
        reset({});
    }
    auto& p = probe(endpoint);
    p.endpoint = endpoint;
    p.state = CapabilityProbeState::Pending;
    p.foundSync = LyricSync::Unsynced;
    p.retryable = false;
    p.blockedReason.clear();
    p.signature = signature(endpoint, m_identity);
    p.token = ++m_nextToken;
    p.attempts += 1;
    return p.token;
}

void LyricCapabilityChecker::complete(quint64 token, bool found, LyricSync sync) {
    auto* p = probeForToken(token);
    if (!p) {
        return;
    }
    const CapabilityEndpoint endpoint = p->endpoint;
    p->token = 0;
    if (p->signature != signature(endpoint, m_identity)) {
        p->state = CapabilityProbeState::Stale;
        p->foundSync = LyricSync::Unsynced;
        p->attempts = 0;
        p->failures = 0;
        p->retryable = false;
        p->blockedReason.clear();
        return;
    }
    if (found) {
        p->state = CapabilityProbeState::Found;
        p->foundSync = sync;
        p->failures = 0;
    } else {
        p->state = CapabilityProbeState::NotFound;
        p->foundSync = LyricSync::Unsynced;
        p->failures = 0;
    }
    p->retryable = false;
    p->blockedReason.clear();
}

void LyricCapabilityChecker::completeNotFound(quint64 token) {
    complete(token, false, LyricSync::Unsynced);
}

void LyricCapabilityChecker::fail(quint64 token, bool retryable) {
    auto* p = probeForToken(token);
    if (!p) {
        return;
    }
    const CapabilityEndpoint endpoint = p->endpoint;
    p->token = 0;
    if (p->signature != signature(endpoint, m_identity)) {
        p->state = CapabilityProbeState::Stale;
        p->foundSync = LyricSync::Unsynced;
        p->attempts = 0;
        p->failures = 0;
        p->retryable = false;
        p->blockedReason.clear();
        return;
    }
    p->state = CapabilityProbeState::Failed;
    p->foundSync = LyricSync::Unsynced;
    p->failures += 1;
    p->retryable = retryable && p->attempts < kMaxAttempts;
    p->blockedReason.clear();
}

void LyricCapabilityChecker::block(quint64 token, const QString& reason) {
    auto* p = probeForToken(token);
    if (!p) {
        return;
    }
    const CapabilityEndpoint endpoint = p->endpoint;
    p->token = 0;
    if (p->signature != signature(endpoint, m_identity)) {
        p->state = CapabilityProbeState::Stale;
        p->attempts = 0;
        p->failures = 0;
        p->retryable = false;
        p->blockedReason.clear();
        return;
    }
    p->state = CapabilityProbeState::Blocked;
    p->foundSync = LyricSync::Unsynced;
    p->attempts = 0;
    p->failures = 0;
    p->retryable = false;
    p->blockedReason = reason;
}

bool LyricCapabilityChecker::isPending(CapabilityEndpoint endpoint) const {
    return probe(endpoint).state == CapabilityProbeState::Pending;
}

CapabilityAssessment LyricCapabilityChecker::assess(
    LyricSync activeSync, const LyricsPrefs& prefs, const CapabilityIdentity& identity) const {
    CapabilityAssessment a;
    a.activeSync = activeSync;
    a.bestFoundSync = activeSync;
    a.maxPotentialSync = activeSync;

    for (int i = 0; i < kCapabilityEndpointCount; ++i) {
        const auto endpoint = static_cast<CapabilityEndpoint>(i);
        if (!isEnabled(endpoint, prefs)) {
            continue;
        }
        a.maxPotentialSync = static_cast<LyricSync>(std::max(static_cast<int>(a.maxPotentialSync),
            static_cast<int>(maxSync(endpoint))));
        const Probe& p = probe(endpoint);
        const CapabilityProbeState state = effectiveState(p, endpoint, identity);
        if (state == CapabilityProbeState::Found && p.foundSync > a.bestFoundSync) {
            a.bestFoundSync = p.foundSync;
        }
        if (!relevant(endpoint, activeSync, prefs)) {
            continue;
        }
        switch (state) {
        case CapabilityProbeState::Idle:
        case CapabilityProbeState::Stale:
            a.workEndpoints.append(endpoint);
            a.incomplete = true;
            break;
        case CapabilityProbeState::Pending:
            a.pending = true;
            a.incomplete = true;
            a.pendingEndpoints.append(endpoint);
            break;
        case CapabilityProbeState::Blocked:
            a.blocked = true;
            a.incomplete = true;
            if (a.reason.isEmpty()) {
                a.reason = p.blockedReason.isEmpty() ? u"blocked"_s : p.blockedReason;
            }
            break;
        case CapabilityProbeState::Failed:
            if (p.retryable && p.attempts < kMaxAttempts) {
                a.temporaryFailure = true;
                a.incomplete = true;
                a.retryEndpoints.append(endpoint);
            } else {
                a.permanentFailure = true;
                a.failedEndpoints.append(endpoint);
            }
            break;
        case CapabilityProbeState::Found:
            if (p.foundSync > activeSync) {
                a.betterFound = true;
            }
            break;
        case CapabilityProbeState::NotFound:
            break;
        }
    }

    a.found = activeSync != LyricSync::Unsynced || a.bestFoundSync != LyricSync::Unsynced;
    a.exhausted = !a.incomplete && !a.betterFound;
    if (a.reason.isEmpty()) {
        if (a.betterFound) {
            a.reason = u"better sync found"_s;
        } else if (a.temporaryFailure) {
            a.reason = u"temporary provider failure"_s;
        } else if (a.pending) {
            a.reason = u"provider requests pending"_s;
        } else if (a.blocked) {
            a.reason = u"provider lookup blocked"_s;
        } else if (!a.workEndpoints.isEmpty()) {
            a.reason = u"provider not evaluated"_s;
        } else if (a.permanentFailure) {
            a.reason = u"providers exhausted with errors"_s;
        } else if (a.exhausted) {
            a.reason = u"all better-sync providers exhausted"_s;
        }
    }
    return a;
}

QVector<CapabilityEndpoint> LyricCapabilityChecker::endpointsToProbe(LyricSync activeSync,
    const LyricsPrefs& prefs, const CapabilityIdentity& identity, bool includeRetries) const {
    QVector<CapabilityEndpoint> out;
    for (int i = 0; i < kCapabilityEndpointCount; ++i) {
        const auto endpoint = static_cast<CapabilityEndpoint>(i);
        if (!relevant(endpoint, activeSync, prefs)) {
            continue;
        }
        const Probe& p = probe(endpoint);
        const CapabilityProbeState state = effectiveState(p, endpoint, identity);
        if (state == CapabilityProbeState::Idle || state == CapabilityProbeState::Stale) {
            out.append(endpoint);
        } else if (includeRetries && state == CapabilityProbeState::Failed && p.retryable
                   && p.attempts < kMaxAttempts) {
            out.append(endpoint);
        }
    }
    std::stable_sort(out.begin(), out.end(), [](CapabilityEndpoint a, CapabilityEndpoint b) {
        return static_cast<int>(maxSync(a)) > static_cast<int>(maxSync(b));
    });
    return out;
}

QVector<CapabilityEndpoint> LyricCapabilityChecker::retryableEndpoints(
    LyricSync activeSync, const LyricsPrefs& prefs, const CapabilityIdentity& identity) const {
    QVector<CapabilityEndpoint> out;
    for (int i = 0; i < kCapabilityEndpointCount; ++i) {
        const auto endpoint = static_cast<CapabilityEndpoint>(i);
        if (!relevant(endpoint, activeSync, prefs)) {
            continue;
        }
        const Probe& p = probe(endpoint);
        const CapabilityProbeState state = effectiveState(p, endpoint, identity);
        if (state == CapabilityProbeState::Failed && p.retryable && p.attempts < kMaxAttempts) {
            out.append(endpoint);
        }
    }
    return out;
}

bool LyricCapabilityChecker::endpointNeedsProbe(CapabilityEndpoint endpoint, LyricSync activeSync,
    const LyricsPrefs& prefs, const CapabilityIdentity& identity, bool includeRetries) const {
    return endpointsToProbe(activeSync, prefs, identity, includeRetries).contains(endpoint);
}

} // namespace caelestia::shell::services
