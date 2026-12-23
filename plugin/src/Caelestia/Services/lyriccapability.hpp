#pragma once

// Independent lyric capability checker. It does not parse, render or sweep lyrics;
// it only tracks whether each provider lookup has actually been evaluated for the
// current track identity and whether a finer sync class can still arrive. The service
// owns the network requests; this class owns the completeness/exhaustion decision so a
// line-synced answer is never mistaken for the end of the search.
//
// Per-endpoint probe evidence is the capability cache for the active track: terminal
// results (found/not-found/permanent-failure) are reused by enrichment checks and are
// invalidated only when the request identity (video id, duration, album, token) changes.
// A lyrics disk-cache hit is not capability evidence and never short-circuits a probe.

#include <array>

#include <qstring.h>
#include <qvector.h>

#include "lyricsmodel.hpp"
#include "lyricsprefs.hpp"

namespace caelestia::shell::services {

enum class CapabilityEndpoint : int {
    LocalFile = 0,
    BetterLyricsStream,
    BoiduDirect,
    Unison,
    LrclibSearch,
    Youtube,
    LyricsPlus,
    PortatoDirect,
    Netease,
    Count,
};

inline constexpr int kCapabilityEndpointCount = static_cast<int>(CapabilityEndpoint::Count);

enum class CapabilityProbeState {
    Idle,
    Pending,
    Found,
    NotFound,
    Failed,
    Blocked,
    Stale,
};

struct CapabilityIdentity {
    QString artist;
    QString title;
    QString album;
    QString videoId;
    qreal duration = 0.0;
    // Bumped whenever the Better Lyrics token is minted/refreshed; stream evidence
    // obtained before the refresh is stale.
    quint64 tokenGeneration = 0;
    // Content fingerprint of the token file; notices an external ytm-rs refresh.
    QString tokenFingerprint;
};

struct CapabilityAssessment {
    LyricSync activeSync = LyricSync::Unsynced;
    LyricSync bestFoundSync = LyricSync::Unsynced;
    LyricSync maxPotentialSync = LyricSync::Unsynced;
    bool found = false;
    bool betterFound = false;
    bool pending = false;
    bool blocked = false;
    bool temporaryFailure = false;
    bool permanentFailure = false;
    bool incomplete = false;
    bool exhausted = false;
    QVector<CapabilityEndpoint> pendingEndpoints;
    QVector<CapabilityEndpoint> workEndpoints;
    QVector<CapabilityEndpoint> retryEndpoints;
    QVector<CapabilityEndpoint> failedEndpoints;
    QString reason;
};

class LyricCapabilityChecker {
public:
    LyricCapabilityChecker();

    /// Clear all probe evidence for a new load/track. Token numbers keep increasing, so
    /// late replies from the previous generation can never complete a new probe.
    void reset(const CapabilityIdentity& identity);
    /// Metadata settled or the resolved video id/token changed. Evidence obtained for
    /// different request inputs becomes stale instead of being treated as final.
    void updateIdentity(const CapabilityIdentity& identity);

    /// Start a probe for one provider lookup. Returns a request token used to validate
    /// the reply. Replaces any previous pending attempt for the same endpoint.
    [[nodiscard]] quint64 begin(CapabilityEndpoint endpoint);
    /// Finish a probe with the best sync class it returned (or no lyrics found).
    void complete(quint64 token, bool found, LyricSync sync = LyricSync::Unsynced);
    void completeNotFound(quint64 token);
    /// The request failed. `retryable` failures get bounded retries; permanent errors
    /// (e.g. endpoint requires sign-in) are terminal for this track.
    void fail(quint64 token, bool retryable = true);
    /// The lookup could not run yet (e.g. no video id, or waiting for token refresh).
    /// Not an exhausted answer; it becomes stale once the identity changes.
    void block(quint64 token, const QString& reason);

    [[nodiscard]] CapabilityAssessment assess(
        LyricSync activeSync, const LyricsPrefs& prefs, const CapabilityIdentity& identity) const;

    /// Enabled endpoints that still need a lookup because their evidence is missing,
    /// stale, or (when `includeRetries`) temporarily failed.
    [[nodiscard]] QVector<CapabilityEndpoint> endpointsToProbe(LyricSync activeSync,
        const LyricsPrefs& prefs, const CapabilityIdentity& identity, bool includeRetries = false) const;
    [[nodiscard]] QVector<CapabilityEndpoint> retryableEndpoints(
        LyricSync activeSync, const LyricsPrefs& prefs, const CapabilityIdentity& identity) const;
    [[nodiscard]] bool endpointNeedsProbe(CapabilityEndpoint endpoint, LyricSync activeSync,
        const LyricsPrefs& prefs, const CapabilityIdentity& identity, bool includeRetries = false) const;
    [[nodiscard]] bool isPending(CapabilityEndpoint endpoint) const;

    [[nodiscard]] static bool isEnabled(CapabilityEndpoint endpoint, const LyricsPrefs& prefs);
    [[nodiscard]] static LyricSync maxSync(CapabilityEndpoint endpoint);
    [[nodiscard]] static QString signature(CapabilityEndpoint endpoint, const CapabilityIdentity& identity);
    [[nodiscard]] static QString endpointKey(CapabilityEndpoint endpoint);
    [[nodiscard]] static QString endpointLabel(CapabilityEndpoint endpoint);
    [[nodiscard]] static int maxAttempts();

private:
    struct Probe {
        CapabilityEndpoint endpoint = CapabilityEndpoint::LocalFile;
        CapabilityProbeState state = CapabilityProbeState::Idle;
        LyricSync foundSync = LyricSync::Unsynced;
        int attempts = 0;
        int failures = 0;
        bool retryable = false;
        quint64 token = 0;
        QString blockedReason;
        QString signature;
    };

    [[nodiscard]] Probe& probe(CapabilityEndpoint endpoint);
    [[nodiscard]] const Probe& probe(CapabilityEndpoint endpoint) const;
    [[nodiscard]] Probe* probeForToken(quint64 token);
    [[nodiscard]] CapabilityProbeState effectiveState(
        const Probe& p, CapabilityEndpoint endpoint, const CapabilityIdentity& identity) const;
    [[nodiscard]] static bool relevant(CapabilityEndpoint endpoint, LyricSync activeSync,
        const LyricsPrefs& prefs);

    std::array<Probe, kCapabilityEndpointCount> m_probes;
    CapabilityIdentity m_identity;
    quint64 m_nextToken = 1;
    bool m_initialized = false;
};

} // namespace caelestia::shell::services
