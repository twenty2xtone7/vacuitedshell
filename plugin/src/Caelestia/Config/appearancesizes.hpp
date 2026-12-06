#pragma once

#include <qobject.h>
#include <qqmlintegration.h>
#include <algorithm>
#include <cmath>

#include "tokens.hpp"

namespace caelestia::shell::config {

class AppearanceSizes;

namespace detail {

// Scales a size token for the shell-wide UI scale, keeping non-zero values at least 1px so
// nothing collapses to an invisible line when the scale is small.
inline int scaledSize(int value, qreal scale) {
    if (value <= 0)
        return value;
    return std::max(1, static_cast<int>(std::lround(static_cast<qreal>(value) * scale)));
}

} // namespace detail

// Scale-aware view of BarTokens.
class AppearanceBarSizes : public QObject {
    Q_OBJECT
    QML_ANONYMOUS

    Q_PROPERTY(int innerWidth READ innerWidth NOTIFY changed)
    Q_PROPERTY(int windowPreviewSize READ windowPreviewSize NOTIFY changed)
    Q_PROPERTY(int trayMenuWidth READ trayMenuWidth NOTIFY changed)
    Q_PROPERTY(int batteryWidth READ batteryWidth NOTIFY changed)
    Q_PROPERTY(int networkWidth READ networkWidth NOTIFY changed)
    Q_PROPERTY(int audioWidth READ audioWidth NOTIFY changed)
    Q_PROPERTY(int kbLayoutWidth READ kbLayoutWidth NOTIFY changed)

public:
    explicit AppearanceBarSizes(AppearanceSizes* owner);

    void bindTokens(const BarTokens* tokens);

    [[nodiscard]] int innerWidth() const;
    [[nodiscard]] int windowPreviewSize() const;
    [[nodiscard]] int trayMenuWidth() const;
    [[nodiscard]] int batteryWidth() const;
    [[nodiscard]] int networkWidth() const;
    [[nodiscard]] int audioWidth() const;
    [[nodiscard]] int kbLayoutWidth() const;

signals:
    void changed();

private:
    [[nodiscard]] qreal scale() const;

    const BarTokens* m_tokens = nullptr;
    AppearanceSizes* m_owner = nullptr;
};

// Scale-aware view of DashboardTokens.
class AppearanceDashboardSizes : public QObject {
    Q_OBJECT
    QML_ANONYMOUS

    Q_PROPERTY(int tabIndicatorHeight READ tabIndicatorHeight NOTIFY changed)
    Q_PROPERTY(int tabIndicatorSpacing READ tabIndicatorSpacing NOTIFY changed)
    Q_PROPERTY(int userWidth READ userWidth NOTIFY changed)
    Q_PROPERTY(int logoSize READ logoSize NOTIFY changed)
    Q_PROPERTY(int uptimeSize READ uptimeSize NOTIFY changed)
    Q_PROPERTY(int dateTimeWidth READ dateTimeWidth NOTIFY changed)
    Q_PROPERTY(int mediaWidth READ mediaWidth NOTIFY changed)
    Q_PROPERTY(int mediaProgressSweep READ mediaProgressSweep NOTIFY changed)
    Q_PROPERTY(int mediaProgressThickness READ mediaProgressThickness NOTIFY changed)
    Q_PROPERTY(int resourceProgressThickness READ resourceProgressThickness NOTIFY changed)
    Q_PROPERTY(int weatherWidth READ weatherWidth NOTIFY changed)
    Q_PROPERTY(int mediaCoverArtSize READ mediaCoverArtSize NOTIFY changed)
    Q_PROPERTY(int mediaTabWidth READ mediaTabWidth NOTIFY changed)
    Q_PROPERTY(int mediaTabHeight READ mediaTabHeight NOTIFY changed)
    Q_PROPERTY(int mediaSectionWidth READ mediaSectionWidth NOTIFY changed)
    Q_PROPERTY(int perfHeroCardWidth READ perfHeroCardWidth NOTIFY changed)
    Q_PROPERTY(int perfUsageShapeSize READ perfUsageShapeSize NOTIFY changed)
    Q_PROPERTY(int perfStorageTextWidth READ perfStorageTextWidth NOTIFY changed)
    Q_PROPERTY(int perfNetworkCardWidth READ perfNetworkCardWidth NOTIFY changed)
    Q_PROPERTY(int perfNetworkCardHeight READ perfNetworkCardHeight NOTIFY changed)
    Q_PROPERTY(int perfBattWidth READ perfBattWidth NOTIFY changed)
    Q_PROPERTY(int perfBattWidthSingle READ perfBattWidthSingle NOTIFY changed)
    Q_PROPERTY(int perfBattHeight READ perfBattHeight NOTIFY changed)
    Q_PROPERTY(int perfPlaceholderWidth READ perfPlaceholderWidth NOTIFY changed)

public:
    explicit AppearanceDashboardSizes(AppearanceSizes* owner);

    void bindTokens(const DashboardTokens* tokens);

    [[nodiscard]] int tabIndicatorHeight() const;
    [[nodiscard]] int tabIndicatorSpacing() const;
    [[nodiscard]] int userWidth() const;
    [[nodiscard]] int logoSize() const;
    [[nodiscard]] int uptimeSize() const;
    [[nodiscard]] int dateTimeWidth() const;
    [[nodiscard]] int mediaWidth() const;
    [[nodiscard]] int mediaProgressSweep() const;
    [[nodiscard]] int mediaProgressThickness() const;
    [[nodiscard]] int resourceProgressThickness() const;
    [[nodiscard]] int weatherWidth() const;
    [[nodiscard]] int mediaCoverArtSize() const;
    [[nodiscard]] int mediaTabWidth() const;
    [[nodiscard]] int mediaTabHeight() const;
    [[nodiscard]] int mediaSectionWidth() const;
    [[nodiscard]] int perfHeroCardWidth() const;
    [[nodiscard]] int perfUsageShapeSize() const;
    [[nodiscard]] int perfStorageTextWidth() const;
    [[nodiscard]] int perfNetworkCardWidth() const;
    [[nodiscard]] int perfNetworkCardHeight() const;
    [[nodiscard]] int perfBattWidth() const;
    [[nodiscard]] int perfBattWidthSingle() const;
    [[nodiscard]] int perfBattHeight() const;
    [[nodiscard]] int perfPlaceholderWidth() const;

signals:
    void changed();

private:
    [[nodiscard]] qreal scale() const;

    const DashboardTokens* m_tokens = nullptr;
    AppearanceSizes* m_owner = nullptr;
};

// Scale-aware view of LauncherTokens.
class AppearanceLauncherSizes : public QObject {
    Q_OBJECT
    QML_ANONYMOUS

    Q_PROPERTY(int itemWidth READ itemWidth NOTIFY changed)
    Q_PROPERTY(int itemHeight READ itemHeight NOTIFY changed)
    Q_PROPERTY(int wallpaperWidth READ wallpaperWidth NOTIFY changed)
    Q_PROPERTY(int wallpaperHeight READ wallpaperHeight NOTIFY changed)
    Q_PROPERTY(int windowSwitcherWidth READ windowSwitcherWidth NOTIFY changed)
    Q_PROPERTY(int windowSwitcherHeight READ windowSwitcherHeight NOTIFY changed)

public:
    explicit AppearanceLauncherSizes(AppearanceSizes* owner);

    void bindTokens(const LauncherTokens* tokens);

    [[nodiscard]] int itemWidth() const;
    [[nodiscard]] int itemHeight() const;
    [[nodiscard]] int wallpaperWidth() const;
    [[nodiscard]] int wallpaperHeight() const;
    [[nodiscard]] int windowSwitcherWidth() const;
    [[nodiscard]] int windowSwitcherHeight() const;

signals:
    void changed();

private:
    [[nodiscard]] qreal scale() const;

    const LauncherTokens* m_tokens = nullptr;
    AppearanceSizes* m_owner = nullptr;
};

// Scale-aware view of NotifsTokens.
class AppearanceNotifsSizes : public QObject {
    Q_OBJECT
    QML_ANONYMOUS

    Q_PROPERTY(int width READ width NOTIFY changed)
    Q_PROPERTY(int image READ image NOTIFY changed)
    Q_PROPERTY(int badge READ badge NOTIFY changed)

public:
    explicit AppearanceNotifsSizes(AppearanceSizes* owner);

    void bindTokens(const NotifsTokens* tokens);

    [[nodiscard]] int width() const;
    [[nodiscard]] int image() const;
    [[nodiscard]] int badge() const;

signals:
    void changed();

private:
    [[nodiscard]] qreal scale() const;

    const NotifsTokens* m_tokens = nullptr;
    AppearanceSizes* m_owner = nullptr;
};

// Scale-aware view of OsdTokens.
class AppearanceOsdSizes : public QObject {
    Q_OBJECT
    QML_ANONYMOUS

    Q_PROPERTY(int sliderWidth READ sliderWidth NOTIFY changed)
    Q_PROPERTY(int sliderHeight READ sliderHeight NOTIFY changed)

public:
    explicit AppearanceOsdSizes(AppearanceSizes* owner);

    void bindTokens(const OsdTokens* tokens);

    [[nodiscard]] int sliderWidth() const;
    [[nodiscard]] int sliderHeight() const;

signals:
    void changed();

private:
    [[nodiscard]] qreal scale() const;

    const OsdTokens* m_tokens = nullptr;
    AppearanceSizes* m_owner = nullptr;
};

// Scale-aware view of SessionTokens.
class AppearanceSessionSizes : public QObject {
    Q_OBJECT
    QML_ANONYMOUS

    Q_PROPERTY(int button READ button NOTIFY changed)

public:
    explicit AppearanceSessionSizes(AppearanceSizes* owner);

    void bindTokens(const SessionTokens* tokens);

    [[nodiscard]] int button() const;

signals:
    void changed();

private:
    [[nodiscard]] qreal scale() const;

    const SessionTokens* m_tokens = nullptr;
    AppearanceSizes* m_owner = nullptr;
};

// Scale-aware view of SidebarTokens.
class AppearanceSidebarSizes : public QObject {
    Q_OBJECT
    QML_ANONYMOUS

    Q_PROPERTY(int width READ width NOTIFY changed)

public:
    explicit AppearanceSidebarSizes(AppearanceSizes* owner);

    void bindTokens(const SidebarTokens* tokens);

    [[nodiscard]] int width() const;

signals:
    void changed();

private:
    [[nodiscard]] qreal scale() const;

    const SidebarTokens* m_tokens = nullptr;
    AppearanceSizes* m_owner = nullptr;
};

// Scale-aware view of UtilitiesTokens.
class AppearanceUtilitiesSizes : public QObject {
    Q_OBJECT
    QML_ANONYMOUS

    Q_PROPERTY(int width READ width NOTIFY changed)
    Q_PROPERTY(int toastWidth READ toastWidth NOTIFY changed)

public:
    explicit AppearanceUtilitiesSizes(AppearanceSizes* owner);

    void bindTokens(const UtilitiesTokens* tokens);

    [[nodiscard]] int width() const;
    [[nodiscard]] int toastWidth() const;

signals:
    void changed();

private:
    [[nodiscard]] qreal scale() const;

    const UtilitiesTokens* m_tokens = nullptr;
    AppearanceSizes* m_owner = nullptr;
};

// Scale-aware view of LockTokens.
class AppearanceLockSizes : public QObject {
    Q_OBJECT
    QML_ANONYMOUS

    Q_PROPERTY(int centerWidth READ centerWidth NOTIFY changed)
    Q_PROPERTY(int showWeatherDetailsHeight READ showWeatherDetailsHeight NOTIFY changed)
    Q_PROPERTY(int showForecastHeight READ showForecastHeight NOTIFY changed)
    Q_PROPERTY(int forecastItemWidth READ forecastItemWidth NOTIFY changed)
    Q_PROPERTY(int largeLogoWidth READ largeLogoWidth NOTIFY changed)
    Q_PROPERTY(int largeFontWidth READ largeFontWidth NOTIFY changed)
    Q_PROPERTY(int fetch4LinesHeight READ fetch4LinesHeight NOTIFY changed)
    Q_PROPERTY(int fetch3LinesHeight READ fetch3LinesHeight NOTIFY changed)
    Q_PROPERTY(int showColourBoxRowHeight READ showColourBoxRowHeight NOTIFY changed)
    Q_PROPERTY(qreal heightMult READ heightMult NOTIFY changed)
    Q_PROPERTY(qreal ratio READ ratio NOTIFY changed)

public:
    explicit AppearanceLockSizes(AppearanceSizes* owner);

    void bindTokens(const LockTokens* tokens);

    [[nodiscard]] int centerWidth() const;
    [[nodiscard]] int showWeatherDetailsHeight() const;
    [[nodiscard]] int showForecastHeight() const;
    [[nodiscard]] int forecastItemWidth() const;
    [[nodiscard]] int largeLogoWidth() const;
    [[nodiscard]] int largeFontWidth() const;
    [[nodiscard]] int fetch4LinesHeight() const;
    [[nodiscard]] int fetch3LinesHeight() const;
    [[nodiscard]] int showColourBoxRowHeight() const;
    [[nodiscard]] qreal heightMult() const;
    [[nodiscard]] qreal ratio() const;

signals:
    void changed();

private:
    [[nodiscard]] qreal scale() const;

    const LockTokens* m_tokens = nullptr;
    AppearanceSizes* m_owner = nullptr;
};

// Scale-aware view of WInfoTokens.
class AppearanceWInfoSizes : public QObject {
    Q_OBJECT
    QML_ANONYMOUS

    Q_PROPERTY(qreal heightMult READ heightMult NOTIFY changed)
    Q_PROPERTY(qreal detailsWidth READ detailsWidth NOTIFY changed)

public:
    explicit AppearanceWInfoSizes(AppearanceSizes* owner);

    void bindTokens(const WInfoTokens* tokens);

    [[nodiscard]] qreal heightMult() const;
    [[nodiscard]] qreal detailsWidth() const;

signals:
    void changed();

private:
    [[nodiscard]] qreal scale() const;

    const WInfoTokens* m_tokens = nullptr;
    AppearanceSizes* m_owner = nullptr;
};

// Scale-aware view of NexusTokens.
class AppearanceNexusSizes : public QObject {
    Q_OBJECT
    QML_ANONYMOUS

    Q_PROPERTY(int minWidth READ minWidth NOTIFY changed)
    Q_PROPERTY(int minHeight READ minHeight NOTIFY changed)
    Q_PROPERTY(int maxNavWidth READ maxNavWidth NOTIFY changed)
    Q_PROPERTY(int maxContentWidth READ maxContentWidth NOTIFY changed)
    Q_PROPERTY(int popupWidth READ popupWidth NOTIFY changed)
    Q_PROPERTY(int minPopupHeight READ minPopupHeight NOTIFY changed)
    Q_PROPERTY(int maxPopupHeight READ maxPopupHeight NOTIFY changed)
    Q_PROPERTY(int networkShowEthDetailWidth READ networkShowEthDetailWidth NOTIFY changed)
    Q_PROPERTY(int networkShowVpnDetailWidth READ networkShowVpnDetailWidth NOTIFY changed)
    Q_PROPERTY(int maxDialogWidth READ maxDialogWidth NOTIFY changed)
    Q_PROPERTY(int maxDialogHeight READ maxDialogHeight NOTIFY changed)
    Q_PROPERTY(int textFieldWidth READ textFieldWidth NOTIFY changed)
    Q_PROPERTY(int smallTextFieldWidth READ smallTextFieldWidth NOTIFY changed)
    Q_PROPERTY(qreal heightMult READ heightMult NOTIFY changed)
    Q_PROPERTY(qreal ratio READ ratio NOTIFY changed)

public:
    explicit AppearanceNexusSizes(AppearanceSizes* owner);

    void bindTokens(const NexusTokens* tokens);

    [[nodiscard]] int minWidth() const;
    [[nodiscard]] int minHeight() const;
    [[nodiscard]] int maxNavWidth() const;
    [[nodiscard]] int maxContentWidth() const;
    [[nodiscard]] int popupWidth() const;
    [[nodiscard]] int minPopupHeight() const;
    [[nodiscard]] int maxPopupHeight() const;
    [[nodiscard]] int networkShowEthDetailWidth() const;
    [[nodiscard]] int networkShowVpnDetailWidth() const;
    [[nodiscard]] int maxDialogWidth() const;
    [[nodiscard]] int maxDialogHeight() const;
    [[nodiscard]] int textFieldWidth() const;
    [[nodiscard]] int smallTextFieldWidth() const;
    [[nodiscard]] qreal heightMult() const;
    [[nodiscard]] qreal ratio() const;

signals:
    void changed();

private:
    [[nodiscard]] qreal scale() const;

    const NexusTokens* m_tokens = nullptr;
    AppearanceSizes* m_owner = nullptr;
};

// Per-monitor, scale-aware view of every size token. Mirrors SizeTokens so existing
// `Tokens.sizes.<group>.<name>` bindings keep working while honouring `appearance.scale`.
class AppearanceSizes : public QObject {
    Q_OBJECT
    QML_ANONYMOUS

    Q_PROPERTY(qreal scale READ scale NOTIFY scaleChanged)
    Q_PROPERTY(caelestia::shell::config::AppearanceBarSizes* bar READ bar CONSTANT)
    Q_PROPERTY(caelestia::shell::config::AppearanceDashboardSizes* dashboard READ dashboard CONSTANT)
    Q_PROPERTY(caelestia::shell::config::AppearanceLauncherSizes* launcher READ launcher CONSTANT)
    Q_PROPERTY(caelestia::shell::config::AppearanceNotifsSizes* notifs READ notifs CONSTANT)
    Q_PROPERTY(caelestia::shell::config::AppearanceOsdSizes* osd READ osd CONSTANT)
    Q_PROPERTY(caelestia::shell::config::AppearanceSessionSizes* session READ session CONSTANT)
    Q_PROPERTY(caelestia::shell::config::AppearanceSidebarSizes* sidebar READ sidebar CONSTANT)
    Q_PROPERTY(caelestia::shell::config::AppearanceUtilitiesSizes* utilities READ utilities CONSTANT)
    Q_PROPERTY(caelestia::shell::config::AppearanceLockSizes* lock READ lock CONSTANT)
    Q_PROPERTY(caelestia::shell::config::AppearanceWInfoSizes* winfo READ winfo CONSTANT)
    Q_PROPERTY(caelestia::shell::config::AppearanceNexusSizes* nexus READ nexus CONSTANT)

public:
    // Mirrors the settings node constructor so it can be declared with CONFIG_SUBOBJECT. It is a
    // computed view, never loaded from or saved to a config file, so the fallback/globalOnly
    // arguments are unused.
    explicit AppearanceSizes(AppearanceSizes*, QObject* parent = nullptr, bool = false);

    // Rebind when the owning config layer starts pointing at a different token root, so per-monitor
    // shell-tokens.json overrides survive.
    void bindTokens(SizeTokens* tokens);

    [[nodiscard]] qreal scale() const;
    [[nodiscard]] AppearanceBarSizes* bar() const { return m_bar; }
    [[nodiscard]] AppearanceDashboardSizes* dashboard() const { return m_dashboard; }
    [[nodiscard]] AppearanceLauncherSizes* launcher() const { return m_launcher; }
    [[nodiscard]] AppearanceNotifsSizes* notifs() const { return m_notifs; }
    [[nodiscard]] AppearanceOsdSizes* osd() const { return m_osd; }
    [[nodiscard]] AppearanceSessionSizes* session() const { return m_session; }
    [[nodiscard]] AppearanceSidebarSizes* sidebar() const { return m_sidebar; }
    [[nodiscard]] AppearanceUtilitiesSizes* utilities() const { return m_utilities; }
    [[nodiscard]] AppearanceLockSizes* lock() const { return m_lock; }
    [[nodiscard]] AppearanceWInfoSizes* winfo() const { return m_winfo; }
    [[nodiscard]] AppearanceNexusSizes* nexus() const { return m_nexus; }

signals:
    void scaleChanged();

private:
    SizeTokens* m_tokens = nullptr;
    AppearanceBarSizes* const m_bar;
    AppearanceDashboardSizes* const m_dashboard;
    AppearanceLauncherSizes* const m_launcher;
    AppearanceNotifsSizes* const m_notifs;
    AppearanceOsdSizes* const m_osd;
    AppearanceSessionSizes* const m_session;
    AppearanceSidebarSizes* const m_sidebar;
    AppearanceUtilitiesSizes* const m_utilities;
    AppearanceLockSizes* const m_lock;
    AppearanceWInfoSizes* const m_winfo;
    AppearanceNexusSizes* const m_nexus;
};

} // namespace caelestia::shell::config
