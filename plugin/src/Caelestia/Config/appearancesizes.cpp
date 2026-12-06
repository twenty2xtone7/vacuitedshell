#include "appearancesizes.hpp"

#include <qmetaobject.h>

#include "appearanceconfig.hpp"
#include "tokens.hpp"

namespace caelestia::shell::config {

namespace {

// Mirrors every change of a raw token node onto the scaled wrapper.
template <typename Source, typename Target> void forwardChanges(Source* source, Target* target) {
    const auto* meta = source->metaObject();
    const int signalIndex = target->metaObject()->indexOfSignal("changed()");
    for (int i = meta->propertyOffset(); i < meta->propertyCount(); ++i) {
        const auto prop = meta->property(i);
        if (prop.hasNotifySignal())
            QObject::connect(source, prop.notifySignal(), target, target->metaObject()->method(signalIndex));
    }
}

} // namespace

// AppearanceBarSizes

AppearanceBarSizes::AppearanceBarSizes(AppearanceSizes* owner)
    : m_owner(owner) {}

void AppearanceBarSizes::bindTokens(const BarTokens* tokens) {
    if (m_tokens == tokens)
        return;

    if (m_tokens) {
        disconnect(m_tokens, nullptr, this, nullptr);
        m_tokens = nullptr;
    }

    if (!tokens)
        return;

    m_tokens = tokens;
    forwardChanges(tokens, this);
}

qreal AppearanceBarSizes::scale() const {
    return m_owner ? m_owner->scale() : 1;
}

int AppearanceBarSizes::innerWidth() const {
    return m_tokens ? detail::scaledSize(m_tokens->innerWidth(), scale()) : 0;
}

int AppearanceBarSizes::windowPreviewSize() const {
    return m_tokens ? detail::scaledSize(m_tokens->windowPreviewSize(), scale()) : 0;
}

int AppearanceBarSizes::trayMenuWidth() const {
    return m_tokens ? detail::scaledSize(m_tokens->trayMenuWidth(), scale()) : 0;
}

int AppearanceBarSizes::batteryWidth() const {
    return m_tokens ? detail::scaledSize(m_tokens->batteryWidth(), scale()) : 0;
}

int AppearanceBarSizes::networkWidth() const {
    return m_tokens ? detail::scaledSize(m_tokens->networkWidth(), scale()) : 0;
}

int AppearanceBarSizes::audioWidth() const {
    return m_tokens ? detail::scaledSize(m_tokens->audioWidth(), scale()) : 0;
}

int AppearanceBarSizes::kbLayoutWidth() const {
    return m_tokens ? detail::scaledSize(m_tokens->kbLayoutWidth(), scale()) : 0;
}

// AppearanceDashboardSizes

AppearanceDashboardSizes::AppearanceDashboardSizes(AppearanceSizes* owner)
    : m_owner(owner) {}

void AppearanceDashboardSizes::bindTokens(const DashboardTokens* tokens) {
    if (m_tokens == tokens)
        return;

    if (m_tokens) {
        disconnect(m_tokens, nullptr, this, nullptr);
        m_tokens = nullptr;
    }

    if (!tokens)
        return;

    m_tokens = tokens;
    forwardChanges(tokens, this);
}

qreal AppearanceDashboardSizes::scale() const {
    return m_owner ? m_owner->scale() : 1;
}

int AppearanceDashboardSizes::tabIndicatorHeight() const {
    return m_tokens ? detail::scaledSize(m_tokens->tabIndicatorHeight(), scale()) : 0;
}

int AppearanceDashboardSizes::tabIndicatorSpacing() const {
    return m_tokens ? detail::scaledSize(m_tokens->tabIndicatorSpacing(), scale()) : 0;
}

int AppearanceDashboardSizes::userWidth() const {
    return m_tokens ? detail::scaledSize(m_tokens->userWidth(), scale()) : 0;
}

int AppearanceDashboardSizes::logoSize() const {
    return m_tokens ? detail::scaledSize(m_tokens->logoSize(), scale()) : 0;
}

int AppearanceDashboardSizes::uptimeSize() const {
    return m_tokens ? detail::scaledSize(m_tokens->uptimeSize(), scale()) : 0;
}

int AppearanceDashboardSizes::dateTimeWidth() const {
    return m_tokens ? detail::scaledSize(m_tokens->dateTimeWidth(), scale()) : 0;
}

int AppearanceDashboardSizes::mediaWidth() const {
    return m_tokens ? detail::scaledSize(m_tokens->mediaWidth(), scale()) : 0;
}

int AppearanceDashboardSizes::mediaProgressSweep() const {
    return m_tokens ? detail::scaledSize(m_tokens->mediaProgressSweep(), scale()) : 0;
}

int AppearanceDashboardSizes::mediaProgressThickness() const {
    return m_tokens ? detail::scaledSize(m_tokens->mediaProgressThickness(), scale()) : 0;
}

int AppearanceDashboardSizes::resourceProgressThickness() const {
    return m_tokens ? detail::scaledSize(m_tokens->resourceProgressThickness(), scale()) : 0;
}

int AppearanceDashboardSizes::weatherWidth() const {
    return m_tokens ? detail::scaledSize(m_tokens->weatherWidth(), scale()) : 0;
}

int AppearanceDashboardSizes::mediaCoverArtSize() const {
    return m_tokens ? detail::scaledSize(m_tokens->mediaCoverArtSize(), scale()) : 0;
}

int AppearanceDashboardSizes::mediaTabWidth() const {
    return m_tokens ? detail::scaledSize(m_tokens->mediaTabWidth(), scale()) : 0;
}

int AppearanceDashboardSizes::mediaTabHeight() const {
    return m_tokens ? detail::scaledSize(m_tokens->mediaTabHeight(), scale()) : 0;
}

int AppearanceDashboardSizes::mediaSectionWidth() const {
    return m_tokens ? detail::scaledSize(m_tokens->mediaSectionWidth(), scale()) : 0;
}

int AppearanceDashboardSizes::perfHeroCardWidth() const {
    return m_tokens ? detail::scaledSize(m_tokens->perfHeroCardWidth(), scale()) : 0;
}

int AppearanceDashboardSizes::perfUsageShapeSize() const {
    return m_tokens ? detail::scaledSize(m_tokens->perfUsageShapeSize(), scale()) : 0;
}

int AppearanceDashboardSizes::perfStorageTextWidth() const {
    return m_tokens ? detail::scaledSize(m_tokens->perfStorageTextWidth(), scale()) : 0;
}

int AppearanceDashboardSizes::perfNetworkCardWidth() const {
    return m_tokens ? detail::scaledSize(m_tokens->perfNetworkCardWidth(), scale()) : 0;
}

int AppearanceDashboardSizes::perfNetworkCardHeight() const {
    return m_tokens ? detail::scaledSize(m_tokens->perfNetworkCardHeight(), scale()) : 0;
}

int AppearanceDashboardSizes::perfBattWidth() const {
    return m_tokens ? detail::scaledSize(m_tokens->perfBattWidth(), scale()) : 0;
}

int AppearanceDashboardSizes::perfBattWidthSingle() const {
    return m_tokens ? detail::scaledSize(m_tokens->perfBattWidthSingle(), scale()) : 0;
}

int AppearanceDashboardSizes::perfBattHeight() const {
    return m_tokens ? detail::scaledSize(m_tokens->perfBattHeight(), scale()) : 0;
}

int AppearanceDashboardSizes::perfPlaceholderWidth() const {
    return m_tokens ? detail::scaledSize(m_tokens->perfPlaceholderWidth(), scale()) : 0;
}

// AppearanceLauncherSizes

AppearanceLauncherSizes::AppearanceLauncherSizes(AppearanceSizes* owner)
    : m_owner(owner) {}

void AppearanceLauncherSizes::bindTokens(const LauncherTokens* tokens) {
    if (m_tokens == tokens)
        return;

    if (m_tokens) {
        disconnect(m_tokens, nullptr, this, nullptr);
        m_tokens = nullptr;
    }

    if (!tokens)
        return;

    m_tokens = tokens;
    forwardChanges(tokens, this);
}

qreal AppearanceLauncherSizes::scale() const {
    return m_owner ? m_owner->scale() : 1;
}

int AppearanceLauncherSizes::itemWidth() const {
    return m_tokens ? detail::scaledSize(m_tokens->itemWidth(), scale()) : 0;
}

int AppearanceLauncherSizes::itemHeight() const {
    return m_tokens ? detail::scaledSize(m_tokens->itemHeight(), scale()) : 0;
}

int AppearanceLauncherSizes::wallpaperWidth() const {
    return m_tokens ? detail::scaledSize(m_tokens->wallpaperWidth(), scale()) : 0;
}

int AppearanceLauncherSizes::wallpaperHeight() const {
    return m_tokens ? detail::scaledSize(m_tokens->wallpaperHeight(), scale()) : 0;
}

int AppearanceLauncherSizes::windowSwitcherWidth() const {
    return m_tokens ? detail::scaledSize(m_tokens->windowSwitcherWidth(), scale()) : 0;
}

int AppearanceLauncherSizes::windowSwitcherHeight() const {
    return m_tokens ? detail::scaledSize(m_tokens->windowSwitcherHeight(), scale()) : 0;
}

// AppearanceNotifsSizes

AppearanceNotifsSizes::AppearanceNotifsSizes(AppearanceSizes* owner)
    : m_owner(owner) {}

void AppearanceNotifsSizes::bindTokens(const NotifsTokens* tokens) {
    if (m_tokens == tokens)
        return;

    if (m_tokens) {
        disconnect(m_tokens, nullptr, this, nullptr);
        m_tokens = nullptr;
    }

    if (!tokens)
        return;

    m_tokens = tokens;
    forwardChanges(tokens, this);
}

qreal AppearanceNotifsSizes::scale() const {
    return m_owner ? m_owner->scale() : 1;
}

int AppearanceNotifsSizes::width() const {
    return m_tokens ? detail::scaledSize(m_tokens->width(), scale()) : 0;
}

int AppearanceNotifsSizes::image() const {
    return m_tokens ? detail::scaledSize(m_tokens->image(), scale()) : 0;
}

int AppearanceNotifsSizes::badge() const {
    return m_tokens ? detail::scaledSize(m_tokens->badge(), scale()) : 0;
}

// AppearanceOsdSizes

AppearanceOsdSizes::AppearanceOsdSizes(AppearanceSizes* owner)
    : m_owner(owner) {}

void AppearanceOsdSizes::bindTokens(const OsdTokens* tokens) {
    if (m_tokens == tokens)
        return;

    if (m_tokens) {
        disconnect(m_tokens, nullptr, this, nullptr);
        m_tokens = nullptr;
    }

    if (!tokens)
        return;

    m_tokens = tokens;
    forwardChanges(tokens, this);
}

qreal AppearanceOsdSizes::scale() const {
    return m_owner ? m_owner->scale() : 1;
}

int AppearanceOsdSizes::sliderWidth() const {
    return m_tokens ? detail::scaledSize(m_tokens->sliderWidth(), scale()) : 0;
}

int AppearanceOsdSizes::sliderHeight() const {
    return m_tokens ? detail::scaledSize(m_tokens->sliderHeight(), scale()) : 0;
}

// AppearanceSessionSizes

AppearanceSessionSizes::AppearanceSessionSizes(AppearanceSizes* owner)
    : m_owner(owner) {}

void AppearanceSessionSizes::bindTokens(const SessionTokens* tokens) {
    if (m_tokens == tokens)
        return;

    if (m_tokens) {
        disconnect(m_tokens, nullptr, this, nullptr);
        m_tokens = nullptr;
    }

    if (!tokens)
        return;

    m_tokens = tokens;
    forwardChanges(tokens, this);
}

qreal AppearanceSessionSizes::scale() const {
    return m_owner ? m_owner->scale() : 1;
}

int AppearanceSessionSizes::button() const {
    return m_tokens ? detail::scaledSize(m_tokens->button(), scale()) : 0;
}

// AppearanceSidebarSizes

AppearanceSidebarSizes::AppearanceSidebarSizes(AppearanceSizes* owner)
    : m_owner(owner) {}

void AppearanceSidebarSizes::bindTokens(const SidebarTokens* tokens) {
    if (m_tokens == tokens)
        return;

    if (m_tokens) {
        disconnect(m_tokens, nullptr, this, nullptr);
        m_tokens = nullptr;
    }

    if (!tokens)
        return;

    m_tokens = tokens;
    forwardChanges(tokens, this);
}

qreal AppearanceSidebarSizes::scale() const {
    return m_owner ? m_owner->scale() : 1;
}

int AppearanceSidebarSizes::width() const {
    return m_tokens ? detail::scaledSize(m_tokens->width(), scale()) : 0;
}

// AppearanceUtilitiesSizes

AppearanceUtilitiesSizes::AppearanceUtilitiesSizes(AppearanceSizes* owner)
    : m_owner(owner) {}

void AppearanceUtilitiesSizes::bindTokens(const UtilitiesTokens* tokens) {
    if (m_tokens == tokens)
        return;

    if (m_tokens) {
        disconnect(m_tokens, nullptr, this, nullptr);
        m_tokens = nullptr;
    }

    if (!tokens)
        return;

    m_tokens = tokens;
    forwardChanges(tokens, this);
}

qreal AppearanceUtilitiesSizes::scale() const {
    return m_owner ? m_owner->scale() : 1;
}

int AppearanceUtilitiesSizes::width() const {
    return m_tokens ? detail::scaledSize(m_tokens->width(), scale()) : 0;
}

int AppearanceUtilitiesSizes::toastWidth() const {
    return m_tokens ? detail::scaledSize(m_tokens->toastWidth(), scale()) : 0;
}

// AppearanceLockSizes

AppearanceLockSizes::AppearanceLockSizes(AppearanceSizes* owner)
    : m_owner(owner) {}

void AppearanceLockSizes::bindTokens(const LockTokens* tokens) {
    if (m_tokens == tokens)
        return;

    if (m_tokens) {
        disconnect(m_tokens, nullptr, this, nullptr);
        m_tokens = nullptr;
    }

    if (!tokens)
        return;

    m_tokens = tokens;
    forwardChanges(tokens, this);
}

qreal AppearanceLockSizes::scale() const {
    return m_owner ? m_owner->scale() : 1;
}

int AppearanceLockSizes::centerWidth() const {
    return m_tokens ? detail::scaledSize(m_tokens->centerWidth(), scale()) : 0;
}

int AppearanceLockSizes::showWeatherDetailsHeight() const {
    return m_tokens ? detail::scaledSize(m_tokens->showWeatherDetailsHeight(), scale()) : 0;
}

int AppearanceLockSizes::showForecastHeight() const {
    return m_tokens ? detail::scaledSize(m_tokens->showForecastHeight(), scale()) : 0;
}

int AppearanceLockSizes::forecastItemWidth() const {
    return m_tokens ? detail::scaledSize(m_tokens->forecastItemWidth(), scale()) : 0;
}

int AppearanceLockSizes::largeLogoWidth() const {
    return m_tokens ? detail::scaledSize(m_tokens->largeLogoWidth(), scale()) : 0;
}

int AppearanceLockSizes::largeFontWidth() const {
    return m_tokens ? detail::scaledSize(m_tokens->largeFontWidth(), scale()) : 0;
}

int AppearanceLockSizes::fetch4LinesHeight() const {
    return m_tokens ? detail::scaledSize(m_tokens->fetch4LinesHeight(), scale()) : 0;
}

int AppearanceLockSizes::fetch3LinesHeight() const {
    return m_tokens ? detail::scaledSize(m_tokens->fetch3LinesHeight(), scale()) : 0;
}

int AppearanceLockSizes::showColourBoxRowHeight() const {
    return m_tokens ? detail::scaledSize(m_tokens->showColourBoxRowHeight(), scale()) : 0;
}

qreal AppearanceLockSizes::heightMult() const {
    return m_tokens ? m_tokens->heightMult() : 0;
}

qreal AppearanceLockSizes::ratio() const {
    return m_tokens ? m_tokens->ratio() : 0;
}

// AppearanceWInfoSizes

AppearanceWInfoSizes::AppearanceWInfoSizes(AppearanceSizes* owner)
    : m_owner(owner) {}

void AppearanceWInfoSizes::bindTokens(const WInfoTokens* tokens) {
    if (m_tokens == tokens)
        return;

    if (m_tokens) {
        disconnect(m_tokens, nullptr, this, nullptr);
        m_tokens = nullptr;
    }

    if (!tokens)
        return;

    m_tokens = tokens;
    forwardChanges(tokens, this);
}

qreal AppearanceWInfoSizes::scale() const {
    return m_owner ? m_owner->scale() : 1;
}

qreal AppearanceWInfoSizes::heightMult() const {
    return m_tokens ? m_tokens->heightMult() : 0;
}

qreal AppearanceWInfoSizes::detailsWidth() const {
    return m_tokens ? m_tokens->detailsWidth() : 0;
}

// AppearanceNexusSizes

AppearanceNexusSizes::AppearanceNexusSizes(AppearanceSizes* owner)
    : m_owner(owner) {}

void AppearanceNexusSizes::bindTokens(const NexusTokens* tokens) {
    if (m_tokens == tokens)
        return;

    if (m_tokens) {
        disconnect(m_tokens, nullptr, this, nullptr);
        m_tokens = nullptr;
    }

    if (!tokens)
        return;

    m_tokens = tokens;
    forwardChanges(tokens, this);
}

qreal AppearanceNexusSizes::scale() const {
    return m_owner ? m_owner->scale() : 1;
}

int AppearanceNexusSizes::minWidth() const {
    return m_tokens ? detail::scaledSize(m_tokens->minWidth(), scale()) : 0;
}

int AppearanceNexusSizes::minHeight() const {
    return m_tokens ? detail::scaledSize(m_tokens->minHeight(), scale()) : 0;
}

int AppearanceNexusSizes::maxNavWidth() const {
    return m_tokens ? detail::scaledSize(m_tokens->maxNavWidth(), scale()) : 0;
}

int AppearanceNexusSizes::maxContentWidth() const {
    return m_tokens ? detail::scaledSize(m_tokens->maxContentWidth(), scale()) : 0;
}

int AppearanceNexusSizes::popupWidth() const {
    return m_tokens ? detail::scaledSize(m_tokens->popupWidth(), scale()) : 0;
}

int AppearanceNexusSizes::minPopupHeight() const {
    return m_tokens ? detail::scaledSize(m_tokens->minPopupHeight(), scale()) : 0;
}

int AppearanceNexusSizes::maxPopupHeight() const {
    return m_tokens ? detail::scaledSize(m_tokens->maxPopupHeight(), scale()) : 0;
}

int AppearanceNexusSizes::networkShowEthDetailWidth() const {
    return m_tokens ? detail::scaledSize(m_tokens->networkShowEthDetailWidth(), scale()) : 0;
}

int AppearanceNexusSizes::networkShowVpnDetailWidth() const {
    return m_tokens ? detail::scaledSize(m_tokens->networkShowVpnDetailWidth(), scale()) : 0;
}

int AppearanceNexusSizes::maxDialogWidth() const {
    return m_tokens ? detail::scaledSize(m_tokens->maxDialogWidth(), scale()) : 0;
}

int AppearanceNexusSizes::maxDialogHeight() const {
    return m_tokens ? detail::scaledSize(m_tokens->maxDialogHeight(), scale()) : 0;
}

int AppearanceNexusSizes::textFieldWidth() const {
    return m_tokens ? detail::scaledSize(m_tokens->textFieldWidth(), scale()) : 0;
}

int AppearanceNexusSizes::smallTextFieldWidth() const {
    return m_tokens ? detail::scaledSize(m_tokens->smallTextFieldWidth(), scale()) : 0;
}

qreal AppearanceNexusSizes::heightMult() const {
    return m_tokens ? m_tokens->heightMult() : 0;
}

qreal AppearanceNexusSizes::ratio() const {
    return m_tokens ? m_tokens->ratio() : 0;
}

// AppearanceSizes

AppearanceSizes::AppearanceSizes(AppearanceSizes*, QObject* parent, bool)
    : QObject(parent)
    , m_bar(new AppearanceBarSizes(this))
    , m_dashboard(new AppearanceDashboardSizes(this))
    , m_launcher(new AppearanceLauncherSizes(this))
    , m_notifs(new AppearanceNotifsSizes(this))
    , m_osd(new AppearanceOsdSizes(this))
    , m_session(new AppearanceSessionSizes(this))
    , m_sidebar(new AppearanceSidebarSizes(this))
    , m_utilities(new AppearanceUtilitiesSizes(this))
    , m_lock(new AppearanceLockSizes(this))
    , m_winfo(new AppearanceWInfoSizes(this))
    , m_nexus(new AppearanceNexusSizes(this))
{
    if (const auto* config = qobject_cast<const AppearanceConfig*>(parent)) {
        connect(config, &AppearanceConfig::scaleChanged, this, &AppearanceSizes::scaleChanged);
        connect(config, &AppearanceConfig::scaleChanged, m_bar, &AppearanceBarSizes::changed);
        connect(config, &AppearanceConfig::scaleChanged, m_dashboard, &AppearanceDashboardSizes::changed);
        connect(config, &AppearanceConfig::scaleChanged, m_launcher, &AppearanceLauncherSizes::changed);
        connect(config, &AppearanceConfig::scaleChanged, m_notifs, &AppearanceNotifsSizes::changed);
        connect(config, &AppearanceConfig::scaleChanged, m_osd, &AppearanceOsdSizes::changed);
        connect(config, &AppearanceConfig::scaleChanged, m_session, &AppearanceSessionSizes::changed);
        connect(config, &AppearanceConfig::scaleChanged, m_sidebar, &AppearanceSidebarSizes::changed);
        connect(config, &AppearanceConfig::scaleChanged, m_utilities, &AppearanceUtilitiesSizes::changed);
        connect(config, &AppearanceConfig::scaleChanged, m_lock, &AppearanceLockSizes::changed);
        connect(config, &AppearanceConfig::scaleChanged, m_winfo, &AppearanceWInfoSizes::changed);
        connect(config, &AppearanceConfig::scaleChanged, m_nexus, &AppearanceNexusSizes::changed);
    }
}

void AppearanceSizes::bindTokens(SizeTokens* tokens) {
    m_tokens = tokens;
    m_bar->bindTokens(tokens ? tokens->bar() : nullptr);
    m_dashboard->bindTokens(tokens ? tokens->dashboard() : nullptr);
    m_launcher->bindTokens(tokens ? tokens->launcher() : nullptr);
    m_notifs->bindTokens(tokens ? tokens->notifs() : nullptr);
    m_osd->bindTokens(tokens ? tokens->osd() : nullptr);
    m_session->bindTokens(tokens ? tokens->session() : nullptr);
    m_sidebar->bindTokens(tokens ? tokens->sidebar() : nullptr);
    m_utilities->bindTokens(tokens ? tokens->utilities() : nullptr);
    m_lock->bindTokens(tokens ? tokens->lock() : nullptr);
    m_winfo->bindTokens(tokens ? tokens->winfo() : nullptr);
    m_nexus->bindTokens(tokens ? tokens->nexus() : nullptr);
}

qreal AppearanceSizes::scale() const {
    const auto* config = qobject_cast<const AppearanceConfig*>(parent());
    if (!config)
        return 1;

    // Clamp defensively: a scale of 0 or a negative value would collapse the whole shell.
    return std::clamp<qreal>(config->scale(), 0.5, 1.5);
}

} // namespace caelestia::shell::config
