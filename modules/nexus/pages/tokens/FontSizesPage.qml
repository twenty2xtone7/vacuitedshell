import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.modules.nexus.common

PageBase {
    id: root

    title: qsTr("Font Sizes")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: TokenConfig.appearance.spacing.extraSmall / 2

        SectionHeader {
            first: true
            text: qsTr("Scale")
        }

        SliderRow {
            first: true
            last: true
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

        SectionHeader {
            text: qsTr("Body & Labels")
        }

        StepperRow {
            first: true
            Layout.fillWidth: true
            label: qsTr("Body Small")
            value: root.targetConfig.appearance.font.body.small.size
            from: 6
            to: 40
            stepSize: 1
            showReset: true
            configNode: root.targetConfig.appearance.font.body.small
            propertyName: "size"
            onMoved: v => {
                root.targetConfig.appearance.font.body.small.size = Math.round(v);
                root.targetConfig.save();
            }
            onReset: {
                root.targetConfig.appearance.font.body.small.resetOption("size");
                root.targetConfig.save();
            }
        }

        StepperRow {
            Layout.topMargin: TokenConfig.appearance.spacing.extraSmall / 2 - parent.spacing
            Layout.fillWidth: true
            label: qsTr("Body Medium")
            value: root.targetConfig.appearance.font.body.medium.size
            from: 6
            to: 40
            stepSize: 1
            showReset: true
            configNode: root.targetConfig.appearance.font.body.medium
            propertyName: "size"
            onMoved: v => {
                root.targetConfig.appearance.font.body.medium.size = Math.round(v);
                root.targetConfig.save();
            }
            onReset: {
                root.targetConfig.appearance.font.body.medium.resetOption("size");
                root.targetConfig.save();
            }
        }

        StepperRow {
            Layout.topMargin: TokenConfig.appearance.spacing.extraSmall / 2 - parent.spacing
            Layout.fillWidth: true
            label: qsTr("Body Large")
            value: root.targetConfig.appearance.font.body.large.size
            from: 6
            to: 40
            stepSize: 1
            showReset: true
            configNode: root.targetConfig.appearance.font.body.large
            propertyName: "size"
            onMoved: v => {
                root.targetConfig.appearance.font.body.large.size = Math.round(v);
                root.targetConfig.save();
            }
            onReset: {
                root.targetConfig.appearance.font.body.large.resetOption("size");
                root.targetConfig.save();
            }
        }

        StepperRow {
            Layout.topMargin: TokenConfig.appearance.spacing.extraSmall / 2 - parent.spacing
            Layout.fillWidth: true
            label: qsTr("Label Small")
            value: root.targetConfig.appearance.font.label.small.size
            from: 6
            to: 40
            stepSize: 1
            showReset: true
            configNode: root.targetConfig.appearance.font.label.small
            propertyName: "size"
            onMoved: v => {
                root.targetConfig.appearance.font.label.small.size = Math.round(v);
                root.targetConfig.save();
            }
            onReset: {
                root.targetConfig.appearance.font.label.small.resetOption("size");
                root.targetConfig.save();
            }
        }

        StepperRow {
            Layout.topMargin: TokenConfig.appearance.spacing.extraSmall / 2 - parent.spacing
            Layout.fillWidth: true
            label: qsTr("Label Medium")
            value: root.targetConfig.appearance.font.label.medium.size
            from: 6
            to: 40
            stepSize: 1
            showReset: true
            configNode: root.targetConfig.appearance.font.label.medium
            propertyName: "size"
            onMoved: v => {
                root.targetConfig.appearance.font.label.medium.size = Math.round(v);
                root.targetConfig.save();
            }
            onReset: {
                root.targetConfig.appearance.font.label.medium.resetOption("size");
                root.targetConfig.save();
            }
        }

        StepperRow {
            Layout.topMargin: TokenConfig.appearance.spacing.extraSmall / 2 - parent.spacing
            last: true
            Layout.fillWidth: true
            label: qsTr("Label Large")
            value: root.targetConfig.appearance.font.label.large.size
            from: 6
            to: 40
            stepSize: 1
            showReset: true
            configNode: root.targetConfig.appearance.font.label.large
            propertyName: "size"
            onMoved: v => {
                root.targetConfig.appearance.font.label.large.size = Math.round(v);
                root.targetConfig.save();
            }
            onReset: {
                root.targetConfig.appearance.font.label.large.resetOption("size");
                root.targetConfig.save();
            }
        }

        SectionHeader {
            text: qsTr("Titles & Headlines")
        }

        StepperRow {
            first: true
            Layout.fillWidth: true
            label: qsTr("Title Small")
            value: root.targetConfig.appearance.font.title.small.size
            from: 10
            to: 64
            stepSize: 1
            showReset: true
            configNode: root.targetConfig.appearance.font.title.small
            propertyName: "size"
            onMoved: v => {
                root.targetConfig.appearance.font.title.small.size = Math.round(v);
                root.targetConfig.save();
            }
            onReset: {
                root.targetConfig.appearance.font.title.small.resetOption("size");
                root.targetConfig.save();
            }
        }

        StepperRow {
            Layout.topMargin: TokenConfig.appearance.spacing.extraSmall / 2 - parent.spacing
            Layout.fillWidth: true
            label: qsTr("Title Medium")
            value: root.targetConfig.appearance.font.title.medium.size
            from: 10
            to: 64
            stepSize: 1
            showReset: true
            configNode: root.targetConfig.appearance.font.title.medium
            propertyName: "size"
            onMoved: v => {
                root.targetConfig.appearance.font.title.medium.size = Math.round(v);
                root.targetConfig.save();
            }
            onReset: {
                root.targetConfig.appearance.font.title.medium.resetOption("size");
                root.targetConfig.save();
            }
        }

        StepperRow {
            Layout.topMargin: TokenConfig.appearance.spacing.extraSmall / 2 - parent.spacing
            Layout.fillWidth: true
            label: qsTr("Title Large")
            value: root.targetConfig.appearance.font.title.large.size
            from: 10
            to: 64
            stepSize: 1
            showReset: true
            configNode: root.targetConfig.appearance.font.title.large
            propertyName: "size"
            onMoved: v => {
                root.targetConfig.appearance.font.title.large.size = Math.round(v);
                root.targetConfig.save();
            }
            onReset: {
                root.targetConfig.appearance.font.title.large.resetOption("size");
                root.targetConfig.save();
            }
        }

        StepperRow {
            Layout.topMargin: TokenConfig.appearance.spacing.extraSmall / 2 - parent.spacing
            Layout.fillWidth: true
            label: qsTr("Headline Small")
            value: root.targetConfig.appearance.font.headline.small.size
            from: 10
            to: 64
            stepSize: 1
            showReset: true
            configNode: root.targetConfig.appearance.font.headline.small
            propertyName: "size"
            onMoved: v => {
                root.targetConfig.appearance.font.headline.small.size = Math.round(v);
                root.targetConfig.save();
            }
            onReset: {
                root.targetConfig.appearance.font.headline.small.resetOption("size");
                root.targetConfig.save();
            }
        }

        StepperRow {
            Layout.topMargin: TokenConfig.appearance.spacing.extraSmall / 2 - parent.spacing
            Layout.fillWidth: true
            label: qsTr("Headline Medium")
            value: root.targetConfig.appearance.font.headline.medium.size
            from: 10
            to: 64
            stepSize: 1
            showReset: true
            configNode: root.targetConfig.appearance.font.headline.medium
            propertyName: "size"
            onMoved: v => {
                root.targetConfig.appearance.font.headline.medium.size = Math.round(v);
                root.targetConfig.save();
            }
            onReset: {
                root.targetConfig.appearance.font.headline.medium.resetOption("size");
                root.targetConfig.save();
            }
        }

        StepperRow {
            Layout.topMargin: TokenConfig.appearance.spacing.extraSmall / 2 - parent.spacing
            last: true
            Layout.fillWidth: true
            label: qsTr("Headline Large")
            value: root.targetConfig.appearance.font.headline.large.size
            from: 10
            to: 64
            stepSize: 1
            showReset: true
            configNode: root.targetConfig.appearance.font.headline.large
            propertyName: "size"
            onMoved: v => {
                root.targetConfig.appearance.font.headline.large.size = Math.round(v);
                root.targetConfig.save();
            }
            onReset: {
                root.targetConfig.appearance.font.headline.large.resetOption("size");
                root.targetConfig.save();
            }
        }

        SectionHeader {
            text: qsTr("Monospace & Icons")
        }

        StepperRow {
            first: true
            Layout.fillWidth: true
            label: qsTr("Mono Small")
            value: root.targetConfig.appearance.font.mono.small.size
            from: 6
            to: 40
            stepSize: 1
            showReset: true
            configNode: root.targetConfig.appearance.font.mono.small
            propertyName: "size"
            onMoved: v => {
                root.targetConfig.appearance.font.mono.small.size = Math.round(v);
                root.targetConfig.save();
            }
            onReset: {
                root.targetConfig.appearance.font.mono.small.resetOption("size");
                root.targetConfig.save();
            }
        }

        StepperRow {
            Layout.topMargin: TokenConfig.appearance.spacing.extraSmall / 2 - parent.spacing
            Layout.fillWidth: true
            label: qsTr("Mono Medium")
            value: root.targetConfig.appearance.font.mono.medium.size
            from: 6
            to: 40
            stepSize: 1
            showReset: true
            configNode: root.targetConfig.appearance.font.mono.medium
            propertyName: "size"
            onMoved: v => {
                root.targetConfig.appearance.font.mono.medium.size = Math.round(v);
                root.targetConfig.save();
            }
            onReset: {
                root.targetConfig.appearance.font.mono.medium.resetOption("size");
                root.targetConfig.save();
            }
        }

        StepperRow {
            Layout.topMargin: TokenConfig.appearance.spacing.extraSmall / 2 - parent.spacing
            Layout.fillWidth: true
            label: qsTr("Mono Large")
            value: root.targetConfig.appearance.font.mono.large.size
            from: 6
            to: 40
            stepSize: 1
            showReset: true
            configNode: root.targetConfig.appearance.font.mono.large
            propertyName: "size"
            onMoved: v => {
                root.targetConfig.appearance.font.mono.large.size = Math.round(v);
                root.targetConfig.save();
            }
            onReset: {
                root.targetConfig.appearance.font.mono.large.resetOption("size");
                root.targetConfig.save();
            }
        }

        StepperRow {
            Layout.topMargin: TokenConfig.appearance.spacing.extraSmall / 2 - parent.spacing
            Layout.fillWidth: true
            label: qsTr("Icon Small")
            value: root.targetConfig.appearance.font.icon.small.size
            from: 8
            to: 64
            stepSize: 1
            showReset: true
            configNode: root.targetConfig.appearance.font.icon.small
            propertyName: "size"
            onMoved: v => {
                root.targetConfig.appearance.font.icon.small.size = Math.round(v);
                root.targetConfig.save();
            }
            onReset: {
                root.targetConfig.appearance.font.icon.small.resetOption("size");
                root.targetConfig.save();
            }
        }

        StepperRow {
            Layout.topMargin: TokenConfig.appearance.spacing.extraSmall / 2 - parent.spacing
            Layout.fillWidth: true
            label: qsTr("Icon Medium")
            value: root.targetConfig.appearance.font.icon.medium.size
            from: 8
            to: 64
            stepSize: 1
            showReset: true
            configNode: root.targetConfig.appearance.font.icon.medium
            propertyName: "size"
            onMoved: v => {
                root.targetConfig.appearance.font.icon.medium.size = Math.round(v);
                root.targetConfig.save();
            }
            onReset: {
                root.targetConfig.appearance.font.icon.medium.resetOption("size");
                root.targetConfig.save();
            }
        }

        StepperRow {
            Layout.topMargin: TokenConfig.appearance.spacing.extraSmall / 2 - parent.spacing
            Layout.fillWidth: true
            label: qsTr("Icon Large")
            value: root.targetConfig.appearance.font.icon.large.size
            from: 8
            to: 64
            stepSize: 1
            showReset: true
            configNode: root.targetConfig.appearance.font.icon.large
            propertyName: "size"
            onMoved: v => {
                root.targetConfig.appearance.font.icon.large.size = Math.round(v);
                root.targetConfig.save();
            }
            onReset: {
                root.targetConfig.appearance.font.icon.large.resetOption("size");
                root.targetConfig.save();
            }
        }

        StepperRow {
            Layout.topMargin: TokenConfig.appearance.spacing.extraSmall / 2 - parent.spacing
            last: true
            Layout.fillWidth: true
            label: qsTr("Icon Extra Large")
            value: root.targetConfig.appearance.font.icon.extraLarge.size
            from: 8
            to: 64
            stepSize: 1
            showReset: true
            configNode: root.targetConfig.appearance.font.icon.extraLarge
            propertyName: "size"
            onMoved: v => {
                root.targetConfig.appearance.font.icon.extraLarge.size = Math.round(v);
                root.targetConfig.save();
            }
            onReset: {
                root.targetConfig.appearance.font.icon.extraLarge.resetOption("size");
                root.targetConfig.save();
            }
        }
    }
}
