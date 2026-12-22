#include "scaledsizes.hpp"

#include <algorithm>
#include <cmath>

#include "tokens.hpp"

namespace caelestia::shell::config {

namespace {

int scaledInt(int raw, qreal s) {
    return raw > 0 ? std::max(1, static_cast<int>(std::lround(raw * s))) : 0;
}

qreal scaledReal(qreal raw, qreal s) {
    return raw * s;
}

template <typename Source, typename Target> void connectRawTokenSignals(Source* source, Target* target) {
    if (!source)
        return;

    const auto* meta = source->metaObject();
    const auto valuesChangedMethod =
        target->metaObject()->method(target->metaObject()->indexOfSignal("valuesChanged()"));

    for (int i = meta->propertyOffset(); i < meta->propertyCount(); ++i) {
        const auto prop = meta->property(i);
        if (prop.hasNotifySignal())
            QObject::connect(source, prop.notifySignal(), target, valuesChangedMethod);
    }
}

template <typename Source, typename Target> void rebindRawTokens(Source*& slot, Source* tokens, Target* target) {
    if (slot == tokens)
        return;
    if (slot)
        QObject::disconnect(slot, nullptr, target, nullptr);
    slot = tokens;
    connectRawTokenSignals(slot, target);
    emit target->valuesChanged();
}

} // namespace

// ScaledBarTokens

ScaledBarTokens::ScaledBarTokens(QObject* parent)
    : QObject(parent) {}

void ScaledBarTokens::bindTokens(BarTokens* tokens) {
    rebindRawTokens(m_tokens, tokens, this);
}

void ScaledBarTokens::setScale(qreal scale) {
    const qreal clamped = std::clamp(scale, 0.5, 2.0);
    if (qFuzzyCompare(m_scale, clamped))
        return;
    m_scale = clamped;
    emit valuesChanged();
}

int ScaledBarTokens::innerWidth() const {
    return m_tokens ? scaledInt(m_tokens->innerWidth(), m_scale) : 0;
}

int ScaledBarTokens::windowPreviewSize() const {
    return m_tokens ? scaledInt(m_tokens->windowPreviewSize(), m_scale) : 0;
}

int ScaledBarTokens::trayMenuWidth() const {
    return m_tokens ? scaledInt(m_tokens->trayMenuWidth(), m_scale) : 0;
}

int ScaledBarTokens::batteryWidth() const {
    return m_tokens ? scaledInt(m_tokens->batteryWidth(), m_scale) : 0;
}

int ScaledBarTokens::networkWidth() const {
    return m_tokens ? scaledInt(m_tokens->networkWidth(), m_scale) : 0;
}

int ScaledBarTokens::audioWidth() const {
    return m_tokens ? scaledInt(m_tokens->audioWidth(), m_scale) : 0;
}

int ScaledBarTokens::kbLayoutWidth() const {
    return m_tokens ? scaledInt(m_tokens->kbLayoutWidth(), m_scale) : 0;
}

// ScaledDashboardTokens

ScaledDashboardTokens::ScaledDashboardTokens(QObject* parent)
    : QObject(parent) {}

void ScaledDashboardTokens::bindTokens(DashboardTokens* tokens) {
    rebindRawTokens(m_tokens, tokens, this);
}

void ScaledDashboardTokens::setScale(qreal scale) {
    const qreal clamped = std::clamp(scale, 0.5, 2.0);
    if (qFuzzyCompare(m_scale, clamped))
        return;
    m_scale = clamped;
    emit valuesChanged();
}

int ScaledDashboardTokens::tabIndicatorHeight() const {
    return m_tokens ? scaledInt(m_tokens->tabIndicatorHeight(), m_scale) : 0;
}

int ScaledDashboardTokens::tabIndicatorSpacing() const {
    return m_tokens ? scaledInt(m_tokens->tabIndicatorSpacing(), m_scale) : 0;
}

int ScaledDashboardTokens::userWidth() const {
    return m_tokens ? scaledInt(m_tokens->userWidth(), m_scale) : 0;
}

int ScaledDashboardTokens::logoSize() const {
    return m_tokens ? scaledInt(m_tokens->logoSize(), m_scale) : 0;
}

int ScaledDashboardTokens::uptimeSize() const {
    return m_tokens ? scaledInt(m_tokens->uptimeSize(), m_scale) : 0;
}

int ScaledDashboardTokens::dateTimeWidth() const {
    return m_tokens ? scaledInt(m_tokens->dateTimeWidth(), m_scale) : 0;
}

int ScaledDashboardTokens::mediaWidth() const {
    return m_tokens ? scaledInt(m_tokens->mediaWidth(), m_scale) : 0;
}

int ScaledDashboardTokens::mediaProgressSweep() const {
    return m_tokens ? m_tokens->mediaProgressSweep() : 0;
}

int ScaledDashboardTokens::mediaProgressThickness() const {
    return m_tokens ? scaledInt(m_tokens->mediaProgressThickness(), m_scale) : 0;
}

int ScaledDashboardTokens::resourceProgressThickness() const {
    return m_tokens ? scaledInt(m_tokens->resourceProgressThickness(), m_scale) : 0;
}

int ScaledDashboardTokens::weatherWidth() const {
    return m_tokens ? scaledInt(m_tokens->weatherWidth(), m_scale) : 0;
}

int ScaledDashboardTokens::mediaCoverArtSize() const {
    return m_tokens ? scaledInt(m_tokens->mediaCoverArtSize(), m_scale) : 0;
}

int ScaledDashboardTokens::mediaTabWidth() const {
    return m_tokens ? scaledInt(m_tokens->mediaTabWidth(), m_scale) : 0;
}

int ScaledDashboardTokens::mediaTabHeight() const {
    return m_tokens ? scaledInt(m_tokens->mediaTabHeight(), m_scale) : 0;
}

int ScaledDashboardTokens::mediaSectionWidth() const {
    return m_tokens ? scaledInt(m_tokens->mediaSectionWidth(), m_scale) : 0;
}

int ScaledDashboardTokens::perfHeroCardWidth() const {
    return m_tokens ? scaledInt(m_tokens->perfHeroCardWidth(), m_scale) : 0;
}

int ScaledDashboardTokens::perfUsageShapeSize() const {
    return m_tokens ? scaledInt(m_tokens->perfUsageShapeSize(), m_scale) : 0;
}

int ScaledDashboardTokens::perfStorageTextWidth() const {
    return m_tokens ? scaledInt(m_tokens->perfStorageTextWidth(), m_scale) : 0;
}

int ScaledDashboardTokens::perfNetworkCardWidth() const {
    return m_tokens ? scaledInt(m_tokens->perfNetworkCardWidth(), m_scale) : 0;
}

int ScaledDashboardTokens::perfNetworkCardHeight() const {
    return m_tokens ? scaledInt(m_tokens->perfNetworkCardHeight(), m_scale) : 0;
}

int ScaledDashboardTokens::perfBattWidth() const {
    return m_tokens ? scaledInt(m_tokens->perfBattWidth(), m_scale) : 0;
}

int ScaledDashboardTokens::perfBattWidthSingle() const {
    return m_tokens ? scaledInt(m_tokens->perfBattWidthSingle(), m_scale) : 0;
}

int ScaledDashboardTokens::perfBattHeight() const {
    return m_tokens ? scaledInt(m_tokens->perfBattHeight(), m_scale) : 0;
}

int ScaledDashboardTokens::perfPlaceholderWidth() const {
    return m_tokens ? scaledInt(m_tokens->perfPlaceholderWidth(), m_scale) : 0;
}

// ScaledLauncherTokens

ScaledLauncherTokens::ScaledLauncherTokens(QObject* parent)
    : QObject(parent) {}

void ScaledLauncherTokens::bindTokens(LauncherTokens* tokens) {
    rebindRawTokens(m_tokens, tokens, this);
}

void ScaledLauncherTokens::setScale(qreal scale) {
    const qreal clamped = std::clamp(scale, 0.5, 2.0);
    if (qFuzzyCompare(m_scale, clamped))
        return;
    m_scale = clamped;
    emit valuesChanged();
}

int ScaledLauncherTokens::itemWidth() const {
    return m_tokens ? scaledInt(m_tokens->itemWidth(), m_scale) : 0;
}

int ScaledLauncherTokens::itemHeight() const {
    return m_tokens ? scaledInt(m_tokens->itemHeight(), m_scale) : 0;
}

int ScaledLauncherTokens::wallpaperWidth() const {
    return m_tokens ? scaledInt(m_tokens->wallpaperWidth(), m_scale) : 0;
}

int ScaledLauncherTokens::wallpaperHeight() const {
    return m_tokens ? scaledInt(m_tokens->wallpaperHeight(), m_scale) : 0;
}

int ScaledLauncherTokens::windowSwitcherWidth() const {
    return m_tokens ? scaledInt(m_tokens->windowSwitcherWidth(), m_scale) : 0;
}

int ScaledLauncherTokens::windowSwitcherHeight() const {
    return m_tokens ? scaledInt(m_tokens->windowSwitcherHeight(), m_scale) : 0;
}

// ScaledNotifsTokens

ScaledNotifsTokens::ScaledNotifsTokens(QObject* parent)
    : QObject(parent) {}

void ScaledNotifsTokens::bindTokens(NotifsTokens* tokens) {
    rebindRawTokens(m_tokens, tokens, this);
}

void ScaledNotifsTokens::setScale(qreal scale) {
    const qreal clamped = std::clamp(scale, 0.5, 2.0);
    if (qFuzzyCompare(m_scale, clamped))
        return;
    m_scale = clamped;
    emit valuesChanged();
}

int ScaledNotifsTokens::width() const {
    return m_tokens ? scaledInt(m_tokens->width(), m_scale) : 0;
}

int ScaledNotifsTokens::image() const {
    return m_tokens ? scaledInt(m_tokens->image(), m_scale) : 0;
}

int ScaledNotifsTokens::badge() const {
    return m_tokens ? scaledInt(m_tokens->badge(), m_scale) : 0;
}

// ScaledOsdTokens

ScaledOsdTokens::ScaledOsdTokens(QObject* parent)
    : QObject(parent) {}

void ScaledOsdTokens::bindTokens(OsdTokens* tokens) {
    rebindRawTokens(m_tokens, tokens, this);
}

void ScaledOsdTokens::setScale(qreal scale) {
    const qreal clamped = std::clamp(scale, 0.5, 2.0);
    if (qFuzzyCompare(m_scale, clamped))
        return;
    m_scale = clamped;
    emit valuesChanged();
}

int ScaledOsdTokens::sliderWidth() const {
    return m_tokens ? scaledInt(m_tokens->sliderWidth(), m_scale) : 0;
}

int ScaledOsdTokens::sliderHeight() const {
    return m_tokens ? scaledInt(m_tokens->sliderHeight(), m_scale) : 0;
}

// ScaledSessionTokens

ScaledSessionTokens::ScaledSessionTokens(QObject* parent)
    : QObject(parent) {}

void ScaledSessionTokens::bindTokens(SessionTokens* tokens) {
    rebindRawTokens(m_tokens, tokens, this);
}

void ScaledSessionTokens::setScale(qreal scale) {
    const qreal clamped = std::clamp(scale, 0.5, 2.0);
    if (qFuzzyCompare(m_scale, clamped))
        return;
    m_scale = clamped;
    emit valuesChanged();
}

int ScaledSessionTokens::button() const {
    return m_tokens ? scaledInt(m_tokens->button(), m_scale) : 0;
}

// ScaledSidebarTokens

ScaledSidebarTokens::ScaledSidebarTokens(QObject* parent)
    : QObject(parent) {}

void ScaledSidebarTokens::bindTokens(SidebarTokens* tokens) {
    rebindRawTokens(m_tokens, tokens, this);
}

void ScaledSidebarTokens::setScale(qreal scale) {
    const qreal clamped = std::clamp(scale, 0.5, 2.0);
    if (qFuzzyCompare(m_scale, clamped))
        return;
    m_scale = clamped;
    emit valuesChanged();
}

int ScaledSidebarTokens::width() const {
    return m_tokens ? scaledInt(m_tokens->width(), m_scale) : 0;
}

// ScaledUtilitiesTokens

ScaledUtilitiesTokens::ScaledUtilitiesTokens(QObject* parent)
    : QObject(parent) {}

void ScaledUtilitiesTokens::bindTokens(UtilitiesTokens* tokens) {
    rebindRawTokens(m_tokens, tokens, this);
}

void ScaledUtilitiesTokens::setScale(qreal scale) {
    const qreal clamped = std::clamp(scale, 0.5, 2.0);
    if (qFuzzyCompare(m_scale, clamped))
        return;
    m_scale = clamped;
    emit valuesChanged();
}

int ScaledUtilitiesTokens::width() const {
    return m_tokens ? scaledInt(m_tokens->width(), m_scale) : 0;
}

int ScaledUtilitiesTokens::toastWidth() const {
    return m_tokens ? scaledInt(m_tokens->toastWidth(), m_scale) : 0;
}

// ScaledLockTokens

ScaledLockTokens::ScaledLockTokens(QObject* parent)
    : QObject(parent) {}

void ScaledLockTokens::bindTokens(LockTokens* tokens) {
    rebindRawTokens(m_tokens, tokens, this);
}

void ScaledLockTokens::setScale(qreal scale) {
    const qreal clamped = std::clamp(scale, 0.5, 2.0);
    if (qFuzzyCompare(m_scale, clamped))
        return;
    m_scale = clamped;
    emit valuesChanged();
}

qreal ScaledLockTokens::heightMult() const {
    return m_tokens ? m_tokens->heightMult() : 0.0;
}

qreal ScaledLockTokens::ratio() const {
    return m_tokens ? m_tokens->ratio() : 0.0;
}

int ScaledLockTokens::centerWidth() const {
    return m_tokens ? scaledInt(m_tokens->centerWidth(), m_scale) : 0;
}

int ScaledLockTokens::showWeatherDetailsHeight() const {
    return m_tokens ? scaledInt(m_tokens->showWeatherDetailsHeight(), m_scale) : 0;
}

int ScaledLockTokens::showForecastHeight() const {
    return m_tokens ? scaledInt(m_tokens->showForecastHeight(), m_scale) : 0;
}

int ScaledLockTokens::forecastItemWidth() const {
    return m_tokens ? scaledInt(m_tokens->forecastItemWidth(), m_scale) : 0;
}

int ScaledLockTokens::largeLogoWidth() const {
    return m_tokens ? scaledInt(m_tokens->largeLogoWidth(), m_scale) : 0;
}

int ScaledLockTokens::largeFontWidth() const {
    return m_tokens ? scaledInt(m_tokens->largeFontWidth(), m_scale) : 0;
}

int ScaledLockTokens::fetch4LinesHeight() const {
    return m_tokens ? scaledInt(m_tokens->fetch4LinesHeight(), m_scale) : 0;
}

int ScaledLockTokens::fetch3LinesHeight() const {
    return m_tokens ? scaledInt(m_tokens->fetch3LinesHeight(), m_scale) : 0;
}

int ScaledLockTokens::showColourBoxRowHeight() const {
    return m_tokens ? scaledInt(m_tokens->showColourBoxRowHeight(), m_scale) : 0;
}

// ScaledWInfoTokens

ScaledWInfoTokens::ScaledWInfoTokens(QObject* parent)
    : QObject(parent) {}

void ScaledWInfoTokens::bindTokens(WInfoTokens* tokens) {
    rebindRawTokens(m_tokens, tokens, this);
}

void ScaledWInfoTokens::setScale(qreal scale) {
    const qreal clamped = std::clamp(scale, 0.5, 2.0);
    if (qFuzzyCompare(m_scale, clamped))
        return;
    m_scale = clamped;
    emit valuesChanged();
}

qreal ScaledWInfoTokens::heightMult() const {
    return m_tokens ? m_tokens->heightMult() : 0.0;
}

qreal ScaledWInfoTokens::detailsWidth() const {
    return m_tokens ? scaledReal(m_tokens->detailsWidth(), m_scale) : 0.0;
}

// ScaledNexusTokens

ScaledNexusTokens::ScaledNexusTokens(QObject* parent)
    : QObject(parent) {}

void ScaledNexusTokens::bindTokens(NexusTokens* tokens) {
    rebindRawTokens(m_tokens, tokens, this);
}

void ScaledNexusTokens::setScale(qreal scale) {
    const qreal clamped = std::clamp(scale, 0.5, 2.0);
    if (qFuzzyCompare(m_scale, clamped))
        return;
    m_scale = clamped;
    emit valuesChanged();
}

qreal ScaledNexusTokens::heightMult() const {
    return m_tokens ? m_tokens->heightMult() : 0.0;
}

qreal ScaledNexusTokens::ratio() const {
    return m_tokens ? m_tokens->ratio() : 0.0;
}

int ScaledNexusTokens::minWidth() const {
    return m_tokens ? scaledInt(m_tokens->minWidth(), m_scale) : 0;
}

int ScaledNexusTokens::minHeight() const {
    return m_tokens ? scaledInt(m_tokens->minHeight(), m_scale) : 0;
}

int ScaledNexusTokens::maxNavWidth() const {
    return m_tokens ? scaledInt(m_tokens->maxNavWidth(), m_scale) : 0;
}

int ScaledNexusTokens::maxContentWidth() const {
    return m_tokens ? scaledInt(m_tokens->maxContentWidth(), m_scale) : 0;
}

int ScaledNexusTokens::popupWidth() const {
    return m_tokens ? scaledInt(m_tokens->popupWidth(), m_scale) : 0;
}

int ScaledNexusTokens::minPopupHeight() const {
    return m_tokens ? scaledInt(m_tokens->minPopupHeight(), m_scale) : 0;
}

int ScaledNexusTokens::maxPopupHeight() const {
    return m_tokens ? scaledInt(m_tokens->maxPopupHeight(), m_scale) : 0;
}

int ScaledNexusTokens::networkShowEthDetailWidth() const {
    return m_tokens ? scaledInt(m_tokens->networkShowEthDetailWidth(), m_scale) : 0;
}

int ScaledNexusTokens::networkShowVpnDetailWidth() const {
    return m_tokens ? scaledInt(m_tokens->networkShowVpnDetailWidth(), m_scale) : 0;
}

int ScaledNexusTokens::maxDialogWidth() const {
    return m_tokens ? scaledInt(m_tokens->maxDialogWidth(), m_scale) : 0;
}

int ScaledNexusTokens::maxDialogHeight() const {
    return m_tokens ? scaledInt(m_tokens->maxDialogHeight(), m_scale) : 0;
}

int ScaledNexusTokens::textFieldWidth() const {
    return m_tokens ? scaledInt(m_tokens->textFieldWidth(), m_scale) : 0;
}

int ScaledNexusTokens::smallTextFieldWidth() const {
    return m_tokens ? scaledInt(m_tokens->smallTextFieldWidth(), m_scale) : 0;
}

// ScaledFileDialogTokens

ScaledFileDialogTokens::ScaledFileDialogTokens(QObject* parent)
    : QObject(parent) {}

void ScaledFileDialogTokens::bindTokens(FileDialogTokens* tokens) {
    rebindRawTokens(m_tokens, tokens, this);
}

void ScaledFileDialogTokens::setScale(qreal scale) {
    const qreal clamped = std::clamp(scale, 0.5, 2.0);
    if (qFuzzyCompare(m_scale, clamped))
        return;
    m_scale = clamped;
    emit valuesChanged();
}

int ScaledFileDialogTokens::initialWidth() const {
    return m_tokens ? scaledInt(m_tokens->initialWidth(), m_scale) : 0;
}

int ScaledFileDialogTokens::initialHeight() const {
    return m_tokens ? scaledInt(m_tokens->initialHeight(), m_scale) : 0;
}

int ScaledFileDialogTokens::minWidth() const {
    return m_tokens ? scaledInt(m_tokens->minWidth(), m_scale) : 0;
}

int ScaledFileDialogTokens::minHeight() const {
    return m_tokens ? scaledInt(m_tokens->minHeight(), m_scale) : 0;
}

int ScaledFileDialogTokens::minSearchWidth() const {
    return m_tokens ? scaledInt(m_tokens->minSearchWidth(), m_scale) : 0;
}

int ScaledFileDialogTokens::itemWidth() const {
    return m_tokens ? scaledInt(m_tokens->itemWidth(), m_scale) : 0;
}

int ScaledFileDialogTokens::sidebarWidth() const {
    return m_tokens ? scaledInt(m_tokens->sidebarWidth(), m_scale) : 0;
}

// ScaledSizeTokens

ScaledSizeTokens::ScaledSizeTokens(QObject* parent)
    : QObject(parent)
    , m_bar(new ScaledBarTokens(this))
    , m_dashboard(new ScaledDashboardTokens(this))
    , m_launcher(new ScaledLauncherTokens(this))
    , m_notifs(new ScaledNotifsTokens(this))
    , m_osd(new ScaledOsdTokens(this))
    , m_session(new ScaledSessionTokens(this))
    , m_sidebar(new ScaledSidebarTokens(this))
    , m_utilities(new ScaledUtilitiesTokens(this))
    , m_lock(new ScaledLockTokens(this))
    , m_winfo(new ScaledWInfoTokens(this))
    , m_nexus(new ScaledNexusTokens(this))
    , m_fileDialog(new ScaledFileDialogTokens(this)) {}

void ScaledSizeTokens::bindTokens(SizeTokens* tokens) {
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
    m_fileDialog->bindTokens(tokens ? tokens->fileDialog() : nullptr);
}

void ScaledSizeTokens::setScale(qreal scale) {
    const qreal clamped = std::clamp(scale, 0.5, 2.0);
    m_bar->setScale(clamped);
    m_dashboard->setScale(clamped);
    m_launcher->setScale(clamped);
    m_notifs->setScale(clamped);
    m_osd->setScale(clamped);
    m_session->setScale(clamped);
    m_sidebar->setScale(clamped);
    m_utilities->setScale(clamped);
    m_lock->setScale(clamped);
    m_winfo->setScale(clamped);
    m_nexus->setScale(clamped);
    m_fileDialog->setScale(clamped);
}

ScaledBarTokens* ScaledSizeTokens::bar() const {
    return m_bar;
}

ScaledDashboardTokens* ScaledSizeTokens::dashboard() const {
    return m_dashboard;
}

ScaledLauncherTokens* ScaledSizeTokens::launcher() const {
    return m_launcher;
}

ScaledNotifsTokens* ScaledSizeTokens::notifs() const {
    return m_notifs;
}

ScaledOsdTokens* ScaledSizeTokens::osd() const {
    return m_osd;
}

ScaledSessionTokens* ScaledSizeTokens::session() const {
    return m_session;
}

ScaledSidebarTokens* ScaledSizeTokens::sidebar() const {
    return m_sidebar;
}

ScaledUtilitiesTokens* ScaledSizeTokens::utilities() const {
    return m_utilities;
}

ScaledLockTokens* ScaledSizeTokens::lock() const {
    return m_lock;
}

ScaledWInfoTokens* ScaledSizeTokens::winfo() const {
    return m_winfo;
}

ScaledNexusTokens* ScaledSizeTokens::nexus() const {
    return m_nexus;
}

ScaledFileDialogTokens* ScaledSizeTokens::fileDialog() const {
    return m_fileDialog;
}

} // namespace caelestia::shell::config
