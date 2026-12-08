pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services
import qs.modules.launcher.services

Item {
    id: root

    required property var modelData
    required property int index
    required property var controller

    readonly property bool isSelected: root.controller.currentIndex === root.index
    readonly property bool isImage: root.modelData?.isImage ?? false
    readonly property bool isPinned: root.modelData?.isPinned ?? false
    readonly property string kind: root.modelData?.kind ?? "text"
    readonly property string itemKey: root.modelData?.key ?? ""

    property string thumbSource: ""
    property bool thumbFailed: false

    function syncThumb(): void {
        root.thumbFailed = false;
        if (!root.isImage || !root.modelData) {
            root.thumbSource = "";
            return;
        }
        const url = Clipboard.requestImage(root.modelData, false);
        root.thumbSource = url;
    }

    implicitHeight: 58

    anchors.left: parent?.left
    anchors.right: parent?.right

    Component.onCompleted: root.syncThumb()
    onItemKeyChanged: root.syncThumb()

    Connections {
        target: Clipboard

        function onImageReady(key: string, fileUrl: string): void {
            if (key === root.itemKey) {
                root.thumbFailed = false;
                root.thumbSource = fileUrl;
            }
        }

        function onImageFailed(key: string): void {
            if (key === root.itemKey)
                root.thumbFailed = true;
        }
    }

    StateLayer {
        id: rowState

        radius: Tokens.rounding.large
        color: root.isSelected ? Colours.palette.m3primary : Colours.palette.m3onSurface
        onClicked: {
            if (!root.isSelected)
                root.controller.selectIndex(root.index);
            else
                root.controller.copyItem(root.modelData);
        }
        onDoubleClicked: {
            root.controller.selectIndex(root.index);
            root.controller.copyItem(root.modelData);
        }
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Tokens.padding.medium
        anchors.rightMargin: Tokens.padding.small
        anchors.topMargin: Tokens.padding.small
        anchors.bottomMargin: Tokens.padding.small
        spacing: Tokens.spacing.medium

        // Left thumbnail / content-type badge
        StyledClippingRect {
            id: badge

            Layout.preferredWidth: 38
            Layout.preferredHeight: 38
            Layout.fillWidth: false
            Layout.alignment: Qt.AlignVCenter

            radius: Tokens.rounding.medium
            color: {
                if (root.isImage)
                    return Colours.tPalette.m3surfaceContainerHighest;
                if (root.kind === "color")
                    return root.modelData?.colorInfo?.qtColor ?? Colours.tPalette.m3surfaceContainerHighest;
                if (root.kind === "url")
                    return Colours.tPalette.m3secondaryContainer;
                if (root.kind === "code")
                    return Colours.tPalette.m3tertiaryContainer;
                return root.isSelected ? Colours.tPalette.m3primaryContainer : Colours.tPalette.m3surfaceContainerHigh;
            }

            // Subtle inner ring on color swatches so near-surface colors stay distinct
            Rectangle {
                anchors.fill: parent
                radius: badge.radius
                color: "transparent"
                border.width: root.kind === "color" ? 1 : 0
                border.color: Qt.alpha(Colours.palette.m3outline, 0.35)
                visible: root.kind === "color"
            }

            Image {
                id: thumbImage

                anchors.fill: parent
                visible: root.isImage && root.thumbSource !== ""
                asynchronous: true
                cache: false
                smooth: true
                mipmap: true
                fillMode: Image.PreserveAspectCrop
                sourceSize: Qt.size(76, 76)
                source: root.thumbSource
                opacity: status === Image.Ready ? 1 : 0

                Behavior on opacity {
                    Anim {
                        type: Anim.FastEffects
                    }
                }
            }

            MaterialIcon {
                anchors.centerIn: parent
                visible: !root.isImage || thumbImage.status !== Image.Ready
                text: {
                    if (root.isImage)
                        return root.thumbFailed ? "broken_image" : "image";
                    if (root.kind === "color")
                        return "palette";
                    if (root.kind === "url")
                        return "link";
                    if (root.kind === "code")
                        return "code";
                    return "notes";
                }
                color: {
                    if (root.kind === "color") {
                        const lum = root.modelData?.colorInfo?.luminance ?? 0.5;
                        return lum > 0.58 ? "#141418" : "#F8F8FA";
                    }
                    if (root.kind === "url")
                        return Colours.palette.m3onSecondaryContainer;
                    if (root.kind === "code")
                        return Colours.palette.m3onTertiaryContainer;
                    if (root.isSelected && !root.isImage)
                        return Colours.palette.m3onPrimaryContainer;
                    return Colours.palette.m3onSurfaceVariant;
                }
                fontStyle: Tokens.font.icon.medium
            }
        }

        // Center 2-line title + metadata stack
        ColumnLayout {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Layout.alignment: Qt.AlignVCenter
            spacing: 2

            StyledText {
                Layout.fillWidth: true
                Layout.minimumWidth: 0

                text: root.modelData?.title ?? ""
                font: Tokens.font.body.medium
                color: Colours.palette.m3onSurface
                elide: Text.ElideRight
                maximumLineCount: 1
            }

            StyledText {
                Layout.fillWidth: true
                Layout.minimumWidth: 0

                text: root.modelData?.subtitle ?? ""
                font: Tokens.font.label.small
                color: Colours.palette.m3onSurfaceVariant
                elide: Text.ElideRight
                maximumLineCount: 1
            }
        }

        // Right pin button (always visible when pinned, fades in on hover otherwise)
        StyledRect {
            id: pinBtn

            Layout.preferredWidth: 30
            Layout.preferredHeight: 30
            Layout.fillWidth: false
            Layout.alignment: Qt.AlignVCenter

            radius: Tokens.rounding.full
            color: root.isPinned ? Qt.alpha(Colours.palette.m3primaryContainer, 0.75) : "transparent"
            opacity: root.isPinned || rowState.containsMouse || pinState.containsMouse || root.isSelected ? 1 : 0

            Behavior on opacity {
                Anim {
                    type: Anim.FastEffects
                }
            }

            StateLayer {
                id: pinState

                radius: Tokens.rounding.full
                color: root.isPinned ? Colours.palette.m3primary : Colours.palette.m3onSurface
                onClicked: Clipboard.togglePin(root.modelData)
            }

            MaterialIcon {
                anchors.centerIn: parent
                text: "keep"
                fill: root.isPinned ? 1 : 0
                color: root.isPinned ? Colours.palette.m3primary : (pinState.containsMouse ? Colours.palette.m3onSurface : Colours.palette.m3onSurfaceVariant)
                fontStyle: Tokens.font.icon.small

                Behavior on fill {
                    Anim {
                        type: Anim.FastEffects
                    }
                }
            }
        }
    }
}
