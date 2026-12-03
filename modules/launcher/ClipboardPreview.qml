pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.containers
import qs.components.controls
import qs.services
import qs.modules.launcher.services

StyledRect {
    id: root

    required property var item
    required property var controller

    readonly property bool hasItem: root.item !== null && root.item !== undefined
    readonly property string itemKey: root.item?.key ?? ""
    readonly property string kind: root.item?.kind ?? "text"
    readonly property bool isImage: root.item?.isImage ?? false
    readonly property bool isPinned: root.item?.isPinned ?? false
    readonly property bool supportsAlpha: root.isImage && ["png", "webp", "gif", "svg", "ico"].indexOf(root.item?.imageFormat ?? "") !== -1

    property string previewImageSource: ""
    property bool imageLoading: false
    property bool imageError: false

    property string decodedText: ""
    property int decodedChars: 0
    property int decodedLines: 0
    property bool decodedTruncated: false
    property bool textLoading: false
    property bool textIsCode: false

    function _syncItem(): void {
        decodeDebounce.stop();
        root.imageError = false;

        if (!root.hasItem) {
            root.previewImageSource = "";
            root.imageLoading = false;
            root.decodedText = "";
            root.decodedChars = 0;
            root.decodedLines = 0;
            root.decodedTruncated = false;
            root.textLoading = false;
            root.textIsCode = false;
            return;
        }

        if (root.isImage) {
            root.decodedText = "";
            root.textLoading = false;
            const cachedUrl = Clipboard.getCachedImageUrl(root.item);
            if (cachedUrl) {
                root.previewImageSource = cachedUrl;
                root.imageLoading = false;
            } else {
                root.previewImageSource = "";
                root.imageLoading = true;
                decodeDebounce.restart();
            }
        } else {
            root.previewImageSource = "";
            root.imageLoading = false;
            root.textIsCode = root.kind === "code";
            const cached = Clipboard.getCachedText(root.item);
            if (cached) {
                root.decodedText = cached.text;
                root.decodedChars = cached.totalChars;
                root.decodedLines = cached.lineCount;
                root.decodedTruncated = cached.truncated;
                root.textIsCode = root.kind === "code" || Clipboard.looksLikeCode(cached.text);
                root.textLoading = false;
            } else {
                // Show cliphist preview immediately while full text decodes
                root.decodedText = root.item.preview || "";
                root.decodedChars = root.item.charCount || root.decodedText.length;
                root.decodedLines = root.decodedText ? root.decodedText.split("\n").length : 0;
                root.decodedTruncated = false;
                root.textLoading = true;
                decodeDebounce.restart();
            }
        }
    }

    color: Colours.tPalette.m3surfaceContainerHigh
    radius: Tokens.rounding.extraLarge
    clip: true

    Component.onCompleted: root._syncItem()
    onItemKeyChanged: root._syncItem()

    Timer {
        id: decodeDebounce

        interval: 35
        repeat: false
        onTriggered: {
            if (!root.hasItem)
                return;
            if (root.isImage) {
                const url = Clipboard.requestImage(root.item, true);
                if (url) {
                    root.previewImageSource = url;
                    root.imageLoading = false;
                }
            } else {
                Clipboard.requestFullText(root.item);
            }
        }
    }

    Connections {
        target: Clipboard

        function onImageReady(key: string, fileUrl: string): void {
            if (key === root.itemKey) {
                root.previewImageSource = fileUrl;
                root.imageLoading = false;
                root.imageError = false;
            }
        }

        function onImageFailed(key: string): void {
            if (key === root.itemKey) {
                root.imageLoading = false;
                root.imageError = true;
            }
        }

        function onTextReady(key: string, fullText: string, totalChars: int, lineCount: int, truncated: bool): void {
            if (key === root.itemKey) {
                root.decodedText = fullText;
                root.decodedChars = totalChars;
                root.decodedLines = lineCount;
                root.decodedTruncated = truncated;
                root.textIsCode = root.kind === "code" || Clipboard.looksLikeCode(fullText);
                root.textLoading = false;
            }
        }

        function onTextFailed(key: string): void {
            if (key === root.itemKey)
                root.textLoading = false;
        }
    }

    // Empty preview state
    ColumnLayout {
        anchors.centerIn: parent
        visible: !root.hasItem
        spacing: Tokens.spacing.small

        MaterialIcon {
            Layout.alignment: Qt.AlignHCenter
            text: "content_paste_off"
            color: Colours.palette.m3onSurfaceVariant
            fontStyle: Tokens.font.icon.extraLarge
        }

        StyledText {
            Layout.alignment: Qt.AlignHCenter
            text: qsTr("Nothing selected")
            color: Colours.palette.m3onSurfaceVariant
            font: Tokens.font.body.medium
        }
    }

    // Active preview layout
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Tokens.padding.large
        spacing: Tokens.spacing.medium
        visible: root.hasItem

        // 1. Header bar: icon-only type + pinned badges + right metadata
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: false
            spacing: Tokens.spacing.small

            StyledRect {
                Layout.fillWidth: false
                implicitWidth: 28
                implicitHeight: 28
                radius: Tokens.rounding.full
                color: {
                    if (root.isImage)
                        return Colours.palette.m3primaryContainer;
                    if (root.kind === "color" || root.kind === "url")
                        return Colours.palette.m3secondaryContainer;
                    if (root.textIsCode)
                        return Colours.palette.m3tertiaryContainer;
                    return Colours.tPalette.m3surfaceContainerHighest;
                }

                MaterialIcon {
                    anchors.centerIn: parent
                    text: {
                        if (root.isImage)
                            return "image";
                        if (root.kind === "color")
                            return "palette";
                        if (root.kind === "url")
                            return "link";
                        if (root.textIsCode)
                            return "code";
                        return "notes";
                    }
                    color: {
                        if (root.isImage)
                            return Colours.palette.m3onPrimaryContainer;
                        if (root.kind === "color" || root.kind === "url")
                            return Colours.palette.m3onSecondaryContainer;
                        if (root.textIsCode)
                            return Colours.palette.m3onTertiaryContainer;
                        return Colours.palette.m3onSurface;
                    }
                    fontStyle: Tokens.font.icon.small
                }
            }

            StyledRect {
                visible: root.isPinned
                Layout.fillWidth: false
                implicitWidth: 28
                implicitHeight: 28
                radius: Tokens.rounding.full
                color: Qt.alpha(Colours.palette.m3primaryContainer, 0.85)

                MaterialIcon {
                    anchors.centerIn: parent
                    text: "keep"
                    fill: 1
                    color: Colours.palette.m3primary
                    fontStyle: Tokens.font.icon.small
                }
            }

            Item {
                Layout.fillWidth: true
            }

            StyledRect {
                Layout.fillWidth: false
                Layout.maximumWidth: 200
                implicitWidth: Math.min(200, Math.ceil(metaLabel.implicitWidth) + Tokens.padding.medium * 2)
                implicitHeight: 26
                radius: Tokens.rounding.full
                color: Colours.tPalette.m3surfaceContainer

                StyledText {
                    id: metaLabel

                    anchors.centerIn: parent
                    width: Math.min(Math.ceil(implicitWidth), 200 - Tokens.padding.medium * 2)
                    elide: Text.ElideRight
                    text: {
                        if (!root.hasItem)
                            return "";
                        if (root.isImage) {
                            const parts = [];
                            if (root.item.imageSizeLabel)
                                parts.push(root.item.imageSizeLabel);
                            if (root.item.imageDims)
                                parts.push(root.item.imageDims);
                            return parts.join(" · ");
                        }
                        if (root.kind === "url")
                            return root.item.urlInfo?.host ?? "";
                        if (root.kind === "color")
                            return root.item.colorInfo?.hex ?? "";
                        const cLabel = `${root.decodedChars} ${root.decodedChars === 1 ? "char" : "chars"}`;
                        if (root.decodedLines > 1)
                            return `${cLabel} · ${root.decodedLines} lines`;
                        return cLabel;
                    }
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.label.small
                }
            }
        }

        // 2. Center preview stage
        Item {
            id: stage

            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true

            // 2a. Image Preview
            Item {
                anchors.fill: parent
                visible: root.isImage

                StyledClippingRect {
                    id: imageFrame

                    readonly property int fittedW: previewImg.status === Image.Ready && previewImg.paintedWidth > 0
                        ? Math.max(48, Math.round(previewImg.paintedWidth))
                        : Math.round(parent.width)
                    readonly property int fittedH: previewImg.status === Image.Ready && previewImg.paintedHeight > 0
                        ? Math.max(48, Math.round(previewImg.paintedHeight))
                        : Math.round(parent.height)

                    anchors.centerIn: parent
                    width: previewImg.status === Image.Ready ? fittedW : parent.width
                    height: previewImg.status === Image.Ready ? fittedH : parent.height
                    radius: Tokens.rounding.large
                    color: Colours.tPalette.m3surfaceContainer

                    // Subtle transparency grid strictly sized to painted alpha image
                    Canvas {
                        id: checkerCanvas

                        anchors.fill: parent
                        visible: root.supportsAlpha && previewImg.status === Image.Ready
                        onWidthChanged: requestPaint()
                        onHeightChanged: requestPaint()
                        onVisibleChanged: {
                            if (visible)
                                requestPaint();
                        }

                        onPaint: {
                            const ctx = getContext("2d");
                            const cell = 12;
                            const c1 = Colours.palette.m3surfaceContainerLow;
                            const c2 = Colours.palette.m3surfaceContainerHighest;
                            ctx.fillStyle = c1;
                            ctx.fillRect(0, 0, width, height);
                            ctx.fillStyle = c2;
                            for (let y = 0; y < height; y += cell) {
                                for (let x = 0; x < width; x += cell) {
                                    if (((x / cell) + (y / cell)) % 2 === 1)
                                        ctx.fillRect(x, y, cell, cell);
                                }
                            }
                        }

                        Connections {
                            target: Colours
                            function onSchemeChanged(): void {
                                if (checkerCanvas.visible)
                                    checkerCanvas.requestPaint();
                            }
                            function onLightChanged(): void {
                                if (checkerCanvas.visible)
                                    checkerCanvas.requestPaint();
                            }
                        }
                    }

                    Image {
                        id: previewImg

                        anchors.centerIn: parent
                        width: stage.width
                        height: stage.height
                        asynchronous: true
                        cache: false
                        smooth: true
                        mipmap: true
                        fillMode: Image.PreserveAspectFit
                        sourceSize: Qt.size(960, 720)
                        source: root.previewImageSource
                        opacity: status === Image.Ready ? 1 : 0

                        Behavior on opacity {
                            Anim {
                                type: Anim.FastEffects
                            }
                        }
                    }
                }

                LoadingIndicator {
                    anchors.centerIn: parent
                    implicitSize: 32
                    visible: root.isImage && (root.imageLoading || (root.previewImageSource !== "" && previewImg.status === Image.Loading))
                    animated: visible
                }

                ColumnLayout {
                    anchors.centerIn: parent
                    visible: root.isImage && (root.imageError || previewImg.status === Image.Error)
                    spacing: Tokens.spacing.small

                    MaterialIcon {
                        Layout.alignment: Qt.AlignHCenter
                        text: "broken_image"
                        color: Colours.palette.m3onSurfaceVariant
                        fontStyle: Tokens.font.icon.extraLarge
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: qsTr("Failed to decode image")
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.body.small
                    }
                }
            }

            // 2b. Color Swatch Preview
            ColumnLayout {
                anchors.fill: parent
                visible: !root.isImage && root.kind === "color" && root.item?.colorInfo !== null
                spacing: Tokens.spacing.medium

                StyledRect {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: Tokens.rounding.extraLarge
                    color: root.item?.colorInfo?.qtColor ?? Colours.tPalette.m3surfaceContainer

                    Rectangle {
                        anchors.fill: parent
                        radius: parent.radius
                        color: "transparent"
                        border.width: 1
                        border.color: Qt.alpha(Colours.palette.m3outline, 0.28)
                    }

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 4

                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            text: root.item?.colorInfo?.hex ?? ""
                            font: Tokens.font.headline.small
                            color: (root.item?.colorInfo?.luminance ?? 0.5) > 0.58 ? "#141418" : "#FAFAFA"
                        }

                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            text: qsTr("Click a format below to copy")
                            font: Tokens.font.label.small
                            color: Qt.alpha((root.item?.colorInfo?.luminance ?? 0.5) > 0.58 ? "#141418" : "#FAFAFA", 0.72)
                        }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.extraSmall

                    Repeater {
                        model: root.item?.colorInfo ? [
                            { tag: "HEX", value: root.item.colorInfo.hex },
                            { tag: "RGB", value: root.item.colorInfo.rgb },
                            { tag: "HSL", value: root.item.colorInfo.hsl }
                        ] : []

                        delegate: StyledRect {
                            id: fmtRow

                            required property var modelData

                            Layout.fillWidth: true
                            implicitHeight: 34
                            radius: root.Tokens.rounding.medium
                            color: Colours.tPalette.m3surfaceContainer

                            StateLayer {
                                radius: fmtRow.radius
                                onClicked: Clipboard.copyTextDirect(fmtRow.modelData.value, `${fmtRow.modelData.tag}: ${fmtRow.modelData.value}`)
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: root.Tokens.padding.medium
                                anchors.rightMargin: root.Tokens.padding.medium
                                spacing: root.Tokens.spacing.medium

                                StyledText {
                                    Layout.fillWidth: false
                                    text: fmtRow.modelData.tag
                                    font: root.Tokens.font.label.small
                                    color: Colours.palette.m3primary
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: fmtRow.modelData.value
                                    font: root.Tokens.font.mono.small
                                    color: Colours.palette.m3onSurface
                                    elide: Text.ElideRight
                                }

                                MaterialIcon {
                                    Layout.fillWidth: false
                                    text: "content_copy"
                                    color: Colours.palette.m3onSurfaceVariant
                                    fontStyle: root.Tokens.font.icon.small
                                }
                            }
                        }
                    }
                }
            }

            // 2c. URL Card Preview
            ColumnLayout {
                anchors.fill: parent
                visible: !root.isImage && root.kind === "url"
                spacing: Tokens.spacing.medium

                StyledRect {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: Tokens.rounding.large
                    color: Colours.tPalette.m3surfaceContainer
                    clip: true

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: Tokens.padding.large
                        spacing: Tokens.spacing.medium

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Tokens.spacing.medium

                            StyledRect {
                                Layout.preferredWidth: 42
                                Layout.preferredHeight: 42
                                Layout.fillWidth: false
                                radius: Tokens.rounding.large
                                color: Colours.palette.m3secondaryContainer

                                MaterialIcon {
                                    anchors.centerIn: parent
                                    text: "public"
                                    color: Colours.palette.m3onSecondaryContainer
                                    fontStyle: Tokens.font.icon.large
                                }
                            }

                            StyledText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                Layout.alignment: Qt.AlignVCenter
                                text: root.item?.urlInfo?.host ?? ""
                                font: Tokens.font.title.medium
                                color: Colours.palette.m3onSurface
                                elide: Text.ElideRight
                            }
                        }

                        StyledFlickable {
                            id: urlFlick

                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            contentWidth: width
                            contentHeight: urlFullText.implicitHeight
                            clip: true

                            ScrollBar.vertical: StyledScrollBar {
                                flickable: urlFlick
                            }

                            StyledText {
                                id: urlFullText

                                width: urlFlick.width - Tokens.padding.small
                                text: root.decodedText || (root.item?.urlInfo?.url ?? "")
                                font: Tokens.font.mono.small
                                color: Colours.palette.m3primary
                                wrapMode: Text.WrapAnywhere
                            }
                        }
                    }
                }
            }

            // 2d. Plain Text & Code Preview
            StyledRect {
                anchors.fill: parent
                visible: !root.isImage && root.kind !== "color" && root.kind !== "url"
                radius: Tokens.rounding.large
                color: Colours.tPalette.m3surfaceContainer
                clip: true

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: Tokens.padding.medium
                    spacing: Tokens.spacing.small

                    StyledFlickable {
                        id: textFlick

                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        contentWidth: width
                        contentHeight: fullTextLabel.implicitHeight
                        clip: true

                        ScrollBar.vertical: StyledScrollBar {
                            flickable: textFlick
                        }

                        StyledText {
                            id: fullTextLabel

                            width: textFlick.width - Tokens.padding.small
                            text: root.decodedText
                            font: root.textIsCode ? Tokens.font.mono.small : Tokens.font.body.small
                            color: Colours.palette.m3onSurface
                            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                        }
                    }

                    StyledRect {
                        visible: root.decodedTruncated
                        Layout.fillWidth: true
                        implicitHeight: Math.round(truncLabel.implicitHeight + Tokens.padding.extraSmall * 2)
                        radius: Tokens.rounding.small
                        color: Colours.tPalette.m3surfaceContainerHighest

                        StyledText {
                            id: truncLabel

                            anchors.centerIn: parent
                            text: qsTr("Showing first 16 KB of %1 chars — full text copies on Enter").arg(root.decodedChars)
                            font: Tokens.font.label.small
                            color: Colours.palette.m3onSurfaceVariant
                        }
                    }
                }
            }
        }

        // 3. Interactive footer action bar (compact icon-only native IconButtons)
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: false
            spacing: Tokens.spacing.small

            IconButton {
                Layout.fillWidth: false
                isRound: true
                type: IconButton.Filled
                icon: "content_copy"
                font: Tokens.font.icon.medium
                padding: Tokens.padding.small
                inactiveColour: Colours.palette.m3primaryContainer
                inactiveOnColour: Colours.palette.m3onPrimaryContainer
                onClicked: root.controller.copySelected()
            }

            IconButton {
                Layout.fillWidth: false
                isRound: true
                type: IconButton.Tonal
                icon: "content_paste_go"
                font: Tokens.font.icon.medium
                padding: Tokens.padding.small
                inactiveColour: Colours.palette.m3secondaryContainer
                inactiveOnColour: Colours.palette.m3onSecondaryContainer
                onClicked: root.controller.pasteSelected()
            }

            IconButton {
                visible: root.kind === "url"
                Layout.fillWidth: false
                isRound: true
                type: IconButton.Tonal
                icon: "open_in_new"
                font: Tokens.font.icon.medium
                padding: Tokens.padding.small
                inactiveColour: Colours.palette.m3tertiaryContainer
                inactiveOnColour: Colours.palette.m3onTertiaryContainer
                onClicked: root.controller.openSelectedUrl()
            }

            Item {
                Layout.fillWidth: true
            }

            IconButton {
                Layout.fillWidth: false
                isRound: true
                type: IconButton.Tonal
                icon: "delete"
                font: Tokens.font.icon.medium
                padding: Tokens.padding.small
                inactiveColour: Colours.tPalette.m3surfaceContainerHighest
                inactiveOnColour: Colours.palette.m3error
                opacity: root.isPinned ? 0.45 : 1
                onClicked: root.controller.deleteSelected()

                Behavior on opacity {
                    Anim {
                        type: Anim.FastEffects
                    }
                }
            }
        }
    }
}
