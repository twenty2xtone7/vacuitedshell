pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.components
import qs.services
import qs.modules.launcher.services

Item {
    id: root

    required property ShellScreen screen
    required property ScreenState screenState
    required property var panels

    readonly property bool shouldBeActive: screenState.launcher && Config.launcher.enabled

    readonly property real maxHeight: {
        let max = screen.height - Config.border.thickness * 2 + Tokens.padding.extraLarge;
        if (screenState.dashboard)
            max -= panels.dashboard.nonAnimHeight;
        return max;
    }

    property bool keepAlive: false
    property real offsetScale: shouldBeActive ? 0 : 1

    onShouldBeActiveChanged: {
        if (shouldBeActive) {
            unloadTimer.stop();
            gcTimer.stop();
            keepAlive = true;
            implicitHeight = Qt.binding(() => content.implicitHeight);
        } else {
            implicitHeight = implicitHeight; // Break binding during close anim
        }
    }

    onVisibleChanged: {
        if (!visible && !shouldBeActive) {
            if (GameMode.enabled) {
                unloadTimer.stop();
                keepAlive = false;
            } else {
                unloadTimer.restart();
            }
        }
    }

    Connections {
        target: GameMode
        function onEnabledChanged(): void {
            if (GameMode.enabled && !root.shouldBeActive && !root.visible) {
                unloadTimer.stop();
                root.keepAlive = false;
            }
        }
    }

    clip: Config.bar.position === "bottom"
    visible: offsetScale < 1
    anchors.bottomMargin: (Config.bar.position === "bottom" ? 0 : -implicitHeight - 5) * offsetScale
    height: Config.bar.position === "bottom" ? implicitHeight * (1 - offsetScale) : implicitHeight
    implicitHeight: content.implicitHeight
    implicitWidth: content.implicitWidth || 630 // Hard coded fallback for first open
    opacity: 1 - offsetScale

    Component.onCompleted: {
        Qt.callLater(() => Apps) // Load apps on init
        Qt.callLater(() => Emojis.preload()) // Warm the emoji list so the first open has no stall
    }

    Behavior on offsetScale {
        Anim {}
    }

    Timer {
        id: unloadTimer

        interval: 45000
        repeat: false
        onTriggered: {
            if (!root.shouldBeActive && !root.visible)
                root.keepAlive = false;
        }
    }

    Timer {
        id: gcTimer

        interval: 600
        repeat: false
        onTriggered: gc()
    }

    Loader {
        id: content

        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter

        active: root.shouldBeActive || root.visible || root.keepAlive
        onActiveChanged: {
            if (!active)
                gcTimer.restart();
        }

        sourceComponent: Content {
            screenState: root.screenState
            panels: root.panels
            maxHeight: root.maxHeight
        }
    }
}
