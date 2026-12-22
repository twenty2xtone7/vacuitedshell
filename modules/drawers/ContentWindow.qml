pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Caelestia.Config
import Caelestia.Blobs
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.components.containers
import qs.components.effects
import qs.services
import qs.modules.bar
import qs.daemons

StyledWindow {
    id: root

    Config.screen: screen.name

    readonly property alias bar: bar
    readonly property alias interactionWrapper: interactions
    readonly property alias panelBlobs: layoutContainer

    readonly property ScreenState screenState: ShellState.forScreen(screen)
    readonly property bool usePowerHub: contentItem.Config.session.powerHub === true
    property real sessionReveal: 0
    readonly property bool effectiveTransparency: Tokens.transparency.enabled && !(GameMode.enabled && GlobalConfig.utilities.gameMode.disableShellTransparency)
    readonly property bool sessionTranslucent: usePowerHub && ((contentItem.Config.session.powerHubBlur !== false && !GameMode.enabled && !GlobalConfig.appearance.pitchBlack) || effectiveTransparency)

    readonly property HyprlandMonitor monitor: Hypr.monitorFor(screen)
    readonly property HyprlandWorkspace specialWs: Hypr.specialWorkspaceFor(monitor)
    readonly property bool hasFullscreenOnNormalWs: Hypr.hasFullscreenWindowOnWs(monitor?.activeWorkspace)
    readonly property bool hasFullscreen: Hypr.hasFullscreenWindow(monitor)

    property real fsTransitionProg: hasFullscreen ? 1 : 0
    readonly property real sdfBorderOffset: 2 * fsTransitionProg // SDFs joins are not exact, so offset by 2px to ensure nothing shows
    readonly property real borderThickness: contentItem.Config.border.thickness * (1 - fsTransitionProg)
    readonly property real roundingScale: (GameMode.enabled && GlobalConfig.utilities.gameMode.disableHyprlandGaps && (GlobalConfig.utilities.gameMode.options?.["decoration:rounding"] ?? 0) === 0 ? 0 : 1) * (1 - fsTransitionProg)
    readonly property real shadowOpacity: 0.7 * (1 - fsTransitionProg)
    readonly property bool shadowEnabled: GlobalConfig.appearance.shadow !== false && !(GameMode.enabled && GlobalConfig.utilities.gameMode.disableHyprlandShadows)
    readonly property real borderLayoutThickness: hasFullscreen ? 0 : contentItem.Config.border.thickness
    readonly property bool panelsAboveToplevels: !hasFullscreen || WlrLayershell.layer === WlrLayer.Overlay
    readonly property real islandPillRadius: Math.min(layoutContainer.Tokens.rounding.extraLarge, Math.round(bar.contentWidth / 2))
    readonly property bool notchInlineInTopBar: fitsInTopBarCenter(panels.notch.implicitWidth)
    readonly property bool dashboardInlineInTopBar: fitsInTopBarCenter(panels.dashboard.implicitWidth)
    property list<Region> barIslandMasks: []

    property color surfaceColour: Colours.tPalette.surface

    function fitsInTopBarCenter(itemWidth: real): bool {
        if (!GlobalConfig.appearance.islands || Config.bar.position !== "top" || GlobalConfig.appearance.islandMode === "unified" || !bar.visible)
            return false;
        const barContent = bar.barContent;
        if (!barContent)
            return false;
        if ((barContent.centerSection?.width ?? 0) > 0)
            return false;
        const gap = Math.max(0, GlobalConfig.appearance.islandGap);
        const capPad = GlobalConfig.appearance.islandMode === "widgets" ? bar.islandPad : (barContent.sectionCapPad ?? Math.max(bar.islandPad, layoutContainer.Tokens.padding.small));
        const startSec = barContent.startSection ?? null;
        const endSec = barContent.endSection ?? null;
        const leftOccupiedRight = (startSec && startSec.width > 0) ? (bar.x + bar.contentX + startSec.x + startSec.width + capPad) : gap;
        const rightOccupiedLeft = (endSec && endSec.width > 0) ? (bar.x + bar.contentX + endSec.x - capPad) : (root.width - gap);
        const leftEdge = (root.width - itemWidth) / 2;
        const rightEdge = leftEdge + itemWidth;
        return itemWidth > 0 && leftEdge >= leftOccupiedRight + gap && rightEdge <= rightOccupiedLeft - gap;
    }

    function rebuildBarIslandMasks(excludeItem = null): void {
        const masks = [];
        if (GlobalConfig.appearance.islands) {
            const mode = GlobalConfig.appearance.islandMode;
            if (mode === "unified") {
                if (unifiedBarBg?.inputMask)
                    masks.push(unifiedBarBg.inputMask);
            } else if (mode === "sections") {
                for (let i = 0; i < sectionIslandsRepeater.count; i++) {
                    const it = sectionIslandsRepeater.itemAt(i);
                    if (it && it !== excludeItem && it.inputMask)
                        masks.push(it.inputMask);
                }
            } else if (mode === "widgets") {
                for (let i = 0; i < widgetIslandsRepeater.count; i++) {
                    const it = widgetIslandsRepeater.itemAt(i);
                    if (it && it !== excludeItem && it.inputMask)
                        masks.push(it.inputMask);
                }
            }
        }
        root.barIslandMasks = masks;
    }

    function pointInBarIsland(px: real, py: real): bool {
        if (!GlobalConfig.appearance.islands || !bar.visible)
            return false;
        const mode = GlobalConfig.appearance.islandMode;
        if (mode === "unified") {
            return unifiedBarBg.visible
                && px >= unifiedBarBg.x && px <= unifiedBarBg.x + unifiedBarBg.width
                && py >= unifiedBarBg.y && py <= unifiedBarBg.y + unifiedBarBg.height;
        }
        const rep = mode === "sections" ? sectionIslandsRepeater : widgetIslandsRepeater;
        for (let i = 0; i < rep.count; i++) {
            const it = rep.itemAt(i);
            if (it && it.visible
                && px >= it.x && px <= it.x + it.width
                && py >= it.y && py <= it.y + it.height)
                return true;
        }
        return false;
    }

    Component.onCompleted: rebuildBarIslandMasks()

    Connections {
        target: GlobalConfig.appearance

        function onIslandsChanged(): void {
            root.rebuildBarIslandMasks();
        }

        function onIslandModeChanged(): void {
            root.rebuildBarIslandMasks();
        }
    }

    readonly property int dragMaskPadding: {
        if (!(interactions?.pressed ?? false))
            return 0;

        if (focusGrab.active || panels.popouts.isDetached)
            return 0;

        if (specialWs || monitor?.activeWorkspace?.toplevels.values.length > 0)
            return 0;

        const thresholds = [];
        for (const panel of ["dashboard", "launcher", "session", "sidebar"])
            if (contentItem.Config[panel].enabled)
                thresholds.push(contentItem.Config[panel].dragThreshold);
        return thresholds.length > 0 ? Math.max(...thresholds) : 0;
    }

    onHasFullscreenChanged: {
        screenState.launcher = false;
        if (!usePowerHub)
            screenState.session = false;
        screenState.dashboard = false;
        panels.notch.expanded = false;
        panels.popouts.close();
    }

    name: "drawers"
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: (fsTransitionProg > 0 && (contentItem.Config.general.showOverFullscreen || fsTransitionProg < 1 || panels.notch.visible)) || (specialWs && hasFullscreenOnNormalWs) ? WlrLayer.Overlay : WlrLayer.Top
    WlrLayershell.keyboardFocus: screenState.launcher || (!usePowerHub && screenState.session) || screenState.dashboard || screenState.sidebar || panels.popouts.hasCurrent || panels.dynLyrics.seeking
        ? WlrKeyboardFocus.OnDemand
        : WlrKeyboardFocus.None

    mask: hasFullscreen ? emptyRegion : regions

    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true

    Behavior on fsTransitionProg {
        Anim {}
    }

    Behavior on surfaceColour {
        CAnim {}
    }

    Region {
        id: emptyRegion

        x: panels.notifications.x + panels.leftMargin
        y: panels.notifications.y + panels.topMargin
        width: panels.notifications.width
        height: panels.notifications.height

        Region {
            x: root.width - width
            y: panels.osdWrapper.y + panels.topMargin
            width: panels.osdWrapper.width * (1 - panels.osd.offsetScale) + panels.topMargin
            height: panels.osd.height
        }
    }

    Regions {
        id: regions

        bar: bar
        panels: panels
        win: root
    }

    HyprlandFocusGrab {
        id: focusGrab

        active: {
            const s = root.screenState;
            const conf = root.contentItem.Config;
            if (s.session && conf.session.powerHub === true) return false;
            if (s.workspaceDrawer) return true;
            if ((s.launcher && conf.launcher.enabled) || (conf.session.powerHub !== true && s.session && conf.session.enabled) || (s.sidebar && conf.sidebar.enabled))
                return true;
            if (!conf.dashboard.showOnHover && s.dashboard && conf.dashboard.enabled)
                return true;
            if (panels.popouts.currentName.startsWith("traymenu") && (panels.popouts.current as StackView)?.depth > 1)
                return true;
            return false;
        }
        windows: [root]
        onCleared: {
            root.screenState.workspaceDrawer = false;
            root.screenState.launcher = false;
            if (!root.usePowerHub)
                root.screenState.session = false;
            root.screenState.sidebar = false;
            root.screenState.dashboard = false;
            panels.popouts.hasCurrent = false;
            bar.closeTray();
            if (AiEngine.isExpanded)
                AiEngine.setExpanded(false);
        }
    }

    StyledRect {
        anchors.fill: parent
        opacity: (!root.usePowerHub && root.screenState.session && Config.session.enabled) || panels.popouts.detachedMode !== "" ? 0.5 : 0
        color: Qt.rgba(0, 0, 0, 1)

        Behavior on opacity {
            Anim {
                type: Anim.SlowEffects
            }
        }
    }

    Component {
        id: drawerShadowEffect

        MultiEffect {
            shadowEnabled: true
            autoPaddingEnabled: false
            blurMax: 15
            shadowColor: Qt.alpha("black", Math.max(0, root.shadowOpacity))
        }
    }

    Item {
        id: layoutContainer

        Config.screen: root.screen.name
        anchors.fill: parent
        opacity: (GlobalConfig.appearance.pitchBlack ? 1 : (root.effectiveTransparency ? Tokens.transparency.base : root.surfaceColour.a)) * (root.sessionTranslucent ? (1 - root.sessionReveal) : 1)
        layer.enabled: root.shadowEnabled || layoutContainer.opacity < 0.999
        layer.effect: root.shadowEnabled ? drawerShadowEffect : null

        BlobGroup {
            id: blobGroup

            color: GlobalConfig.appearance.pitchBlack ? "#000000" : root.surfaceColour
            smoothing: GlobalConfig.appearance.islands ? 1.5 : root.contentItem.Config.border.smoothing
        }

        BlobInvertedRect {
            Config.screen: root.screen.name
            anchors.fill: parent
            anchors.margins: -50 // Make border thicker to smooth out bulge from closed drawers
            group: GlobalConfig.appearance.islands ? null : blobGroup
            visible: !GlobalConfig.appearance.islands
            radius: contentItem.Config.border.rounding * root.roundingScale
            borderLeft: (Config.bar.position === "left" ? bar.implicitWidth : root.borderThickness) - anchors.margins - root.sdfBorderOffset
            borderRight: (Config.bar.position === "right" ? bar.implicitWidth : root.borderThickness) - anchors.margins - root.sdfBorderOffset
            borderTop: (Config.bar.position === "top" ? bar.implicitHeight : root.borderThickness) - anchors.margins - root.sdfBorderOffset
            borderBottom: (Config.bar.position === "bottom" ? bar.implicitHeight : root.borderThickness) - anchors.margins - root.sdfBorderOffset
        }

        BlobRect {
            id: unifiedBarBg

            Config.screen: root.screen.name
            visible: GlobalConfig.appearance.islands && GlobalConfig.appearance.islandMode === "unified" && bar.visible
            group: visible ? blobGroup : null
            x: bar.x + bar.contentX
            y: bar.y + bar.contentY
            implicitWidth: bar.isHorizontal ? bar.width : bar.contentWidth
            implicitHeight: bar.isHorizontal ? bar.contentWidth : bar.height
            radius: root.islandPillRadius
            deformScale: (0.1 * Config.appearance.deformScale) / 10000

            readonly property Region inputMask: Region {
                Config.screen: root.screen.name
                x: Math.floor(unifiedBarBg.x)
                y: Math.floor(unifiedBarBg.y)
                width: unifiedBarBg.visible ? Math.ceil(unifiedBarBg.width) : 0
                height: unifiedBarBg.visible ? Math.ceil(unifiedBarBg.height) : 0
                intersection: Intersection.Subtract
            }
        }

        Repeater {
            id: sectionIslandsRepeater

            model: (GlobalConfig.appearance.islands && GlobalConfig.appearance.islandMode === "sections") ? bar.islandSections : []
            onItemAdded: root.rebuildBarIslandMasks()
            onItemRemoved: (index, item) => root.rebuildBarIslandMasks(item)

            delegate: BlobRect {
                id: sectionBlob

                required property var modelData

                Config.screen: root.screen.name
                readonly property int capPad: bar.barContent?.sectionCapPad ?? Math.max(bar.islandPad, layoutContainer.Tokens.padding.small)
                readonly property bool hasContent: modelData !== null && (bar.isHorizontal ? modelData.width : modelData.height) > 0

                visible: GlobalConfig.appearance.islands && GlobalConfig.appearance.islandMode === "sections" && bar.visible && hasContent
                group: visible ? blobGroup : null
                x: bar.isHorizontal ? (bar.x + bar.contentX + (modelData?.x ?? 0) - capPad) : (bar.x + bar.contentX)
                y: bar.isHorizontal ? (bar.y + bar.contentY) : (bar.y + bar.contentY + (modelData?.y ?? 0) - capPad)
                implicitWidth: bar.isHorizontal ? ((modelData?.width ?? 0) + capPad * 2) : bar.contentWidth
                implicitHeight: bar.isHorizontal ? bar.contentWidth : ((modelData?.height ?? 0) + capPad * 2)
                radius: root.islandPillRadius
                deformScale: (0.1 * Config.appearance.deformScale) / 10000

                readonly property Region inputMask: Region {
                    Config.screen: root.screen.name
                    x: Math.floor(sectionBlob.x)
                    y: Math.floor(sectionBlob.y)
                    width: sectionBlob.visible ? Math.ceil(sectionBlob.width) : 0
                    height: sectionBlob.visible ? Math.ceil(sectionBlob.height) : 0
                    intersection: Intersection.Subtract
                }
            }
        }

        Repeater {
            id: widgetIslandsRepeater

            model: (GlobalConfig.appearance.islands && GlobalConfig.appearance.islandMode === "widgets") ? bar.widgetEntries : []
            onItemAdded: root.rebuildBarIslandMasks()
            onItemRemoved: (index, item) => root.rebuildBarIslandMasks(item)

            delegate: BlobRect {
                id: widgetBlob

                required property var modelData

                Config.screen: root.screen.name
                readonly property Item sec: modelData?.section ?? null
                readonly property Item entry: modelData?.item ?? null
                readonly property int pad: bar.islandPad
                readonly property bool hasContent: sec !== null && entry !== null && entry.visible && entry.width > 0 && entry.height > 0

                visible: GlobalConfig.appearance.islands && GlobalConfig.appearance.islandMode === "widgets" && bar.visible && hasContent
                group: visible ? blobGroup : null
                x: {
                    if (!sec || !entry || !bar.isHorizontal)
                        return bar.x + bar.contentX;
                    const w = Math.max(bar.contentWidth, entry.width + pad * 2);
                    return bar.x + bar.contentX + sec.x + entry.x + (entry.width - w) / 2;
                }
                y: {
                    if (!sec || !entry || bar.isHorizontal)
                        return bar.y + bar.contentY;
                    const h = Math.max(bar.contentWidth, entry.height + pad * 2);
                    return bar.y + bar.contentY + sec.y + entry.y + (entry.height - h) / 2;
                }
                implicitWidth: bar.isHorizontal ? Math.max(bar.contentWidth, (entry?.width ?? 0) + pad * 2) : bar.contentWidth
                implicitHeight: bar.isHorizontal ? bar.contentWidth : Math.max(bar.contentWidth, (entry?.height ?? 0) + pad * 2)
                radius: root.islandPillRadius
                deformScale: (0.1 * Config.appearance.deformScale) / 10000

                readonly property Region inputMask: Region {
                    Config.screen: root.screen.name
                    x: Math.floor(widgetBlob.x)
                    y: Math.floor(widgetBlob.y)
                    width: widgetBlob.visible ? Math.ceil(widgetBlob.width) : 0
                    height: widgetBlob.visible ? Math.ceil(widgetBlob.height) : 0
                    intersection: Intersection.Subtract
                }
            }
        }

        PanelBg {
            id: dashBg

            panel: panels.dashboard
            deformAmount: 0.1
        }

        PanelBg {
            id: notchBg

            panel: panels.notch
            deformAmount: panels.notch.shouldBeActive ? 0.42 : 0.1
            y: GlobalConfig.appearance.islands ? (panels.notch.y + panels.topMargin) : Math.max(panels.topMargin - panels.notch.height - 2, panels.notch.y + panels.topMargin)
            implicitWidth: panels.notch.width
            implicitHeight: panels.notch.height
        }

        PanelBg {
            id: launcherBg

            panel: panels.launcher
            deformAmount: 0.1
        }

        PanelBg {
            id: sessionBg

            panel: panels.sessionWrapper
            deformAmount: 0.2
            x: panels.sessionWrapper.x + panels.leftMargin
            implicitWidth: panels.sessionWrapper.width
        }

        PanelBg {
            id: sidebarBg

            panel: panels.sidebar
            deformAmount: 0.03
            implicitHeight: panel.height * (1 / rawDeformMatrix.m22) + 2
            
            property bool connectedToPopout: !GlobalConfig.appearance.islands && (Config.bar.position === "top" || Config.bar.position === "bottom") && panels.popouts.sidebarOpen && panels.popouts.currentSection === "end" && panels.popouts.implicitWidth <= panels.sidebar.implicitWidth + 1 && !panels.popouts.isDockPopout
            
            exclude: {
                let arr = [];
                if (panels.sidebar.offsetScale <= 0.08) arr.push(utilsBg);
                if (connectedToPopout) arr.push(popoutBg);
                return arr;
            }
            
            topLeftRadius: GlobalConfig.appearance.islands ? radius : ((Config.bar.position === "top" && connectedToPopout) ? 0 : (Config.bar.position === "bottom" ? Math.max(0, Math.min(1, panels.sidebar.offsetScale / 0.3)) * radius : radius))
            topRightRadius: GlobalConfig.appearance.islands ? radius : ((Config.bar.position === "top" && connectedToPopout) ? 0 : (Config.bar.position === "bottom" ? Math.max(0, Math.min(1, panels.sidebar.offsetScale / 0.3)) * radius : radius))
            bottomLeftRadius: GlobalConfig.appearance.islands ? radius : ((Config.bar.position === "bottom" && connectedToPopout) ? 0 : (Config.bar.position === "right" ? radius : Math.max(0, Math.min(1, panels.sidebar.offsetScale / 0.3)) * radius))
            bottomRightRadius: GlobalConfig.appearance.islands ? radius : ((Config.bar.position === "bottom" && connectedToPopout) ? 0 : (Config.bar.position === "right" ? Math.max(0, Math.min(1, panels.sidebar.offsetScale / 0.3)) * radius : radius))
        }

        PanelBg {
            id: osdBg

            panel: panels.osdWrapper
            deformAmount: 0.25
            x: panels.osdWrapper.x + panels.leftMargin
            implicitWidth: panels.osdWrapper.width
        }

        PanelBg {
            id: workspaceOverviewBg
            
            panel: panels.workspaceOverview
            deformAmount: 0.03
            
            exclude: []
            
            property bool isAnchoredRight: Config.bar.position === "right"
            topRightRadius: GlobalConfig.appearance.islands ? radius : (!isAnchoredRight ? radius : Math.max(0, Math.min(1, panels.workspaceOverview.offsetScale / 0.3)) * radius)
            bottomRightRadius: GlobalConfig.appearance.islands ? radius : (!isAnchoredRight ? radius : Math.max(0, Math.min(1, panels.workspaceOverview.offsetScale / 0.3)) * radius)
            topLeftRadius: GlobalConfig.appearance.islands ? radius : (isAnchoredRight ? radius : Math.max(0, Math.min(1, panels.workspaceOverview.offsetScale / 0.3)) * radius)
            bottomLeftRadius: GlobalConfig.appearance.islands ? radius : (isAnchoredRight ? radius : Math.max(0, Math.min(1, panels.workspaceOverview.offsetScale / 0.3)) * radius)
        }

        PanelBg {
            id: notifsBg

            panel: panels.notifications
        }

        PanelBg {
            id: utilsBg

            panel: panels.utilities
            deformAmount: panels.sidebar.visible ? 0.1 : 0.15
            exclude: panels.sidebar.offsetScale > 0.08 ? [] : [sidebarBg]
            topLeftRadius: GlobalConfig.appearance.islands ? radius : (Config.bar.position === "right" ? radius : (Config.bar.position === "bottom" ? radius : Math.max(0, Math.min(1, panels.sidebar.offsetScale / 0.3)) * radius))
            topRightRadius: GlobalConfig.appearance.islands ? radius : (Config.bar.position === "right" ? Math.max(0, Math.min(1, panels.sidebar.offsetScale / 0.3)) * radius : (Config.bar.position === "bottom" ? radius : Math.max(0, Math.min(1, panels.sidebar.offsetScale / 0.3)) * radius))
            bottomLeftRadius: GlobalConfig.appearance.islands ? radius : (Config.bar.position === "bottom" ? Math.max(0, Math.min(1, panels.sidebar.offsetScale / 0.3)) * radius : radius)
            bottomRightRadius: GlobalConfig.appearance.islands ? radius : (Config.bar.position === "bottom" ? Math.max(0, Math.min(1, panels.sidebar.offsetScale / 0.3)) * radius : radius)
        }

        PanelBg {
            id: dynLyricsBg

            // The dynamic-island lyric panel: same shell-panel surface as the
            // bar popouts and the dashboard, so it grows out of the top border
            // strip and merges with it instead of floating as a detached pill.
            // It must stay in `blobGroup`: the merge is what makes the panel
            // read as attached to the edge.
            panel: panels.dynLyrics
            deformAmount: 0.15
            // Square corners on the attached edge; the rounded end faces the
            // screen interior, the way a popout sits against the bar/border.
            topLeftRadius: 0
            topRightRadius: 0
            bottomLeftRadius: DynLyricsConfig.cornerRadius
            bottomRightRadius: DynLyricsConfig.cornerRadius
        }

        PanelBg {
            id: popoutBg

            // Extra width/height to prevent dynamic movement deformation partially detaching panel from bar
            property real extraShift: (panels.popouts.isDetached || GlobalConfig.appearance.islands) ? 0 : 0.2
            property bool connectedToSidebar: !GlobalConfig.appearance.islands && (bar.position === "top" || bar.position === "bottom") && panels.popouts.sidebarOpen && panels.popouts.currentSection === "end" && panels.popouts.implicitWidth <= panels.sidebar.implicitWidth + 1 && !panels.popouts.isDockPopout

            panel: panels.popoutsWrapper
            deformAmount: connectedToSidebar ? 0.03 : (panels.popouts.isDetached ? 0.05 : panels.popouts.hasCurrent ? 0.15 : 0.1)
            exclude: connectedToSidebar ? [sidebarBg] : []
            
            x: {
                const baseX = panels.popoutsWrapper.x + panels.popouts.x + panels.leftMargin;
                if (bar.position === "left")
                    return baseX - panels.popouts.implicitWidth * extraShift;
                return baseX;
            }
            implicitWidth: {
                if (bar.position === "left" || bar.position === "right")
                    return panels.popouts.implicitWidth * (1 + extraShift);
                return panels.popouts.implicitWidth;
            }
            
            bottomLeftRadius: GlobalConfig.appearance.islands ? radius : ((bar.position === "top" && connectedToSidebar) ? 0 : radius)
            bottomRightRadius: GlobalConfig.appearance.islands ? radius : ((bar.position === "top" && connectedToSidebar) ? 0 : radius)
            topLeftRadius: GlobalConfig.appearance.islands ? radius : ((bar.position === "bottom" && connectedToSidebar) ? 0 : radius)
            topRightRadius: GlobalConfig.appearance.islands ? radius : ((bar.position === "bottom" && connectedToSidebar) ? 0 : radius)

            y: {
                const baseY = panels.popoutsWrapper.y + panels.popouts.y + panels.topMargin;
                if (bar.position === "top")
                    return baseY - panels.popouts.implicitHeight * extraShift;
                if (bar.position === "bottom" && connectedToSidebar)
                    return baseY - Tokens.spacing.medium - 10;
                return baseY;
            }
            implicitHeight: {
                if (bar.position === "top" || bar.position === "bottom") {
                    let h = panels.popouts.implicitHeight * (1 + extraShift);
                    if (connectedToSidebar) h += Tokens.spacing.medium + 10;
                    return h;
                }
                return panels.popouts.implicitHeight;
            }

            Behavior on extraShift {
                Anim {
                    type: Anim.DefaultSpatial
                }
            }
        }
    }

    Interactions {
        id: interactions

        screen: root.screen
        win: root
        popouts: panels.popouts
        screenState: root.screenState
        panels: panels
        bar: bar
        borderThickness: root.borderLayoutThickness
        fullscreen: root.hasFullscreen

        states: [
            State {
                name: "left"
                Config.screen: root.screen.name
                when: Config.bar.position === "left"

                AnchorChanges {
                    target: bar
                    anchors.left: parent.left
                    anchors.right: undefined
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                }
                PropertyChanges {
                    target: bar
                    width: bar.implicitWidth
                    height: undefined
                    anchors.topMargin: GlobalConfig.appearance.islands ? Math.max(0, GlobalConfig.appearance.islandGap) : 0
                    anchors.bottomMargin: GlobalConfig.appearance.islands ? Math.max(0, GlobalConfig.appearance.islandGap) : 0
                    anchors.leftMargin: GlobalConfig.appearance.islands ? Math.max(0, GlobalConfig.appearance.islandGap) : 0
                    anchors.rightMargin: 0
                }
            },

            State {
                name: "right"
                Config.screen: root.screen.name
                when: Config.bar.position === "right"

                AnchorChanges {
                    target: bar
                    anchors.left: undefined
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                }
                PropertyChanges {
                    target: bar
                    width: bar.implicitWidth
                    height: undefined
                    anchors.topMargin: GlobalConfig.appearance.islands ? Math.max(0, GlobalConfig.appearance.islandGap) : 0
                    anchors.bottomMargin: GlobalConfig.appearance.islands ? Math.max(0, GlobalConfig.appearance.islandGap) : 0
                    anchors.leftMargin: 0
                    anchors.rightMargin: GlobalConfig.appearance.islands ? Math.max(0, GlobalConfig.appearance.islandGap) : 0
                }
            },

            State {
                name: "top"
                Config.screen: root.screen.name
                when: Config.bar.position === "top"

                AnchorChanges {
                    target: bar
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.bottom: undefined
                }
                PropertyChanges {
                    target: bar
                    width: undefined
                    height: bar.implicitHeight
                    anchors.leftMargin: GlobalConfig.appearance.islands ? Math.max(0, GlobalConfig.appearance.islandGap) : 0
                    anchors.rightMargin: GlobalConfig.appearance.islands ? Math.max(0, GlobalConfig.appearance.islandGap) : 0
                    anchors.topMargin: GlobalConfig.appearance.islands ? Math.max(0, GlobalConfig.appearance.islandGap) : 0
                    anchors.bottomMargin: 0
                }
            },

            State {
                name: "bottom"
                Config.screen: root.screen.name
                when: Config.bar.position === "bottom"

                AnchorChanges {
                    target: bar
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: undefined
                    anchors.bottom: parent.bottom
                }
                PropertyChanges {
                    target: bar
                    width: undefined
                    height: bar.implicitHeight
                    anchors.leftMargin: GlobalConfig.appearance.islands ? Math.max(0, GlobalConfig.appearance.islandGap) : 0
                    anchors.rightMargin: GlobalConfig.appearance.islands ? Math.max(0, GlobalConfig.appearance.islandGap) : 0
                    anchors.bottomMargin: GlobalConfig.appearance.islands ? Math.max(0, GlobalConfig.appearance.islandGap) : 0
                    anchors.topMargin: 0
                }
            }
        ]

        Panels {
            id: panels

            screen: root.screen
            screenState: root.screenState
            bar: bar
            borderThickness: root.borderThickness
            fullscreen: root.hasFullscreen

            utilities.horizontalStretch: (sidebarBg.rawDeformMatrix.m11 - 1) / 2 + 1
            utilities.deformMatrix: utilsBg.rawDeformMatrix

            dashboard.baseY: root.dashboardInlineInTopBar ? (Math.max(0, GlobalConfig.appearance.islandGap) - panels.topMargin) : 0
            dashboard.transform: Matrix4x4 {
                matrix: dashBg.deformMatrix
            }
            notch.baseY: root.notchInlineInTopBar ? (Math.max(0, GlobalConfig.appearance.islandGap) - panels.topMargin) : 0
            notch.minCollapsedHeight: root.notchInlineInTopBar ? bar.contentWidth : 0
            notch.transform: Matrix4x4 {
                matrix: notchBg.deformMatrix
            }
            launcher.transform: Matrix4x4 {
                matrix: launcherBg.deformMatrix
            }
            session.transform: Matrix4x4 {
                matrix: sessionBg.deformMatrix
            }
            sidebar.transform: Matrix4x4 {
                matrix: sidebarBg.deformMatrix
            }
            osd.transform: Matrix4x4 {
                matrix: osdBg.deformMatrix
            }
            notifications.transform: Matrix4x4 {
                matrix: notifsBg.deformMatrix
            }
            workspaceOverview.transform: Matrix4x4 {
                matrix: workspaceOverviewBg.deformMatrix
            }
            utilities.transform: Matrix4x4 {
                matrix: utilsBg.deformMatrix
            }
            popouts.transform: Matrix4x4 {
                matrix: popoutBg.deformMatrix
            }
            dynLyrics.transform: Matrix4x4 {
                matrix: dynLyricsBg.deformMatrix
            }
        }

        BarWrapper {
            id: bar

            screen: root.screen
            screenState: root.screenState
            popouts: panels.popouts

            fullscreen: root.hasFullscreen
        }
    }

    InvertedCorners {
        anchors.fill: parent
        radius: root.contentItem.Config.border.screenRounding * root.roundingScale
    }

    ShellState.ComponentRef {
        screen: root.screen
        slot: "rootWindow"
        component: root
    }

    ShellState.ComponentRef {
        screen: root.screen
        slot: "interactionWrapper"
        component: interactions
    }

    ShellState.ComponentRef {
        screen: root.screen
        slot: "bar"
        component: bar
    }

    ShellState.ComponentRef {
        screen: root.screen
        slot: "panels"
        component: panels
    }

    component PanelBg: BlobRect {
        required property Item panel
        property real deformAmount: 0.15
        Config.screen: root.screen.name

        visible: panel.visible
        group: panel.visible ? blobGroup : null
        x: panel.x + panels.leftMargin
        y: panel.y + panels.topMargin
        implicitWidth: panel.width
        implicitHeight: panel.height
        radius: Tokens.rounding.extraLarge
        deformScale: (deformAmount * Config.appearance.deformScale) / 10000
    }
}
