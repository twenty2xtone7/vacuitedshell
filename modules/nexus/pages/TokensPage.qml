import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.modules.nexus.common

PageBase {
    id: root

    title: qsTr("Shell Tokens")

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: TokenConfig.appearance.spacing.extraSmall / 2

        SectionHeader {
            first: true
            text: qsTr("Scaling & Density")
        }

        SliderRow {
            first: true
            Layout.fillWidth: true
            label: qsTr("UI scale")
            valueLabel: Math.round(root.targetConfig.appearance.scale * 100) + "%"
            value: Math.max(0, Math.min(1, (root.targetConfig.appearance.scale - 0.70) / 0.60))
            showReset: true
            configNode: root.targetConfig.appearance
            propertyName: "scale"
            onMoved: v => {
                root.targetConfig.appearance.scale = Math.max(0.70, Math.min(1.30, Math.round((0.70 + v * 0.60) * 20) / 20));
                root.targetConfig.save();
            }
            onReset: {
                root.targetConfig.appearance.resetOption("scale");
                root.targetConfig.save();
            }
        }

        SliderRow {
            Layout.fillWidth: true
            label: qsTr("Font scale")
            valueLabel: Math.round(root.targetConfig.appearance.font.scale * 100) + "%"
            value: Math.max(0, Math.min(1, (root.targetConfig.appearance.font.scale - 0.70) / 0.70))
            showReset: true
            configNode: root.targetConfig.appearance.font
            propertyName: "scale"
            onMoved: v => {
                root.targetConfig.appearance.font.scale = Math.max(0.70, Math.min(1.40, Math.round((0.70 + v * 0.70) * 20) / 20));
                root.targetConfig.save();
            }
            onReset: {
                root.targetConfig.appearance.font.resetOption("scale");
                root.targetConfig.save();
            }
        }

        SliderRow {
            Layout.fillWidth: true
            label: qsTr("Padding scale")
            valueLabel: Math.round(root.targetConfig.appearance.padding.scale * 100) + "%"
            value: Math.max(0, Math.min(1, (root.targetConfig.appearance.padding.scale - 0.50) / 1.00))
            showReset: true
            configNode: root.targetConfig.appearance.padding
            propertyName: "scale"
            onMoved: v => {
                root.targetConfig.appearance.padding.scale = Math.max(0.50, Math.min(1.50, Math.round((0.50 + v * 1.00) * 20) / 20));
                root.targetConfig.save();
            }
            onReset: {
                root.targetConfig.appearance.padding.resetOption("scale");
                root.targetConfig.save();
            }
        }

        SliderRow {
            Layout.fillWidth: true
            label: qsTr("Spacing scale")
            valueLabel: Math.round(root.targetConfig.appearance.spacing.scale * 100) + "%"
            value: Math.max(0, Math.min(1, (root.targetConfig.appearance.spacing.scale - 0.50) / 1.00))
            showReset: true
            configNode: root.targetConfig.appearance.spacing
            propertyName: "scale"
            onMoved: v => {
                root.targetConfig.appearance.spacing.scale = Math.max(0.50, Math.min(1.50, Math.round((0.50 + v * 1.00) * 20) / 20));
                root.targetConfig.save();
            }
            onReset: {
                root.targetConfig.appearance.spacing.resetOption("scale");
                root.targetConfig.save();
            }
        }

        SliderRow {
            Layout.fillWidth: true
            label: qsTr("Rounding scale")
            valueLabel: Math.round(root.targetConfig.appearance.rounding.scale * 100) + "%"
            value: Math.max(0, Math.min(1, root.targetConfig.appearance.rounding.scale / 1.50))
            showReset: true
            configNode: root.targetConfig.appearance.rounding
            propertyName: "scale"
            onMoved: v => {
                root.targetConfig.appearance.rounding.scale = Math.max(0.0, Math.min(1.50, Math.round((v * 1.50) * 20) / 20));
                root.targetConfig.save();
            }
            onReset: {
                root.targetConfig.appearance.rounding.resetOption("scale");
                root.targetConfig.save();
            }
        }

        StepperRow {
            last: true
            Layout.fillWidth: true
            label: qsTr("Bar thickness (inner width)")
            subtext: qsTr("Base width/height of bar widgets before padding (px)")
            value: TokenConfig.sizes.bar.innerWidth
            from: 24
            to: 64
            stepSize: 2
            showReset: true
            onMoved: v => TokenConfig.sizes.bar.innerWidth = Math.round(v)
            onReset: TokenConfig.sizes.bar.resetOption("innerWidth")
        }

        SectionHeader {
            text: qsTr("General")
        }

        NavRow {
            first: true
            Layout.fillWidth: true
            icon: "grid_view"
            text: qsTr("Rounding & Spacing")
            subtext: qsTr("Adjust outer margins, paddings, and corner rounding")
            onClicked: root.nState.openSubPage(1)
        }

        NavRow {
            Layout.fillWidth: true
            icon: "format_size"
            text: qsTr("Font Sizes")
            subtext: qsTr("Set typography scaling for interface text")
            onClicked: root.nState.openSubPage(2)
        }

        NavRow {
            Layout.fillWidth: true
            icon: "space_dashboard"
            text: qsTr("Bar & Dashboard Sizes")
            subtext: qsTr("Adjust widths of top bar widgets and dashboard tiles")
            onClicked: root.nState.openSubPage(3)
        }

        NavRow {
            Layout.fillWidth: true
            icon: "desktop_windows"
            text: qsTr("Window & Lock Sizes")
            subtext: qsTr("Modify proportions for main settings window and lock screen")
            onClicked: root.nState.openSubPage(4)
        }

        NavRow {
            last: true
            Layout.fillWidth: true
            icon: "widgets"
            text: qsTr("Shell Element Sizes")
            subtext: qsTr("Configure launcher grid, notifications, OSD, and sidebars")
            onClicked: root.nState.openSubPage(5)
        }
    }
}
