#include "appearanceconfig.hpp"

#include <algorithm>
#include <cmath>

#include "tokens.hpp"

namespace caelestia::shell::config {

namespace {

int scaledPositive(int raw, qreal eff) {
    return (raw > 0 && eff > 0) ? std::max(1, static_cast<int>(std::lround(raw * eff))) : 0;
}

// Helper: connect all changed signals from a token object to a single valuesChanged signal,
// plus connect the local scaleChanged signal.
template <typename Source, typename Target> void connectTokenSignals(Source* source, Target* target) {
    const auto* meta = source->metaObject();

    for (int i = meta->propertyOffset(); i < meta->propertyCount(); ++i) {
        const auto prop = meta->property(i);

        if (prop.hasNotifySignal())
            QObject::connect(source, prop.notifySignal(), target,
                target->metaObject()->method(target->metaObject()->indexOfSignal("valuesChanged()")));
    }

    QObject::connect(target, &Target::scaleChanged, target, &Target::valuesChanged);
}

} // namespace

// AppearanceRounding

void AppearanceRounding::bindTokens(RoundingTokens* tokens) {
    m_tokens = tokens;
    connectTokenSignals(tokens, this);
}

void AppearanceRounding::setParentScale(qreal scale) {
    const qreal clamped = std::clamp(scale, 0.5, 2.0);
    if (qFuzzyCompare(m_parentScale, clamped))
        return;
    m_parentScale = clamped;
    emit valuesChanged();
}

int AppearanceRounding::extraSmall() const {
    const qreal eff = std::clamp(m_parentScale, 0.5, 2.0) * m_scale;
    return m_tokens ? static_cast<int>(std::lround(m_tokens->extraSmall() * eff)) : 0;
}

int AppearanceRounding::small() const {
    const qreal eff = std::clamp(m_parentScale, 0.5, 2.0) * m_scale;
    return m_tokens ? static_cast<int>(std::lround(m_tokens->small() * eff)) : 0;
}

int AppearanceRounding::medium() const {
    const qreal eff = std::clamp(m_parentScale, 0.5, 2.0) * m_scale;
    return m_tokens ? static_cast<int>(std::lround(m_tokens->medium() * eff)) : 0;
}

int AppearanceRounding::large() const {
    const qreal eff = std::clamp(m_parentScale, 0.5, 2.0) * m_scale;
    return m_tokens ? static_cast<int>(std::lround(m_tokens->large() * eff)) : 0;
}

int AppearanceRounding::largeIncreased() const {
    const qreal eff = std::clamp(m_parentScale, 0.5, 2.0) * m_scale;
    return m_tokens ? static_cast<int>(std::lround(m_tokens->largeIncreased() * eff)) : 0;
}

int AppearanceRounding::extraLarge() const {
    const qreal eff = std::clamp(m_parentScale, 0.5, 2.0) * m_scale;
    return m_tokens ? static_cast<int>(std::lround(m_tokens->extraLarge() * eff)) : 0;
}

int AppearanceRounding::extraLargeIncreased() const {
    const qreal eff = std::clamp(m_parentScale, 0.5, 2.0) * m_scale;
    return m_tokens ? static_cast<int>(std::lround(m_tokens->extraLargeIncreased() * eff)) : 0;
}

int AppearanceRounding::extraExtraLarge() const {
    const qreal eff = std::clamp(m_parentScale, 0.5, 2.0) * m_scale;
    return m_tokens ? static_cast<int>(std::lround(m_tokens->extraExtraLarge() * eff)) : 0;
}

int AppearanceRounding::full() const {
    return m_tokens ? m_tokens->full() : 0;
}

// AppearanceSpacing

void AppearanceSpacing::bindTokens(SpacingTokens* tokens) {
    m_tokens = tokens;
    connectTokenSignals(tokens, this);
}

void AppearanceSpacing::setParentScale(qreal scale) {
    const qreal clamped = std::clamp(scale, 0.5, 2.0);
    if (qFuzzyCompare(m_parentScale, clamped))
        return;
    m_parentScale = clamped;
    emit valuesChanged();
}

int AppearanceSpacing::extraSmall() const {
    const qreal eff = std::clamp(m_parentScale, 0.5, 2.0) * m_scale;
    return m_tokens ? scaledPositive(m_tokens->extraSmall(), eff) : 0;
}

int AppearanceSpacing::small() const {
    const qreal eff = std::clamp(m_parentScale, 0.5, 2.0) * m_scale;
    return m_tokens ? scaledPositive(m_tokens->small(), eff) : 0;
}

int AppearanceSpacing::medium() const {
    const qreal eff = std::clamp(m_parentScale, 0.5, 2.0) * m_scale;
    return m_tokens ? scaledPositive(m_tokens->medium(), eff) : 0;
}

int AppearanceSpacing::large() const {
    const qreal eff = std::clamp(m_parentScale, 0.5, 2.0) * m_scale;
    return m_tokens ? scaledPositive(m_tokens->large(), eff) : 0;
}

int AppearanceSpacing::largeIncreased() const {
    const qreal eff = std::clamp(m_parentScale, 0.5, 2.0) * m_scale;
    return m_tokens ? scaledPositive(m_tokens->largeIncreased(), eff) : 0;
}

int AppearanceSpacing::extraLarge() const {
    const qreal eff = std::clamp(m_parentScale, 0.5, 2.0) * m_scale;
    return m_tokens ? scaledPositive(m_tokens->extraLarge(), eff) : 0;
}

int AppearanceSpacing::extraLargeIncreased() const {
    const qreal eff = std::clamp(m_parentScale, 0.5, 2.0) * m_scale;
    return m_tokens ? scaledPositive(m_tokens->extraLargeIncreased(), eff) : 0;
}

int AppearanceSpacing::extraExtraLarge() const {
    const qreal eff = std::clamp(m_parentScale, 0.5, 2.0) * m_scale;
    return m_tokens ? scaledPositive(m_tokens->extraExtraLarge(), eff) : 0;
}

// AppearancePadding

void AppearancePadding::bindTokens(PaddingTokens* tokens) {
    m_tokens = tokens;
    connectTokenSignals(tokens, this);
}

void AppearancePadding::setParentScale(qreal scale) {
    const qreal clamped = std::clamp(scale, 0.5, 2.0);
    if (qFuzzyCompare(m_parentScale, clamped))
        return;
    m_parentScale = clamped;
    emit valuesChanged();
}

int AppearancePadding::extraSmall() const {
    const qreal eff = std::clamp(m_parentScale, 0.5, 2.0) * m_scale;
    return m_tokens ? scaledPositive(m_tokens->extraSmall(), eff) : 0;
}

int AppearancePadding::small() const {
    const qreal eff = std::clamp(m_parentScale, 0.5, 2.0) * m_scale;
    return m_tokens ? scaledPositive(m_tokens->small(), eff) : 0;
}

int AppearancePadding::medium() const {
    const qreal eff = std::clamp(m_parentScale, 0.5, 2.0) * m_scale;
    return m_tokens ? scaledPositive(m_tokens->medium(), eff) : 0;
}

int AppearancePadding::large() const {
    const qreal eff = std::clamp(m_parentScale, 0.5, 2.0) * m_scale;
    return m_tokens ? scaledPositive(m_tokens->large(), eff) : 0;
}

int AppearancePadding::largeIncreased() const {
    const qreal eff = std::clamp(m_parentScale, 0.5, 2.0) * m_scale;
    return m_tokens ? scaledPositive(m_tokens->largeIncreased(), eff) : 0;
}

int AppearancePadding::extraLarge() const {
    const qreal eff = std::clamp(m_parentScale, 0.5, 2.0) * m_scale;
    return m_tokens ? scaledPositive(m_tokens->extraLarge(), eff) : 0;
}

int AppearancePadding::extraLargeIncreased() const {
    const qreal eff = std::clamp(m_parentScale, 0.5, 2.0) * m_scale;
    return m_tokens ? scaledPositive(m_tokens->extraLargeIncreased(), eff) : 0;
}

int AppearancePadding::extraExtraLarge() const {
    const qreal eff = std::clamp(m_parentScale, 0.5, 2.0) * m_scale;
    return m_tokens ? scaledPositive(m_tokens->extraExtraLarge(), eff) : 0;
}

// AnimDurations

void AnimDurations::bindTokens(AnimDurationTokens* tokens) {
    m_tokens = tokens;
    connectTokenSignals(tokens, this);
}

int AnimDurations::small() const {
    return m_tokens ? static_cast<int>(m_tokens->small() * m_scale) : 0;
}

int AnimDurations::normal() const {
    return m_tokens ? static_cast<int>(m_tokens->normal() * m_scale) : 0;
}

int AnimDurations::large() const {
    return m_tokens ? static_cast<int>(m_tokens->large() * m_scale) : 0;
}

int AnimDurations::extraLarge() const {
    return m_tokens ? static_cast<int>(m_tokens->extraLarge() * m_scale) : 0;
}

int AnimDurations::expressiveFastSpatial() const {
    return m_tokens ? static_cast<int>(m_tokens->expressiveFastSpatial() * m_scale) : 0;
}

int AnimDurations::expressiveDefaultSpatial() const {
    return m_tokens ? static_cast<int>(m_tokens->expressiveDefaultSpatial() * m_scale) : 0;
}

int AnimDurations::expressiveSlowSpatial() const {
    return m_tokens ? static_cast<int>(m_tokens->expressiveSlowSpatial() * m_scale) : 0;
}

int AnimDurations::expressiveFastEffects() const {
    return m_tokens ? static_cast<int>(m_tokens->expressiveFastEffects() * m_scale) : 0;
}

int AnimDurations::expressiveDefaultEffects() const {
    return m_tokens ? static_cast<int>(m_tokens->expressiveDefaultEffects() * m_scale) : 0;
}

int AnimDurations::expressiveSlowEffects() const {
    return m_tokens ? static_cast<int>(m_tokens->expressiveSlowEffects() * m_scale) : 0;
}

} // namespace caelestia::shell::config
