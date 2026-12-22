pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Caelestia.Config
import qs.components
import qs.components.containers
import qs.components.controls
import qs.services
import "LatexFormatter.js" as LatexFormatter
import Caelestia.Scheme

Item {
    id: root

    signal suggestionSelected(string promptText)

    // Keep the same message anchored while the container changes size (the
    // expand/collapse morph or the composer growing). A ListView keeps contentY
    // constant, so without this the visible messages drift as the viewport and
    // bubble heights change.
    property bool atBottom: true
    property bool followBottom: true
    property bool userAway: false
    property int topIndex: 0
    property bool applyingAnchor: false
    property bool anchorQueued: false
    property real lastContentY: 0

    function updateAnchor(): void {
        if (root.applyingAnchor)
            return;
        const extent = listView.contentHeight - listView.height;
        const nearBottom = extent <= 0 || listView.contentY >= listView.originY + extent - 2;

        root.atBottom = nearBottom;
        if (nearBottom) {
            root.followBottom = true;
            // Delay clearing so transient growth in Hermes does not make the
            // jump pill blink; it settles hidden once we are really at rest.
            hideJump.restart();
        } else {
            hideJump.stop();
            const movedUp = listView.contentY < root.lastContentY - 1;
            if (movedUp && (listView.moving || listView.dragging || listView.flicking)) {
                root.userAway = true;
                root.followBottom = false;
            }
        }
        root.lastContentY = listView.contentY;

        if (!nearBottom) {
            const index = listView.indexAt(listView.width / 2, listView.contentY + 2);
            if (index >= 0)
                root.topIndex = index;
        }
    }

    Timer {
        id: hideJump

        interval: 500
        onTriggered: {
            if (root.atBottom)
                root.userAway = false;
        }
    }

    function queueAnchor(): void {
        if (root.anchorQueued)
            return;
        root.anchorQueued = true;
        Qt.callLater(() => {
            root.anchorQueued = false;
            root.applyAnchor();
        });
    }

    function applyAnchor(): void {
        if (listView.contentHeight <= 0)
            return;
        root.applyingAnchor = true;
        if (root.atBottom || listView.contentHeight <= listView.height)
            listView.positionViewAtEnd();
        else if (root.topIndex >= 0 && root.topIndex < AiEngine.chatHistory.count)
            listView.positionViewAtIndex(root.topIndex, ListView.Beginning);
        root.applyingAnchor = false;
    }

    Component.onCompleted: root.updateAnchor()

    onWidthChanged: root.queueAnchor()
    onHeightChanged: root.queueAnchor()

    Connections {
        target: AiEngine
        function onScrollToBottomRequested(force) {
            if (force) {
                root.atBottom = true;
                root.followBottom = true;
                root.userAway = false;
                hideJump.stop();
            }
            if (root.followBottom && !listView.moving)
                listView.positionViewAtEnd();
        }
        function onIsThinkingChanged() {
            if (AiEngine.isThinking && root.followBottom) {
                Qt.callLater(() => {
                    if (root.followBottom && !listView.moving)
                        listView.positionViewAtEnd();
                });
            }
        }
    }

    VerticalFadeListView {
        id: listView
        anchors.fill: parent
        spacing: Tokens.spacing.medium
        model: AiEngine.chatHistory
        boundsBehavior: Flickable.StopAtBounds
        onDraggingChanged: {
            if (dragging) {
                root.followBottom = false;
                root.userAway = true;
                hideJump.stop();
            }
        }
        WheelHandler {
            target: null
            blocking: false
            onWheel: event => {
                if (event.angleDelta.y > 0 || event.pixelDelta.y > 0) {
                    root.followBottom = false;
                    root.userAway = true;
                    hideJump.stop();
                }
                event.accepted = false;
            }
        }
        onContentYChanged: root.updateAnchor()
        onContentHeightChanged: {
            // Follow a growing answer only while the user has not taken over
            // the list. The !moving check is what keeps a drag/wheel from being
            // yanked back to the bottom mid-gesture.
            if (root.followBottom && !listView.moving) {
                Qt.callLater(() => {
                    if (root.followBottom && !listView.moving)
                        listView.positionViewAtEnd();
                });
            }
        }

        // Empty State (Logo + Personalized Greeting)
        HorizonMascot {
            anchors.centerIn: parent
            opacity: AiEngine.chatHistory.count === 0 && !AiEngine.isTyping && !AiEngine.isThinking ? 1.0 : 0.0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: 250; easing.type: Easing.InOutQuad } }
            onSuggestionSelected: promptText => root.suggestionSelected(promptText)
        }

        ScrollBar.vertical: StyledScrollBar {
            flickable: listView
        }

        // Authentic Caelestia M3 Expressive Thinking Footer Bubble
        footer: Item {
            width: listView.width
            height: AiEngine.isThinking ? bubbleBg.height + Tokens.spacing.medium : 0
            visible: opacity > 0
            opacity: AiEngine.isThinking ? 1 : 0

            Behavior on height { Anim { type: Anim.DefaultSpatial } }
            Behavior on opacity { Anim { type: Anim.DefaultSpatial } }

            StyledRect {
                id: bubbleBg
                x: Tokens.padding.large
                y: Tokens.spacing.medium / 2
                width: Math.min(listView.width * 0.85, footerCol.implicitWidth + Tokens.padding.medium * 2 + 8)
                height: footerCol.implicitHeight + Tokens.padding.medium * 2
                radius: Tokens.rounding.large
                color: Colours.tPalette.surfaceContainer

                // Asymmetric corners matching assistant bubbles
                topLeftRadius: Tokens.rounding.large
                topRightRadius: Tokens.rounding.large
                bottomLeftRadius: 4
                bottomRightRadius: Tokens.rounding.large

                Column {
                    id: footerCol
                    anchors.fill: parent
                    anchors.margins: Tokens.padding.medium
                    spacing: Tokens.spacing.small

                    Row {
                        spacing: Tokens.spacing.small

                        LoadingIndicator {
                            width: 20
                            height: 20
                            color: Colours.palette.primary
                        }

                        // M3 Expressive Animated Action Text Wrapper
                        Item {
                            width: mainText.implicitWidth
                            height: mainText.implicitHeight
                            Behavior on width { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }

                            StyledText {
                                id: mainText
                                text: displayedText
                                color: Colours.palette.onSurfaceVariant
                                font: Tokens.font.body.small

                                property string displayedText: AiEngine.currentActionText
                                property string nextText: ""

                                transform: Translate { id: textTrans; y: 0 }
                                opacity: 1.0

                                Connections {
                                    target: AiEngine
                                    function onCurrentActionTextChanged() {
                                        if (AiEngine.currentActionText !== mainText.displayedText) {
                                            mainText.nextText = AiEngine.currentActionText;
                                            switchAnim.restart();
                                        }
                                    }
                                }

                                SequentialAnimation {
                                    id: switchAnim
                                    ParallelAnimation {
                                        NumberAnimation { target: textTrans; property: "y"; to: -8; duration: 150; easing.type: Easing.InCubic }
                                        NumberAnimation { target: mainText; property: "opacity"; to: 0.0; duration: 150; easing.type: Easing.InCubic }
                                    }
                                    PropertyAction { target: mainText; property: "displayedText"; value: mainText.nextText }
                                    PropertyAction { target: textTrans; property: "y"; value: 8 }
                                    ParallelAnimation {
                                        NumberAnimation { target: textTrans; property: "y"; to: 0; duration: 400; easing.type: Easing.OutBack; easing.overshoot: 1.5 }
                                        NumberAnimation { target: mainText; property: "opacity"; to: 1.0; duration: 250; easing.type: Easing.OutQuad }
                                    }
                                }

                                SequentialAnimation {
                                    running: AiEngine.isThinking && !switchAnim.running
                                    loops: Animation.Infinite
                                    NumberAnimation { target: mainText; property: "opacity"; from: 1.0; to: 0.4; duration: 800; easing.type: Easing.InOutSine }
                                    NumberAnimation { target: mainText; property: "opacity"; from: 0.4; to: 1.0; duration: 800; easing.type: Easing.InOutSine }
                                }
                            }
                        }

                        Item {
                            visible: AiEngine.currentThoughtText !== ""
                            width: Tokens.spacing.medium
                            height: 1
                        }

                        StyledText {
                            visible: AiEngine.isTyping && AiEngine.turnElapsedSeconds > 0
                            text: AiEngine.turnElapsedSeconds + "s"
                            color: Colours.palette.m3outline
                            font: Tokens.font.label.small
                        }

                        Item {
                            visible: AiEngine.currentThoughtText !== ""
                            width: thoughtRowFooter.implicitWidth
                            height: thoughtRowFooter.implicitHeight

                            Row {
                                id: thoughtRowFooter
                                spacing: Tokens.spacing.small

                                MaterialIcon {
                                    text: "expand_more"
                                    color: Colours.palette.onSurfaceVariant
                                    fontStyle: Tokens.font.icon.small
                                    rotation: AiEngine.isThoughtExpanded ? 180 : 0
                                    Behavior on rotation { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -10
                                cursorShape: Qt.PointingHandCursor
                                onClicked: AiEngine.isThoughtExpanded = !AiEngine.isThoughtExpanded
                            }
                        }
                    }

                    Item {
                        id: footerThoughtContentWrapper
                        width: footerThoughtContent.width
                        height: AiEngine.isThoughtExpanded ? footerThoughtContent.implicitHeight : 0
                        clip: true

                        Behavior on height { NumberAnimation { duration: 200; easing.type: Easing.InOutQuad } }

                        TextEdit {
                            id: footerThoughtContent
                            width: Math.min(implicitWidth, listView.width * 0.85 - Tokens.padding.medium * 2)
                            textFormat: Text.MarkdownText
                            text: LatexFormatter.formatMarkdownWithLatex(AiEngine.currentThoughtText)
                            cursorVisible: false
                            color: Colours.palette.onSurfaceVariant
                            font: Tokens.font.body.small
                            wrapMode: Text.Wrap
                            readOnly: true
                            selectByMouse: true
                            selectionColor: Colours.palette.primary
                            selectedTextColor: Colours.palette.onPrimary
                            opacity: AiEngine.isThoughtExpanded ? 1.0 : 0.0

                            Behavior on opacity {
                                SequentialAnimation {
                                    PauseAnimation { duration: AiEngine.isThoughtExpanded ? 100 : 0 }
                                    NumberAnimation { duration: 150; easing.type: Easing.InOutQuad }
                                }
                            }
                        }
                    }
                }
            }
        }

        delegate: MessageBubble {
            width: listView.width
        }
    }

    // Keep navigation outside the scrolling list so it stays above the composer.
    StyledRect {
        id: jumpToLatest

        readonly property bool shown: !root.atBottom && AiEngine.chatHistory.count > 0 && !shellPermissionCard.visible

        anchors.bottom: parent.bottom
        anchors.right: parent.right
        anchors.bottomMargin: Tokens.padding.small
        anchors.rightMargin: Tokens.padding.small
        implicitWidth: jumpRow.implicitWidth + Tokens.padding.large * 2
        implicitHeight: 32
        radius: Tokens.rounding.full
        color: jumpState.containsMouse
            ? Colours.tPalette.m3surfaceContainerHighest
            : Colours.tPalette.m3surfaceContainerHigh
        opacity: shown ? 1 : 0
        scale: shown ? 1 : 0.92
        visible: opacity > 0.01
        z: 20

        Behavior on color { CAnim {} }
        Behavior on opacity { Anim { type: Anim.DefaultEffects } }
        Behavior on scale { Anim { type: Anim.DefaultSpatial } }

        StateLayer {
            id: jumpState

            radius: Tokens.rounding.full
            color: Colours.palette.m3onSurface
            onClicked: {
                listView.cancelFlick();
                root.atBottom = true;
                root.followBottom = true;
                root.userAway = false;
                hideJump.stop();
                listView.positionViewAtEnd();
            }
        }

        Row {
            id: jumpRow

            anchors.centerIn: parent
            spacing: Tokens.spacing.small

            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                text: qsTr("Jump to latest")
                font: Tokens.font.label.small
                color: Colours.palette.m3onSurfaceVariant
            }

            MaterialIcon {
                anchors.verticalCenter: parent.verticalCenter
                text: "arrow_downward"
                fontStyle: Tokens.font.icon.small
                color: Colours.palette.m3onSurfaceVariant
            }
        }
    }

    // Shell command approval (Agentic mode): blocks the tool until the user decides
    StyledRect {
        id: shellPermissionCard

        readonly property var request: AiEngine.pendingShellApproval

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Tokens.padding.medium
        width: Math.min(parent.width - Tokens.padding.large * 2, 560)
        height: visible ? permissionColumn.implicitHeight + Tokens.padding.medium * 2 : 0
        visible: request !== null
        radius: Tokens.rounding.large
        color: Colours.tPalette.m3surfaceContainerHigh

        Column {
            id: permissionColumn

            anchors.fill: parent
            anchors.margins: Tokens.padding.medium
            spacing: Tokens.spacing.small

            Row {
                spacing: Tokens.spacing.small

                MaterialIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "terminal"
                    color: Colours.palette.m3tertiary
                    fontStyle: Tokens.font.icon.small
                }

                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: shellPermissionCard.request && shellPermissionCard.request.title
                        ? shellPermissionCard.request.title : qsTr("Run this command?")
                    color: Colours.palette.m3onSurface
                    font: Tokens.font.label.medium
                }
            }

            StyledRect {
                width: parent.width
                implicitHeight: commandText.implicitHeight + Tokens.padding.small * 2
                radius: Tokens.rounding.small
                color: Colours.tPalette.m3surfaceContainerLow

                StyledText {
                    id: commandText

                    anchors.fill: parent
                    anchors.margins: Tokens.padding.small
                    text: shellPermissionCard.request ? shellPermissionCard.request.command : ""
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.mono.small
                    wrapMode: Text.WrapAnywhere
                }
            }

            StyledText {
                width: parent.width
                visible: !!(shellPermissionCard.request && shellPermissionCard.request.description)
                text: shellPermissionCard.request ? shellPermissionCard.request.description : ""
                color: Colours.palette.m3onSurfaceVariant
                font: Tokens.font.body.small
                wrapMode: Text.WordWrap
            }

            Row {
                anchors.right: parent.right
                spacing: Tokens.spacing.small

                StyledRect {
                    implicitWidth: denyLabel.implicitWidth + Tokens.padding.large * 2
                    implicitHeight: 34
                    radius: Tokens.rounding.full
                    color: Colours.tPalette.m3surfaceContainerHigh

                    StateLayer {
                        radius: Tokens.rounding.full
                        onClicked: AiEngine.denyShellApproval()
                    }

                    StyledText {
                        id: denyLabel

                        anchors.centerIn: parent
                        text: qsTr("Deny")
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.label.medium
                    }
                }

                StyledRect {
                    implicitWidth: allowLabel.implicitWidth + Tokens.padding.large * 2
                    implicitHeight: 34
                    radius: Tokens.rounding.full
                    color: Colours.palette.m3primary

                    StateLayer {
                        radius: Tokens.rounding.full
                        onClicked: AiEngine.approveShellApproval()
                    }

                    StyledText {
                        id: allowLabel

                        anchors.centerIn: parent
                        text: qsTr("Allow")
                        color: Colours.palette.m3onPrimary
                        font: Tokens.font.label.medium
                    }
                }
            }
        }
    }
}
