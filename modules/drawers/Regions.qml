pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.modules.bar as Bar

Region {
    id: root

    required property Bar.BarWrapper bar
    required property Panels panels
    required property var win

    Config.screen: win.screen.name

    readonly property bool islands: GlobalConfig.appearance.islands
    readonly property int islandGap: islands ? Math.max(0, GlobalConfig.appearance.islandGap) : 0
    readonly property real borderThickness: win.contentItem.Config.border.thickness
    readonly property real clampedThickness: win.contentItem.Config.border.clampedThickness

    readonly property real barLeftWidth: islands ? Config.border.minThickness : (Config.bar.position === "left" ? bar.clampedThickness : clampedThickness)
    readonly property real barRightWidth: islands ? Config.border.minThickness : (Config.bar.position === "right" ? bar.clampedThickness : clampedThickness)
    readonly property real barTopHeight: islands ? Config.border.minThickness : (Config.bar.position === "top" ? bar.clampedThickness : clampedThickness)
    readonly property real barBottomHeight: islands ? Config.border.minThickness : (Config.bar.position === "bottom" ? bar.clampedThickness : clampedThickness)

    x: barLeftWidth + win.dragMaskPadding
    y: barTopHeight + win.dragMaskPadding
    width: win.width - barLeftWidth - barRightWidth - win.dragMaskPadding * 2
    height: win.height - barTopHeight - barBottomHeight - win.dragMaskPadding * 2
    intersection: Intersection.Xor

    regions: [
        dashR,
        notchR,
        launcherR,
        dynLyricsR,
        sessionRegion,
        workspaceOverviewRegion,
        sidebarRegion,
        expandedChatRegion,
        osdRegion,
        notifsR,
        utilitiesR,
        popoutsR
    ].concat(root.win.barIslandMasks ?? [])

    readonly property Region dashR: R {
        panel: root.panels.dashboard
        y: 0
        height: panel.visible ? Math.max(0, panel.y + root.panels.topMargin + panel.height) : 0
    }

    readonly property Region notchR: R {
        panel: root.panels.notch
        y: root.islands ? (panel.y + root.panels.topMargin) : 0
        height: panel.visible ? (root.islands ? panel.height : (panel.height * (1 - root.panels.notch.offsetScale) + root.panels.topMargin)) : 0
    }

    readonly property Region launcherR: R {
        panel: root.panels.launcher
        y: root.win.height - height
        height: panel.visible ? (panel.height * (1 - root.panels.launcher.offsetScale) + root.panels.bottomMargin) : 0
    }

    // The dyn-lyrics pill rides on the dashboard's bottom edge (see Panels.qml),
    // so it needs its own input region or clicks fall through. Only claim input
    // while it is actually shown; collapsed it is a transparent pill.
    readonly property Region dynLyricsR: R {
        panel: root.panels.dynLyrics
        width: panel.shown ? panel.width : 0
        height: panel.shown ? panel.height : 0
    }

    readonly property Region sessionRegion: R {
        panel: root.panels.sessionWrapper
        x: root.Config.bar.position === "right" ? 0 : root.win.width - sessionRegion.width
        width: panel.visible ? (panel.width * (1 - root.panels.session.offsetScale) + Math.max(sidebarRegion.width, root.Config.bar.position === "right" ? root.panels.leftMargin : root.panels.rightMargin)) : 0
    }

    readonly property Region workspaceOverviewRegion: R {
        panel: root.panels.workspaceOverview
        x: root.Config.bar.position === "right" ? (root.win.width - width) : 0
        width: panel.visible ? (panel.width * (1 - root.panels.workspaceOverview.offsetScale) + (root.Config.bar.position === "right" ? root.panels.rightMargin : root.panels.leftMargin)) : 0
    }

    readonly property Region sidebarRegion: R {
        panel: root.panels.sidebar
        x: root.Config.bar.position === "right" ? 0 : root.win.width - sidebarRegion.width
        width: panel.visible ? (panel.width * (1 - root.panels.sidebar.offsetScale) + (root.Config.bar.position === "right" ? root.panels.leftMargin : root.panels.rightMargin)) : 0
    }

    // The expanded Horizon panel floats above the sidebar, so its box has to be
    // carved out of the click-through mask too. Without this the mask lets
    // clicks fall through to the desktop and the focus grab collapses the panel.
    readonly property Region expandedChatRegion: Region {
        x: root.panels.expandedChat.targetX + root.panels.leftMargin - 2
        y: root.panels.expandedChat.targetY + root.panels.topMargin - 2
        width: root.panels.expandedChat.surfaceActive ? root.panels.expandedChat.targetWidth + 4 : 0
        height: root.panels.expandedChat.surfaceActive ? root.panels.expandedChat.targetHeight + 4 : 0
        intersection: Intersection.Subtract
    }

    readonly property Region osdRegion: R {
        panel: root.panels.osdWrapper
        x: root.Config.bar.position === "right" ? 0 : root.win.width - osdRegion.width
        width: panel.visible ? (panel.width * (1 - root.panels.osd.offsetScale) + Math.max(sessionRegion.width, root.Config.bar.position === "right" ? root.panels.leftMargin : root.panels.rightMargin)) : 0
    }

    readonly property Region notifsR: R {
        panel: root.panels.notifications
        x: Config.bar.position === "right" ? 0 : (panel.x + root.panels.leftMargin)
        y: Config.bar.position === "bottom" ? (panel.y + root.panels.topMargin) : 0
        width: panel.visible ? (panel.width + (Config.bar.position === "right" ? root.panels.leftMargin : root.panels.rightMargin)) : 0
        height: panel.visible ? (Config.bar.position === "bottom" ? (root.win.height - y) : (panel.height + panel.y + root.panels.topMargin)) : 0
    }

    readonly property Region utilitiesR: R {
        panel: root.panels.utilities
        y: root.Config.bar.position === "bottom" ? 0 : root.win.height - height
        height: panel.visible ? (panel.height * (1 - root.panels.utilities.offsetScale) + (root.Config.bar.position === "bottom" ? root.panels.topMargin : root.panels.bottomMargin)) : 0
    }

    readonly property Region popoutsR: R {
        panel: root.panels.popoutsWrapper
        readonly property int gapBridge: (root.islands && panel.visible && !root.panels.popouts.isDetached) ? root.islandGap : 0
        x: panel.x + root.panels.leftMargin - (Config.bar.position === "left" ? gapBridge : 0)
        y: panel.y + root.panels.topMargin - (Config.bar.position === "top" ? gapBridge : 0)
        width: panel.visible ? (panel.width + ((Config.bar.position === "left" || Config.bar.position === "right") ? gapBridge : 0)) : 0
        height: panel.visible ? (panel.height + ((Config.bar.position === "top" || Config.bar.position === "bottom") ? gapBridge : 0)) : 0
    }

    component R: Region {
        // QtObject regions can never inherit a screen — set it explicitly to
        // avoid a warning per binding evaluation during fullscreen transitions
        Config.screen: win.screen.name

        required property Item panel

        x: panel.x + root.panels.leftMargin
        y: panel.y + root.panels.topMargin
        width: panel.visible ? panel.width : 0
        height: panel.visible ? panel.height : 0
        intersection: Intersection.Subtract
    }
}
