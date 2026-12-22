pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.services

// Expanded Horizon surface. The live sidebar AiAssistant is reparented into a
// centred rounded box in the drawers layer surface, so there is exactly one
// ChatView: the visible messages and scroll position morph with the surface
// instead of being re-synchronised between two lists. The box animates from the
// sidebar chat rect to the Nexus-sized target like the popout -> Nexus detach.
Item {
    id: root

    required property Item sidebarItem
    property Item assistantItem: null

    readonly property real targetHeight: Math.max(Tokens.sizes.nexus.minHeight,
        Math.min(root.height - Tokens.padding.extraLarge * 2,
                 Math.round(root.height * Tokens.sizes.nexus.heightMult)))
    readonly property real targetWidth: Math.max(Tokens.sizes.nexus.minWidth,
        Math.min(root.width - Tokens.padding.extraLarge * 2,
                 Math.round(targetHeight * Tokens.sizes.nexus.ratio)))
    readonly property real targetX: Math.round((root.width - targetWidth) / 2)
    readonly property real targetY: Math.round((root.height - targetHeight) / 2)

    property rect sourceRect: Qt.rect(0, 0, 0, 0)
    property bool surfaceActive: false
    property bool closing: false
    property bool animateGeometry: false
    property int animType: Anim.SlowSpatial
    property Item assistantHome: null

    readonly property alias boxItem: box

    anchors.fill: parent
    z: 100
    visible: false

    function captureSourceRect(): void {
        if (root.assistantItem) {
            const p = root.assistantItem.mapToItem(root, 0, 0);
            root.sourceRect = Qt.rect(p.x, p.y, root.assistantItem.width, root.assistantItem.height);
        } else if (root.sidebarItem) {
            const s = root.sidebarItem.mapToItem(root, 0, 0);
            root.sourceRect = Qt.rect(s.x, s.y + 53, root.sidebarItem.width - Tokens.padding.large * 2,
                                      root.sidebarItem.height - 53);
        }
    }

    function syncGeometry(): void {
        box.x = root.sourceRect.x;
        box.y = root.sourceRect.y;
        box.width = root.sourceRect.width;
        box.height = root.sourceRect.height;
    }

    function openSurface(): void {
        if (root.surfaceActive || !root.assistantItem)
            return;

        hideTimer.stop();
        root.closing = false;
        const wasHidden = !box.visible || root.assistantHome === null;

        if (wasHidden) {
            root.captureSourceRect();
            root.animType = Anim.SlowSpatial;
            root.animateGeometry = false;
            root.syncGeometry();

            root.assistantHome = root.assistantItem.parent;
            box.visible = true;
            root.assistantItem.parent = chatHost;
            // The sidebar hands the assistant its size through a Loader, so a
            // plain reparent keeps it at sidebar size. Follow the surface for
            // the whole morph instead.
            root.assistantItem.width = Qt.binding(() => chatHost.width);
            root.assistantItem.height = Qt.binding(() => chatHost.height);
        }

        root.visible = true;
        root.surfaceActive = true;
        scrim.opacity = 0.5;

        Qt.callLater(() => {
            if (!root.surfaceActive)
                return;
            root.animType = Anim.SlowSpatial;
            root.animateGeometry = true;
            box.x = root.targetX;
            box.y = root.targetY;
            box.width = root.targetWidth;
            box.height = root.targetHeight;
        });
    }

    function closeSurface(): void {
        if (!root.surfaceActive)
            return;

        root.surfaceActive = false;
        root.closing = true;
        scrim.opacity = 0;
        root.animType = Anim.DefaultSpatial;
        root.animateGeometry = true;
        box.x = root.sourceRect.x;
        box.y = root.sourceRect.y;
        box.width = root.sourceRect.width;
        box.height = root.sourceRect.height;
        hideTimer.restart();
    }

    function finishClose(): void {
        if (AiEngine.isExpanded || root.surfaceActive)
            return;
        if (root.assistantItem && root.assistantHome) {
            // Capture the home item in the closure: assistantHome is cleared
            // below, and the binding must not read it after that.
            const home = root.assistantHome;
            root.assistantItem.width = Qt.binding(() => home.width);
            root.assistantItem.height = Qt.binding(() => home.height);
            root.assistantItem.parent = home;
        }
        root.assistantHome = null;
        root.closing = false;
        box.visible = false;
        root.visible = false;
    }

    onWidthChanged: {
        if (root.surfaceActive) {
            box.x = root.targetX;
            box.width = root.targetWidth;
        }
    }

    onHeightChanged: {
        if (root.surfaceActive) {
            box.y = root.targetY;
            box.height = root.targetHeight;
        }
    }

    Connections {
        target: AiEngine
        function onIsExpandedChanged() {
            if (AiEngine.isExpanded)
                root.openSurface();
            else
                root.closeSurface();
        }
    }

    Component.onCompleted: {
        if (AiEngine.isExpanded)
            root.openSurface();
    }

    Timer {
        id: hideTimer

        interval: Tokens.anim.durations.expressiveDefaultSpatial + 50
        onTriggered: root.finishClose()
    }

    StyledRect {
        id: scrim

        anchors.fill: parent
        color: Colours.palette.scrim
        opacity: 0
        visible: opacity > 0.001

        Behavior on opacity { Anim { type: Anim.SlowEffects } }
    }

    Item {
        id: box

        visible: false
        clip: true

        Behavior on x {
            enabled: root.animateGeometry
            Anim { type: root.animType }
        }
        Behavior on y {
            enabled: root.animateGeometry
            Anim { type: root.animType }
        }
        Behavior on width {
            enabled: root.animateGeometry
            Anim { type: root.animType }
        }
        Behavior on height {
            enabled: root.animateGeometry
            Anim { type: root.animType }
        }

        StyledRect {
            anchors.fill: parent
            radius: Tokens.rounding.extraLarge
            color: Colours.tPalette.surfaceContainerLow
        }

        // Clicks on empty surface area must stop here. Without this they fall
        // through to the desktop and the focus grab closes the panel.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onClicked: {}
        }

        // The live AiAssistant is parented here while the surface is open.
        Item {
            id: chatHost

            anchors.fill: parent
        }

        // Floating header, faded in once the box is wide enough that it does
        // not crowd the chat column.
        Item {
            id: header

            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.topMargin: Tokens.padding.large
            anchors.leftMargin: Tokens.padding.extraLarge
            anchors.rightMargin: Tokens.padding.extraLarge
            height: 34
            opacity: Math.max(0, Math.min(1, (box.width - 620) / 160))
            visible: opacity > 0.01

            StyledText {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: qsTr("Horizon")
                font: Tokens.font.title.small
                color: Colours.palette.onSurface
            }

            StyledRect {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                implicitWidth: 34
                implicitHeight: 34
                radius: Tokens.rounding.full
                color: collapseState.containsMouse
                    ? Colours.tPalette.surfaceContainerHighest
                    : Colours.tPalette.surfaceContainerHigh

                Behavior on color { CAnim {} }

                StateLayer {
                    id: collapseState
                    radius: Tokens.rounding.full
                    color: Colours.palette.onSurface
                    onClicked: AiEngine.setExpanded(false)
                }

                MaterialIcon {
                    anchors.centerIn: parent
                    text: "close_fullscreen"
                    fontStyle: Tokens.font.icon.small
                    color: Colours.tPalette.onSurfaceVariant
                }
            }
        }
    }
}
