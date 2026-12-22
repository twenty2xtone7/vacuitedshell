pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.components.filedialog
import qs.services
import M3Shapes
import Caelestia.Scheme

ColumnLayout {
    id: root

    signal openModelPickerRequested()
    signal openHistoryRequested()
    signal openToolsSettingsRequested()

    readonly property bool hasText: inputArea.text.trim().length > 0 || AiEngine.attachedImageBase64.length > 0 || AiEngine.readyAttachmentCount > 0
    readonly property bool toolsEnabled: GlobalConfig.ai.enableCelestialMode !== false
    readonly property bool agenticEnabled: GlobalConfig.ai.agenticMode === true
    readonly property bool hermesEnabled: AiEngine.hermesMode === true

    // The labeled shelf needs ~470px (plus ~32px more when the vision chip is shown).
    // Below that, collapse the mode chips to icons so nothing gets clipped by the dock edge.
    readonly property bool compactShelf: width < (visionChip.visible ? 500 : 468)

    spacing: Tokens.spacing.small

    Connections {
        target: AiEngine
        function onSelectorOpenChanged() {
            if (!AiEngine.selectorOpen) {
                Qt.callLater(() => inputArea.forceActiveFocus());
            }
        }
    }

    function focusInput() {
        inputArea.forceActiveFocus();
    }

    Process {
        id: clipboardImport
        command: ["python3", Quickshell.shellDir + "/assets/scripts/ai_clipboard.py"]
        property string chatId: ""
        stdout: StdioCollector {
            onStreamFinished: {
                if (clipboardImport.chatId !== AiEngine.currentChatId)
                    return;
                try {
                    const result = JSON.parse(text);
                    if (result.kind === "image") {
                        AiEngine.attachedImageBase64 = result.image_base64;
                        AiEngine.attachedImagePreviewPath = result.preview_path;
                        AiEngine.imageAttachmentLabel = qsTr("Pasted image attached");
                        root.pasteError = "";
                    } else if (result.kind === "text") {
                        inputArea.paste();
                    } else {
                        root.pasteError = result.error || qsTr("Could not paste image");
                        inputArea.paste();
                    }
                } catch (error) {
                    root.pasteError = qsTr("Could not read clipboard");
                    inputArea.paste();
                }
            }
        }
    }

    property string pasteError: ""

    StyledText {
        Layout.fillWidth: true
        visible: root.pasteError !== ""
        text: root.pasteError
        color: Colours.palette.m3error
        font: Tokens.font.label.small
        wrapMode: Text.Wrap
    }

    function setPromptText(txt, autoSend = false) {
        inputArea.text = txt;
        if (autoSend) {
            submitPrompt();
        } else {
            inputArea.forceActiveFocus();
            inputArea.cursorPosition = inputArea.text.length;
        }
    }

    function executeSlashCommand(cmdId) {
        inputArea.clear();
        if (cmdId === "new") {
            AiEngine.createNewChat();
        } else if (cmdId === "learn") {
            AiEngine.learnFromCurrentChat();
        } else if (cmdId === "reset" || cmdId === "clear") {
            AiEngine.clearCurrentChat();
        } else if (cmdId === "history") {
            root.openHistoryRequested();
        } else if (cmdId === "model") {
            root.openModelPickerRequested();
        } else if (cmdId === "tools") {
            root.openToolsSettingsRequested();
        }
    }

    function submitPrompt() {
        var trimmed = inputArea.text.trim();
        if (slashMenu.isOpen && trimmed.indexOf("/") === 0 && trimmed.indexOf(" ") === -1) {
            if (slashMenu.acceptCurrent()) return;
        }
        if (AiEngine.isTyping) {
            if (AiEngine.hermesMode && trimmed.length > 0) {
                inputArea.clear();
                AiEngine.sendHermesSteer(trimmed);
                return;
            }
            AiEngine.abortGeneration();
            return;
        }
        if (!trimmed && !AiEngine.attachedImageBase64 && AiEngine.readyAttachmentCount === 0) return;
        if (trimmed === "/learn") {
            inputArea.clear();
            executeSlashCommand("learn");
            return;
        }
        if (trimmed.indexOf("/learn ") === 0) {
            var hint = trimmed.substring(7).trim();
            inputArea.clear();
            AiEngine.learnFromCurrentChat(hint);
            return;
        }
        inputArea.clear();
        AiEngine.sendPrompt(trimmed, false, "");
    }

    // Attached file pills (text extracted by the bridge)
    StyledRect {
        Layout.fillWidth: true
        visible: AiEngine.attachedFiles.length > 0
        implicitHeight: visible ? attachColumn.implicitHeight + Tokens.padding.small * 2 : 0
        radius: Tokens.rounding.medium
        color: Colours.tPalette.m3surfaceContainerHigh

        ColumnLayout {
            id: attachColumn
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Tokens.padding.small
            spacing: 2

            Repeater {
                model: AiEngine.attachedFiles

                delegate: RowLayout {
                    id: attachRow
                    required property var modelData
                    required property int index
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.small

                    MaterialIcon {
                        text: attachRow.modelData.status === "error" ? "error" : "description"
                        color: attachRow.modelData.status === "error"
                            ? Colours.palette.m3error : Colours.palette.m3onSurfaceVariant
                        fontStyle: Tokens.font.icon.small
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: attachRow.modelData.name +
                            (attachRow.modelData.status === "loading" ? qsTr("  · reading…")
                                : attachRow.modelData.status === "error" ? qsTr("  · unreadable")
                                : qsTr("  · ready"))
                        color: attachRow.modelData.status === "error"
                            ? Colours.palette.m3error : Colours.palette.m3onSurface
                        font: Tokens.font.label.small
                        elide: Text.ElideMiddle
                    }

                    Item {
                        implicitWidth: 22
                        implicitHeight: 22

                        StateLayer {
                            radius: Tokens.rounding.full
                            color: Colours.palette.m3onSurface
                            onClicked: AiEngine.removeAttachment(attachRow.index)
                        }

                        MaterialIcon {
                            anchors.centerIn: parent
                            text: "close"
                            fontStyle: Tokens.font.icon.small
                            color: Colours.palette.m3onSurfaceVariant
                        }
                    }
                }
            }
        }
    }

    // Attached Screenshot Preview Pill (if present)
    StyledRect {
        Layout.fillWidth: true
        visible: AiEngine.attachedImageBase64.length > 0 || AiEngine.isCapturingScreenshot
        implicitHeight: visible ? 54 : 0
        radius: Tokens.rounding.medium
        color: Colours.tPalette.secondaryContainer

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Tokens.padding.medium
            anchors.rightMargin: Tokens.padding.small
            spacing: Tokens.spacing.small

            MaterialIcon {
                visible: AiEngine.attachedImagePreviewPath === ""
                text: AiEngine.isCapturingScreenshot ? "hourglass_top" : "screenshot_monitor"
                fontStyle: Tokens.font.icon.small
                color: Colours.palette.onSecondaryContainer
            }

            Image {
                visible: AiEngine.attachedImagePreviewPath !== ""
                source: visible ? "file://" + AiEngine.attachedImagePreviewPath : ""
                Layout.preferredWidth: 42
                Layout.preferredHeight: 42
                fillMode: Image.PreserveAspectFit
                sourceSize.width: 84
                sourceSize.height: 84
            }

            StyledText {
                Layout.fillWidth: true
                text: AiEngine.isCapturingScreenshot
                    ? qsTr("Capturing display screenshot...")
                    : AiEngine.imageAttachmentLabel
                font: Tokens.font.label.small
                color: Colours.palette.onSecondaryContainer
                elide: Text.ElideRight
            }

            Item {
                implicitWidth: 22
                implicitHeight: 22
                visible: !AiEngine.isCapturingScreenshot

                StateLayer {
                    radius: Tokens.rounding.full
                    color: Colours.palette.onSecondaryContainer
                    onClicked: AiEngine.clearScreenshotAttachment()
                }

                MaterialIcon {
                    anchors.centerIn: parent
                    text: "close"
                    fontStyle: Tokens.font.icon.small
                    color: Colours.palette.onSecondaryContainer
                }
            }
        }
    }

    // Unified Two-Tier Docked Composer Container (Top Shelf + In-Drawer Menus + Bottom Recessed Input Well)
    StyledRect {
        id: composerDock
        Layout.fillWidth: true
        implicitHeight: dockCol.implicitHeight + 8
        radius: 24
        color: Colours.tPalette.surfaceContainer
        clip: true

        ColumnLayout {
            id: dockCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 4
            spacing: 4

            // Tier 1: Connected Top Control Shelf (Model Selector + Tools Toggle + Vision Screenshot)
            RowLayout {
                id: topShelf
                Layout.fillWidth: true
                Layout.leftMargin: 6
                Layout.rightMargin: 6
                Layout.topMargin: 2
                spacing: 6

                // Model Selector Pill Chip
                StyledRect {
                    id: modelChip
                    implicitWidth: Math.min(modelChipRow.implicitWidth + 20, 240)
                    implicitHeight: 26
                    // Give up width first so every toggle chip stays reachable.
                    Layout.fillWidth: true
                    Layout.minimumWidth: 110
                    Layout.maximumWidth: 240
                    radius: 13
                    clip: true
                    color: AiEngine.selectorOpen
                        ? Colours.palette.secondaryContainer
                        : (modelChipState.containsMouse ? Colours.tPalette.surfaceContainerHighest : Colours.tPalette.surfaceContainerHigh)

                    Behavior on color { CAnim {} }
                    Behavior on implicitWidth { Anim { type: Anim.Standard } }

                    StateLayer {
                        id: modelChipState
                        radius: 13
                        color: AiEngine.selectorOpen ? Colours.palette.onSecondaryContainer : Colours.palette.onSurface
                        onClicked: root.openModelPickerRequested()
                    }

                    RowLayout {
                        id: modelChipRow
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 5

                        MaterialIcon {
                            Layout.alignment: Qt.AlignVCenter
                            text: AiEngine.activeProviderIcon
                            fontStyle: Tokens.font.icon.small
                            color: AiEngine.selectorOpen ? Colours.palette.onSecondaryContainer : Colours.palette.primary
                        }

                        StyledText {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: {
                                var m = AiEngine.selectedModel || "auto";
                                var slashIdx = m.lastIndexOf("/");
                                return slashIdx !== -1 ? m.substring(slashIdx + 1) : m;
                            }
                            font: Tokens.font.label.small
                            color: AiEngine.selectorOpen ? Colours.palette.onSecondaryContainer : Colours.palette.onSurface
                            width: Math.min(implicitWidth, 175)
                            elide: Text.ElideRight
                        }

                        MaterialIcon {
                            Layout.alignment: Qt.AlignVCenter
                            text: "expand_less"
                            fontStyle: Tokens.font.icon.small
                            color: AiEngine.selectorOpen ? Colours.palette.onSecondaryContainer : Colours.palette.onSurfaceVariant
                            rotation: AiEngine.selectorOpen ? 180 : 0
                            Behavior on rotation { Anim { type: Anim.Standard } }
                        }
                    }
                }

                // System Tools Toggle Chip
                StyledRect {
                    id: toolsChip
                    implicitWidth: root.compactShelf ? 26 : toolsChipRow.implicitWidth + 18
                    implicitHeight: 26
                    radius: 13
                    color: root.toolsEnabled
                        ? Qt.rgba(Colours.palette.primary.r, Colours.palette.primary.g, Colours.palette.primary.b, 0.16)
                        : Colours.tPalette.surfaceContainerHigh

                    Behavior on color { CAnim {} }
                    Behavior on implicitWidth { Anim { type: Anim.Standard } }

                    ToolTip.visible: toolsChipState.containsMouse && root.compactShelf
                    ToolTip.text: qsTr("Tools")
                    ToolTip.delay: 400

                    StateLayer {
                        id: toolsChipState
                        radius: 13
                        color: root.toolsEnabled ? Colours.palette.primary : Colours.palette.onSurface
                        onClicked: GlobalConfig.ai.enableCelestialMode = !root.toolsEnabled
                    }

                    Row {
                        id: toolsChipRow
                        anchors.centerIn: parent
                        spacing: 4

                        MaterialIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "handyman"
                            fontStyle: Tokens.font.icon.small
                            fill: root.toolsEnabled ? 1 : 0
                            color: root.toolsEnabled ? Colours.palette.primary : Colours.palette.onSurfaceVariant
                            Behavior on color { CAnim {} }
                        }

                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: !root.compactShelf
                            text: qsTr("Tools")
                            font: Tokens.font.label.small
                            color: root.toolsEnabled ? Colours.palette.primary : Colours.palette.onSurfaceVariant
                            Behavior on color { CAnim {} }
                        }
                    }
                }

                // Agentic Mode Toggle Chip
                StyledRect {
                    id: agenticChip
                    implicitWidth: root.compactShelf ? 26 : agenticChipRow.implicitWidth + 18
                    implicitHeight: 26
                    radius: 13
                    color: root.agenticEnabled
                        ? Qt.rgba(Colours.palette.m3tertiary.r, Colours.palette.m3tertiary.g, Colours.palette.m3tertiary.b, 0.16)
                        : Colours.tPalette.m3surfaceContainerHigh

                    Behavior on color { CAnim {} }
                    Behavior on implicitWidth { Anim { type: Anim.Standard } }

                    ToolTip.visible: agenticChipState.containsMouse && root.compactShelf
                    ToolTip.text: qsTr("Agentic mode")
                    ToolTip.delay: 400

                    StateLayer {
                        id: agenticChipState
                        radius: 13
                        color: root.agenticEnabled ? Colours.palette.m3tertiary : Colours.palette.m3onSurface
                        onClicked: GlobalConfig.ai.agenticMode = !root.agenticEnabled
                    }

                    Row {
                        id: agenticChipRow
                        anchors.centerIn: parent
                        spacing: 4

                        MaterialIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "smart_toy"
                            fontStyle: Tokens.font.icon.small
                            fill: root.agenticEnabled ? 1 : 0
                            color: root.agenticEnabled ? Colours.palette.m3tertiary : Colours.palette.m3onSurfaceVariant
                            Behavior on color { CAnim {} }
                        }

                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: !root.compactShelf
                            text: qsTr("Agentic")
                            font: Tokens.font.label.small
                            color: root.agenticEnabled ? Colours.palette.m3tertiary : Colours.palette.m3onSurfaceVariant
                            Behavior on color { CAnim {} }
                        }
                    }
                }

                // Hermes Mode Toggle Chip. Separate backend. Native chats stay put.
                StyledRect {
                    id: hermesChip
                    implicitWidth: root.compactShelf ? 26 : hermesChipRow.implicitWidth + 18
                    implicitHeight: 26
                    radius: 13
                    color: root.hermesEnabled
                        ? Qt.rgba(Colours.palette.m3tertiary.r, Colours.palette.m3tertiary.g, Colours.palette.m3tertiary.b, 0.16)
                        : Colours.tPalette.m3surfaceContainerHigh

                    Behavior on color { CAnim {} }
                    Behavior on implicitWidth { Anim { type: Anim.Standard } }

                    ToolTip.visible: hermesChipState.containsMouse && root.compactShelf
                    ToolTip.text: qsTr("Hermes backend")
                    ToolTip.delay: 400

                    StateLayer {
                        id: hermesChipState
                        radius: 13
                        color: root.hermesEnabled ? Colours.palette.m3tertiary : Colours.palette.m3onSurface
                        onClicked: AiEngine.setHermesMode(!root.hermesEnabled)
                    }

                    Row {
                        id: hermesChipRow
                        anchors.centerIn: parent
                        spacing: 4

                        MaterialIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "neurology"
                            fontStyle: Tokens.font.icon.small
                            fill: root.hermesEnabled ? 1 : 0
                            color: root.hermesEnabled ? Colours.palette.m3tertiary : Colours.palette.m3onSurfaceVariant
                            Behavior on color { CAnim {} }
                        }

                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: !root.compactShelf
                            text: qsTr("Hermes")
                            font: Tokens.font.label.small
                            color: root.hermesEnabled ? Colours.palette.m3tertiary : Colours.palette.m3onSurfaceVariant
                            Behavior on color { CAnim {} }
                        }
                    }
                }

                // File Attachment Chip
                StyledRect {
                    id: attachChip
                    implicitWidth: 26
                    implicitHeight: 26
                    radius: 13
                    color: AiEngine.attachedFiles.length > 0
                        ? Colours.palette.m3secondaryContainer
                        : Colours.tPalette.m3surfaceContainerHigh

                    Behavior on color { CAnim {} }

                    StateLayer {
                        radius: 13
                        color: Colours.palette.m3onSurface
                        onClicked: attachDialog.open()
                    }

                    MaterialIcon {
                        anchors.centerIn: parent
                        text: "attach_file"
                        fontStyle: Tokens.font.icon.small
                        color: AiEngine.attachedFiles.length > 0
                            ? Colours.palette.m3onSecondaryContainer
                            : Colours.palette.m3onSurfaceVariant
                    }
                }

                // Vision Screenshot Capture Chip (only visible when model supports vision)
                StyledRect {
                    id: visionChip
                    visible: AiEngine.isCurrentModelVisionCapable
                    implicitWidth: 26
                    implicitHeight: 26
                    radius: 13
                    color: AiEngine.attachedImageBase64.length > 0
                        ? Colours.palette.secondaryContainer
                        : Colours.tPalette.surfaceContainerHigh

                    Behavior on color { CAnim {} }

                    StateLayer {
                        radius: 13
                        color: Colours.palette.onSurface
                        onClicked: AiEngine.captureScreenshotAttachment()
                    }

                    MaterialIcon {
                        anchors.centerIn: parent
                        text: "add_a_photo"
                        fontStyle: Tokens.font.icon.small
                        color: AiEngine.attachedImageBase64.length > 0
                            ? Colours.palette.onSecondaryContainer
                            : Colours.palette.onSurfaceVariant
                    }
                }

                Item { Layout.fillWidth: true }
            }

            // Inline Expanding Model Picker Drawer (Pushes Top Shelf Upward)
            ModelPickerModal {
                id: inlineModelPicker
                Layout.fillWidth: true
            }

            // Inline Expanding Slash Command Drawer (Pushes Top Shelf Upward when typing '/')
            SlashMenu {
                id: slashMenu
                Layout.fillWidth: true
                filterText: inputArea.text
                onIsOpenChanged: {
                    if (isOpen && AiEngine.selectorOpen) {
                        AiEngine.selectorOpen = false;
                    }
                }
                onCommandTriggered: cmdId => root.executeSlashCommand(cmdId)
            }

            // Tier 2: Full-Width Recessed Input Well + Morphing MaterialShape Button
            StyledRect {
                id: inputWell
                Layout.fillWidth: true
                implicitHeight: Math.max(44, Math.min(inputArea.implicitHeight + Tokens.padding.small * 2 + 4, 132))
                radius: 20
                color: Colours.tPalette.surfaceContainerHigh

                StateLayer {
                    id: inputStateLayer
                    anchors.fill: parent
                    radius: 20
                    hoverEnabled: false
                    cursorShape: Qt.IBeamCursor
                    onClicked: inputArea.forceActiveFocus()
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Tokens.padding.medium
                    anchors.rightMargin: 6
                    spacing: Tokens.spacing.small

                    ScrollView {
                        id: inputScroll
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        TextArea {
                            id: inputArea
                            verticalAlignment: TextInput.AlignVCenter
                            placeholderText: qsTr("Ask Horizon... (/ for commands)")
                            color: Colours.palette.onSurface
                            placeholderTextColor: Colours.palette.outline
                            font: Tokens.font.body.small
                            wrapMode: Text.Wrap
                            selectByMouse: true
                            background: null

                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.IBeamCursor
                                propagateComposedEvents: true
                                onPressed: mouse => {
                                    var mapped = mapToItem(inputStateLayer, mouse.x, mouse.y);
                                    inputStateLayer.press(mapped.x, mapped.y);
                                    mouse.accepted = false;
                                }
                            }

                            Keys.onPressed: event => {
                                if (event.matches(StandardKey.Paste)) {
                                    event.accepted = true;
                                    if (!clipboardImport.running) {
                                        clipboardImport.chatId = AiEngine.currentChatId;
                                        root.pasteError = "";
                                        clipboardImport.running = true;
                                    }
                                    return;
                                }
                                if (event.key === Qt.Key_Escape && AiEngine.isExpanded
                                    && !AiEngine.selectorOpen && !slashMenu.isOpen) {
                                    AiEngine.setExpanded(false);
                                    event.accepted = true;
                                    return;
                                }
                                if (AiEngine.selectorOpen) {
                                    if (event.key === Qt.Key_Up) {
                                        inlineModelPicker.moveUp();
                                        event.accepted = true;
                                        return;
                                    }
                                    if (event.key === Qt.Key_Down) {
                                        inlineModelPicker.moveDown();
                                        event.accepted = true;
                                        return;
                                    }
                                    if (event.key === Qt.Key_Left) {
                                        inlineModelPicker.prevProvider();
                                        event.accepted = true;
                                        return;
                                    }
                                    if (event.key === Qt.Key_Right) {
                                        inlineModelPicker.nextProvider();
                                        event.accepted = true;
                                        return;
                                    }
                                    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Tab) {
                                        inlineModelPicker.acceptCurrent();
                                        event.accepted = true;
                                        return;
                                    }
                                    if (event.key === Qt.Key_Escape) {
                                        AiEngine.selectorOpen = false;
                                        event.accepted = true;
                                        return;
                                    }
                                }
                                if (slashMenu.isOpen) {
                                    if (event.key === Qt.Key_Up) {
                                        slashMenu.moveUp();
                                        event.accepted = true;
                                        return;
                                    }
                                    if (event.key === Qt.Key_Down) {
                                        slashMenu.moveDown();
                                        event.accepted = true;
                                        return;
                                    }
                                    if (event.key === Qt.Key_Tab) {
                                        slashMenu.acceptCurrent();
                                        event.accepted = true;
                                        return;
                                    }
                                    if (event.key === Qt.Key_Escape) {
                                        inputArea.clear();
                                        event.accepted = true;
                                        return;
                                    }
                                }
                                if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && !(event.modifiers & Qt.ShiftModifier)) {
                                    event.accepted = true;
                                    root.submitPrompt();
                                }
                            }
                        }
                    }

                    // 3-State Morphing MaterialShape Send / Abort Button
                    Item {
                        Layout.preferredWidth: 34
                        Layout.preferredHeight: 34
                        Layout.alignment: Qt.AlignVCenter

                        MaterialShape {
                            id: sendShape
                            anchors.fill: parent
                            shape: AiEngine.isTyping
                                ? MaterialShape.Cookie4Sided
                                : (root.hasText ? MaterialShape.Arrow : MaterialShape.SoftBurst)
                            color: AiEngine.isTyping
                                ? Colours.palette.error
                                : (root.hasText ? Colours.palette.primary : Colours.layer(Colours.tPalette.surfaceContainerHighest, 2))
                            scale: sendMouse.pressed
                                ? 0.62
                                : (AiEngine.isTyping
                                    ? (sendMouse.containsMouse ? 0.86 : 0.78)
                                    : (root.hasText ? (sendMouse.containsMouse ? 0.88 : 0.8) : 0.64))
                            rotation: AiEngine.isTyping ? 0 : (root.hasText ? 0 : -45)

                            Behavior on scale { Anim { type: Anim.DefaultSpatial } }
                            Behavior on rotation { Anim { type: Anim.DefaultSpatial } }
                            Behavior on color { CAnim {} }

                            RotationAnimator on rotation {
                                from: 0
                                to: 360
                                duration: 2400
                                loops: Animation.Infinite
                                running: AiEngine.isTyping
                            }

                            MouseArea {
                                id: sendMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: (root.hasText || AiEngine.isTyping) ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: root.submitPrompt()
                            }
                        }
                    }
                }
            }
        }
    }

    FileDialog {
        id: attachDialog
        title: qsTr("Attach a file")
        filterLabel: qsTr("Documents and source")
        filters: ["pdf", "docx", "xlsx", "csv", "txt", "md", "json", "yaml", "yml",
                  "xml", "html", "css", "js", "ts", "tsx", "jsx", "py", "sh", "c",
                  "h", "cpp", "hpp", "rs", "go", "java", "kt", "lua", "qml", "sql",
                  "toml", "ini", "conf", "log"]
        onAccepted: path => AiEngine.attachFiles([path.toString()])
    }
}
