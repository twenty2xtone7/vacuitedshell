pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Models
import qs.components
import qs.components.filedialog
import qs.services
import qs.utils

Item {
    id: root

    required property ScreenState screenState
    readonly property FileDialog facePicker: FileDialog {
        title: Tr.tr("Select a profile picture")
        filters: FileSystemModel.Images | FileSystemModel.Videos
        onAccepted: path => {
            if (CUtils.copyFile(Qt.resolvedUrl(path), Qt.resolvedUrl(`${Paths.home}/.face`))) {
                Quickshell.execDetached(["chmod", "644", `${Paths.home}/.face`]);
                // TRANSLATORS: %1 = a file path
                Quickshell.execDetached(["notify-send", "-a", "caelestia-shell", "-u", "low", "-h", `STRING:image-path:${path}`, Tr.tr("Profile picture changed"), Tr.tr("Profile picture changed to %1").arg(Paths.shortenHome(path))]);
            } else {
                // TRANSLATORS: %1 = a file path
                Quickshell.execDetached(["notify-send", "-a", "caelestia-shell", "-u", "critical", Tr.tr("Unable to change profile picture"), Tr.tr("Failed to change profile picture to %1").arg(Paths.shortenHome(path))]);
            }
        }
    }

    property bool initialized: false
    Component.onCompleted: Qt.callLater(() => root.initialized = true)

    readonly property real nonAnimHeight: (content.item as Content)?.nonAnimHeight ?? 0
    readonly property bool shouldBeActive: screenState.dashboard && Config.dashboard.enabled
    readonly property bool panelSettled: shouldBeActive && offsetScale < 0.15
    property bool keepAlive: false
    property real offsetScale: shouldBeActive ? 0 : 1
    property real baseY: 0

    Behavior on baseY {
        enabled: root.initialized
        Anim {}
    }

    onShouldBeActiveChanged: {
        if (shouldBeActive) {
            unloadTimer.stop();
            gcTimer.stop();
            keepAlive = true;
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

    visible: offsetScale < 1
    anchors.topMargin: baseY + (-implicitHeight - 5) * offsetScale
    implicitHeight: content.implicitHeight
    implicitWidth: content.implicitWidth || 854 // Hard coded fallback for first open
    opacity: 1 - offsetScale

    Behavior on offsetScale {
        enabled: root.initialized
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

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom

        active: root.shouldBeActive || root.visible || root.keepAlive
        onActiveChanged: {
            if (!active)
                gcTimer.restart();
        }

        sourceComponent: Content {
            screenState: root.screenState
            facePicker: root.facePicker
            panelSettled: root.panelSettled
        }
    }
}
