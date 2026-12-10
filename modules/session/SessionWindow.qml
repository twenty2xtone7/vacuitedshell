pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import Caelestia.Config
import qs.components
import qs.components.containers
import qs.services

StyledWindow {
    id: root

    required property ShellScreen screen
    required property var bar

    readonly property ScreenState screenState: ShellState.forScreen(screen)
    readonly property alias menu: sessionMenu
    readonly property real reveal: sessionMenu.reveal
    readonly property bool opened: sessionMenu.opened
    readonly property bool menuVisible: sessionMenu.visible

    name: "session"
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: sessionMenu.opened ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true

    visible: sessionMenu.opened || sessionMenu.visible
    mask: sessionMenu.opened ? null : emptyMask

    Region {
        id: emptyMask
    }

    Menu {
        id: sessionMenu

        objectName: "sessionMenu"
        anchors.fill: parent
        screen: root.screen
        screenState: root.screenState
        bar: root.bar
    }
}
