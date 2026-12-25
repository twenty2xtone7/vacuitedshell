pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.services
import "services"

// Fan mini-app. The launcher displays this view when the
// `/fan` action is selected; the X button or Escape returns to the
// action list. RPM/temp poll every second while open.
Item {
    id: root

    required property var screenState
    required property SearchBar search

    signal closeRequested

    // Owns keyboard focus while open so arrows adjust the level and Escape
    // returns to actions. The slider itself stays unfocused so native key handling
    // cannot desync it from the backend.
    focus: true

    // One wheel notch (120 units) per level step; remainders accumulate so
    // touchpad scrolls don't jump.
    property real wheelAccum: 0

    function backToActions(): void {
        search.text = GlobalConfig.launcher.actionPrefix;
        search.forceActiveFocus();
        closeRequested();
    }

    readonly property string thermalSubtext: {
        if (FanCtl.thermalPending)
            return FanCtl.thermalOff ? Tr.tr("Reboot to apply") : Tr.tr("Reboot to reenable");
        return FanCtl.thermalOff ? Tr.tr("Disabled · CPU uncapped") : Tr.tr("Enabled");
    }

    function handleWheel(angleY: real): void {
        wheelAccum += angleY;
        while (wheelAccum >= 120) {
            wheelAccum -= 120;
            FanCtl.nudge(1);
        }
        while (wheelAccum <= -120) {
            wheelAccum += 120;
            FanCtl.nudge(-1);
        }
    }

    implicitWidth: Tokens.sizes.launcher.itemWidth * 1.2
    implicitHeight: layout.implicitHeight

    Component.onCompleted: {
        FanCtl.reload();
        root.forceActiveFocus();
    }

    Keys.onLeftPressed: event => {
        FanCtl.nudge(-1);
        event.accepted = true;
    }
    Keys.onDownPressed: event => {
        FanCtl.nudge(-1);
        event.accepted = true;
    }
    Keys.onRightPressed: event => {
        FanCtl.nudge(1);
        event.accepted = true;
    }
    Keys.onUpPressed: event => {
        FanCtl.nudge(1);
        event.accepted = true;
    }
    Keys.onEscapePressed: backToActions()

    WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: event => root.handleWheel(event.angleDelta.y)
    }

    Timer {
        interval: 1000
        repeat: true
        triggeredOnStart: true
        running: root.screenState?.launcher ?? false
        onTriggered: FanCtl.reload()
    }

    ColumnLayout {
        id: layout

        anchors.left: parent.left
        anchors.right: parent.right

        spacing: Tokens.spacing.medium

        // Header
        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            MaterialIcon {
                text: "mode_fan"
                color: Colours.palette.primary
                fontStyle: Tokens.font.icon.medium
                Layout.alignment: Qt.AlignVCenter
            }

            StyledText {
                text: Tr.tr("Fan control")
                font: Tokens.font.title.medium
                Layout.fillWidth: true
                elide: Text.ElideRight
            }

            StyledText {
                visible: FanCtl.tempText !== ""
                text: FanCtl.tempText
                font: Tokens.font.body.small
                color: Colours.palette.onSurfaceVariant
                Layout.alignment: Qt.AlignVCenter
            }

            IconButton {
                icon: "close"
                type: IconButton.Text
                onClicked: root.backToActions()
                Layout.alignment: Qt.AlignVCenter
            }
        }

        // Live readout
        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            StyledText {
                text: FanCtl.modeLabel
                font: Tokens.font.headline.small
                Layout.fillWidth: true
                elide: Text.ElideRight
            }

            MaterialIcon {
                text: "autorenew"
                color: Colours.palette.primary
                fontStyle: Tokens.font.icon.medium
                Layout.alignment: Qt.AlignVCenter
                visible: FanCtl.currentLevel === "auto"
            }
        }

        // Level rail: auto - 0..7 - max. Writes on release, never while
        // dragging, so the EC isn't spammed mid-drag.
        StyledSlider {
            id: levelSlider

            Layout.fillWidth: true
            Layout.preferredHeight: 20

            from: 0
            to: 9
            stepSize: 1
            interactionOnMove: false
            focusPolicy: Qt.NoFocus
            value: FanCtl.sliderPos
            onInteraction: v => FanCtl.setSliderPos(Math.round(v * 9))
        }

        // Tick labels. Centred on the slider's actual thumb positions, so each
        // label sits under the level it selects; the end labels hug the edges
        // because a centred "Auto"/"Max" would overhang the track.
        Item {
            id: tickRow

            Layout.fillWidth: true
            implicitHeight: labelRepeater.implicitHeight

            // Mirror StyledSlider's handle geometry: handle left = filledWidth
            // + extraSmall, handle width 4, filledWidth = (w - 4 - m) * pos.
            function tickCenter(i: int): real {
                const handleWidth = 4;
                const margin = Tokens.spacing.extraSmall;
                return margin + handleWidth / 2 + (width - handleWidth - margin) * (i / 9);
            }

            Repeater {
                id: labelRepeater

                model: ["Auto", "0", "1", "2", "3", "4", "5", "6", "7", "Max"]

                StyledText {
                    required property string modelData
                    required property int index

                    text: modelData
                    font: Tokens.font.label.small
                    color: FanCtl.sliderPos === index ? Colours.palette.primary : Colours.palette.outline
                    x: index === 0 ? 0 : index === 9 ? tickRow.width - width : tickRow.tickCenter(index) - width / 2
                }
            }
        }

        // CPU thermal throttling card: disables the BIOS _PPC/_TPC cap and
        // thermael zones. Kernel module params are read at boot, so reboot
        // is needed for the frequency cap to change.
        StyledRect {
            Layout.fillWidth: true
            radius: Tokens.rounding.large
            color: FanCtl.thermalOff ? Colours.layer(Colours.palette.primaryContainer, 1) : Colours.layer(Colours.palette.surfaceContainerHigh, 1)
            border.width: FanCtl.thermalOff ? 1 : 0
            border.color: Colours.palette.primary
            implicitHeight: thermaelRow.implicitHeight + Tokens.padding.medium * 2

            RowLayout {
                id: thermaelRow

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Tokens.padding.medium
                anchors.rightMargin: Tokens.padding.medium

                spacing: Tokens.spacing.medium

                MaterialIcon {
                    text: "thermostat"
                    color: FanCtl.thermalOff ? Colours.palette.primary : Colours.palette.onSurfaceVariant
                    fontStyle: Tokens.font.icon.medium
                    Layout.alignment: Qt.AlignVCenter
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.extraSmall / 3

                    StyledText {
                        text: Tr.tr("Thermal throttling")
                        font: Tokens.font.body.medium
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                    }

                    StyledText {
                        text: root.thermalSubtext
                        font: Tokens.font.label.small
                        color: FanCtl.thermalOff ? Colours.palette.primary : Colours.palette.outline
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                    }
                }

                StyledSwitch {
                    checked: !FanCtl.thermalOff
                    onToggled: state => FanCtl.setThermal(state)
                    Layout.alignment: Qt.AlignVCenter
                }
            }
        }
    }
}
