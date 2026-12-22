pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Blobs
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.services

// Expandable night-mode settings, modelled on the dashboard/media three-dots
// panel: the same BlobGroup-backed surface grows out of the radial slot.
// It is hosted by the full-screen radial overlay, so screen-bounds clamping
// and click blocking live here instead of in the slot itself.
Item {
    id: root

    property point anchorPoint: Qt.point(0, 0)
    property real anchorRadius: Tokens.padding.extraLargeIncreased
    property bool open: false

    signal dismissRequested()

    readonly property int minTemperature: 1000
    readonly property int maxTemperature: 6500

    readonly property real panelWidth: Math.min(320, Math.max(240, (parent ? parent.width : 320) - Tokens.padding.large * 2))
    readonly property real panelHeight: content.implicitHeight + Tokens.padding.large * 2
    readonly property real safeMargin: Tokens.padding.large

    readonly property bool placeRight: anchorPoint.x < (parent ? parent.width / 2 : 0)
    readonly property bool placeBelow: anchorPoint.y < (parent ? parent.height / 2 : 0)

    readonly property real panelX: {
        if (!parent)
            return 0;
        const preferred = placeRight ? anchorPoint.x + anchorRadius : anchorPoint.x - anchorRadius - panelWidth;
        return Math.max(safeMargin, Math.min(parent.width - panelWidth - safeMargin, preferred));
    }
    readonly property real panelY: {
        if (!parent)
            return 0;
        const preferred = placeBelow ? anchorPoint.y + anchorRadius : anchorPoint.y - anchorRadius - panelHeight;
        return Math.max(safeMargin, Math.min(parent.height - panelHeight - safeMargin, preferred));
    }

    function applyTemperature(pos: real): void {
        const t = minTemperature + Math.max(0, Math.min(1, pos)) * (maxTemperature - minTemperature);
        HyprSunset.setTemperature(t);
    }

    function stepTemperature(delta: int): void {
        HyprSunset.setTemperature(HyprSunset.temperature + delta);
    }

    x: panelX
    y: panelY
    width: panelWidth
    height: panelHeight
    transformOrigin: {
        if (placeRight)
            return placeBelow ? Item.TopLeft : Item.BottomLeft;
        return placeBelow ? Item.TopRight : Item.BottomRight;
    }

    visible: opacity > 0.001
    opacity: open ? 1 : 0
    scale: open ? 1 : 0.35

    Behavior on opacity {
        Anim {
            type: Anim.FastEffects
        }
    }

    Behavior on scale {
        Anim {
            type: Anim.Emphasized
        }
    }

    focus: open
    activeFocusOnTab: false

    Accessible.role: Accessible.Dialog
    Accessible.name: qsTr("Night mode settings")
    Accessible.description: qsTr("Adjust night mode and color temperature")

    onOpenChanged: {
        if (open)
            Qt.callLater(() => root.forceActiveFocus());
    }

    Keys.onEscapePressed: event => {
        root.dismissRequested();
        event.accepted = true;
    }

    // Clicks on empty panel space must not fall through to the radial scrim.
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onClicked: {}
    }

    BlobGroup {
        id: blobGroup

        color: Colours.palette.surfaceContainerHighest
        smoothing: root.Tokens.rounding.medium
        cornerFill: false
    }

    BlobRect {
        anchors.fill: parent
        group: blobGroup
        radius: Tokens.rounding.large
        deformScale: 0.00001
    }

    ColumnLayout {
        id: content

        anchors.fill: parent
        anchors.margins: Tokens.padding.large
        spacing: Tokens.spacing.small

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            MaterialIcon {
                text: "bedtime"
                color: Colours.palette.primary
                fontStyle: Tokens.font.icon.medium
            }

            StyledText {
                Layout.fillWidth: true
                text: qsTr("Night mode")
                color: Colours.palette.onSurface
                font: Tokens.font.body.medium
                elide: Text.ElideRight
            }

            IconButton {
                icon: "close"
                type: IconButton.Text
                font: Tokens.font.icon.small
                Accessible.name: qsTr("Close night mode settings")
                onClicked: root.dismissRequested()
            }
        }

        StyledText {
            Layout.fillWidth: true
            text: qsTr("Warm, low-blue light for late sessions.")
            color: Colours.palette.onSurfaceVariant
            font: Tokens.font.label.small
            wrapMode: Text.WordWrap
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            StyledText {
                Layout.fillWidth: true
                text: qsTr("Enabled")
                color: Colours.palette.onSurface
                font: Tokens.font.body.small
            }

            StyledSwitch {
                checked: HyprSunset.active
                disabled: !HyprSunset.available
                activeFocusOnTab: true
                Accessible.name: qsTr("Enable night mode")
                onToggled: {
                    if (checked !== HyprSunset.active)
                        HyprSunset.toggle();
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            StyledText {
                Layout.fillWidth: true
                text: qsTr("Color temperature")
                color: Colours.palette.onSurface
                font: Tokens.font.body.small
            }

            StyledText {
                text: HyprSunset.temperature + "K"
                color: Colours.palette.onSurfaceVariant
                font: Tokens.font.label.small
            }
        }

        StyledSlider {
            id: temperature

            Layout.fillWidth: true
            Layout.preferredHeight: Tokens.padding.extraLarge

            from: 0
            to: 1
            stepSize: 0.02
            value: (HyprSunset.temperature - root.minTemperature) / (root.maxTemperature - root.minTemperature)
            enabled: HyprSunset.available
            activeFocusOnTab: true

            Accessible.name: qsTr("Night mode color temperature")
            Accessible.description: qsTr("Lower values are warmer. %1 Kelvin.").arg(HyprSunset.temperature)

            onInteraction: v => root.applyTemperature(v)
            onReleased: v => root.applyTemperature(v)

            Keys.onLeftPressed: event => {
                root.stepTemperature(-100);
                event.accepted = true;
            }
            Keys.onRightPressed: event => {
                root.stepTemperature(100);
                event.accepted = true;
            }
            Keys.onDownPressed: event => {
                root.stepTemperature(-100);
                event.accepted = true;
            }
            Keys.onUpPressed: event => {
                root.stepTemperature(100);
                event.accepted = true;
            }
        }

        StyledText {
            Layout.fillWidth: true
            visible: !HyprSunset.available
            text: qsTr("hyprsunset is not installed, so night mode is unavailable.")
            color: Colours.palette.error
            font: Tokens.font.label.small
            wrapMode: Text.WordWrap
        }
    }
}
