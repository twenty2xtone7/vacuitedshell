pragma ComponentBehavior: Bound

import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.modules.nexus.common

PageBase {
    id: root

    title: Tr.tr("OSD")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        // General
        SectionHeader {
            first: true
            text: Tr.tr("General")
        }

        ToggleRow {
            first: true
            text: Tr.trCtx("Enabled", "toggle label")
            subtext: Tr.tr("Show the on-screen display panel")
            configNode: root.targetConfig.osd
            propertyName: "enabled"
            checked: root.targetConfig.osd.enabled
            onToggled: {
                root.targetConfig.osd.enabled = checked;
                root.targetConfig.save();
            }
        }

        ToggleRow {
            text: Tr.tr("Show on hover")
            subtext: Tr.tr("Reveal when the cursor reaches the screen edge")
            configNode: root.targetConfig.osd
            propertyName: "showOnHover"
            checked: root.targetConfig.osd.showOnHover
            onToggled: {
                root.targetConfig.osd.showOnHover = checked;
                root.targetConfig.save();
            }
        }

        StepperRow {
            last: true
            label: Tr.tr("Hide delay")
            subtext: Tr.tr("Time before the OSD closes (ms)")
            configNode: root.targetConfig.osd
            propertyName: "hideDelay"
            value: root.targetConfig.osd.hideDelay
            from: 500
            to: 5000
            stepSize: 100
            onMoved: v => {
                root.targetConfig.osd.hideDelay = Math.round(v);
                root.targetConfig.save();
            }
        }

        // Sliders
        SectionHeader {
            text: Tr.tr("Sliders")
        }

        ToggleRow {
            first: true
            text: Tr.tr("Brightness")
            subtext: Tr.tr("Show the screen brightness slider")
            configNode: root.targetConfig.osd
            propertyName: "enableBrightness"
            checked: root.targetConfig.osd.enableBrightness
            onToggled: {
                root.targetConfig.osd.enableBrightness = checked;
                root.targetConfig.save();
            }
        }

        ToggleRow {
            last: true
            text: Tr.tr("Microphone")
            subtext: Tr.tr("Show the microphone input slider")
            configNode: root.targetConfig.osd
            propertyName: "enableMicrophone"
            checked: root.targetConfig.osd.enableMicrophone
            onToggled: {
                root.targetConfig.osd.enableMicrophone = checked;
                root.targetConfig.save();
            }
        }
    }
}
