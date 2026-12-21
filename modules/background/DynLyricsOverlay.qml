pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import Caelestia.Config
import qs.components
import qs.components.containers
import qs.modules.drawers
import qs.services

// Dynamic-island lyric pill as its own overlay surface.
//
// The pill renders with the desktop-lyrics renderer (word-by-word sweep), which repaints
// every frame; keeping it in the drawers blob window meant redrawing that full-screen
// surface each frame (visible stutter). A dedicated layer-shell surface stays cheap and
// cannot be swallowed by the dashboard opening.
Variants {
    model: Screens.screens.filter(s => {
        const bg = GlobalConfig.forScreen(s.name).background;
        return bg.enabled && bg.desktopLyrics.enabled && DynLyricsConfig.enabled;
    })

    StyledWindow {
        id: win

        required property ShellScreen modelData

        readonly property bool pillEnabled: Config.background.desktopLyrics.enabled && DynLyricsConfig.enabled
        readonly property bool dashboardOpen: ShellState.forScreen(win.modelData).dashboard

        // The dashboard already shows lyrics; hiding the pill keeps it from sitting on
        // top of the dashboard instead of being pushed around by it.
        visible: pillEnabled && !dashboardOpen
        screen: modelData
        name: "dynLyricsOverlay"
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: dyn.seeking ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        mask: Region {
            x: dyn.x
            y: dyn.y
            width: dyn.shown ? dyn.width : 0
            height: dyn.shown ? dyn.height : 0
        }
        color: "transparent"
        surfaceFormat.opaque: false

        anchors.top: true
        anchors.bottom: true
        anchors.left: true
        anchors.right: true

        Item {
            anchors.fill: parent

            DynLyrics {
                id: dyn

                screen: win.modelData
                active: win.pillEnabled
                y: {
                    const barZone = Visibilities.bars.get(win.modelData.name)?.exclusiveZone ?? (Tokens.sizes.bar.innerWidth + Math.max(Tokens.padding.small, Config.border.thickness));
                    return (Config.bar.position === "top" ? barZone : 0) + Tokens.padding.small;
                }
            }
        }
    }
}