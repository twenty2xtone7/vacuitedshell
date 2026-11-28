pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Caelestia.Config
import qs.components
import qs.services

Item {
    id: delegateItem

    required property string text
    required property bool isUser
    required property bool isFinished
    required property string thoughtText
    required property string toolCallsJson

    // Qt's MarkdownText has no GFM table support. When the reply contains a table,
    // render the whole message as RichText with a small markdown subset converter.
    readonly property bool hasTable: /(^|\n)[ \t]*\|.*\|[ \t]*(\n|$)/.test(delegateItem.text)

    function escHtml(s) {
        return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
    }

    function inlineMd(s) {
        var out = escHtml(s);
        out = out.replace(/`([^`]+)`/g, "<code>$1</code>");
        out = out.replace(/\*\*([^*]+)\*\*/g, "<b>$1</b>");
        out = out.replace(/(^|[^*\w])\*([^*\n]+)\*/g, "$1<i>$2</i>");
        out = out.replace(/\[([^\]]+)\]\((https?:[^)\s]+)\)/g, '<a href="$2">$1</a>');
        return out;
    }

    function tableCells(line) {
        var s = line.trim();
        if (s.startsWith("|"))
            s = s.substring(1);
        if (s.endsWith("|"))
            s = s.substring(0, s.length - 1);
        return s.split("|").map(function (c) { return c.trim(); });
    }

    function isTableSeparator(line) {
        return line.indexOf("|") !== -1 && /^[ \t|:-]+$/.test(line) && line.indexOf("-") !== -1;
    }

    function buildTableHtml(header, rows) {
        var cols = header.length;
        var html = '<table border="1" cellspacing="0" cellpadding="5">';
        html += "<tr>";
        for (var h = 0; h < cols; h++)
            html += "<th><b>" + inlineMd(header[h] || "") + "</b></th>";
        html += "</tr>";
        for (var r = 0; r < rows.length; r++) {
            html += "<tr>";
            for (var c = 0; c < cols; c++)
                html += "<td>" + inlineMd(rows[r][c] || "") + "</td>";
            html += "</tr>";
        }
        return html + "</table>";
    }

    function markdownToRich(md) {
        var lines = md.split("\n");
        var out = [];
        var i = 0;
        while (i < lines.length) {
            var line = lines[i];

            if (/^[ \t]*```/.test(line)) {
                var code = [];
                i++;
                while (i < lines.length && !/^[ \t]*```/.test(lines[i]))
                    code.push(lines[i++]);
                i++;
                out.push("<pre>" + escHtml(code.join("\n")) + "</pre>");
                continue;
            }

            if (line.indexOf("|") !== -1 && i + 1 < lines.length && isTableSeparator(lines[i + 1])) {
                var header = tableCells(line);
                i += 2;
                var rows = [];
                while (i < lines.length && lines[i].indexOf("|") !== -1 && lines[i].trim() !== "") {
                    rows.push(tableCells(lines[i]));
                    i++;
                }
                out.push(buildTableHtml(header, rows));
                continue;
            }

            if (/^[ \t]*[-*_]{3,}[ \t]*$/.test(line)) {
                out.push("<hr/>");
                i++;
                continue;
            }

            var heading = line.match(/^[ \t]*(#{1,6})[ \t]+(.*)$/);
            if (heading) {
                out.push("<h3>" + inlineMd(heading[2]) + "</h3>");
                i++;
                continue;
            }

            if (/^[ \t]*[-*+][ \t]+/.test(line)) {
                var items = [];
                while (i < lines.length && /^[ \t]*[-*+][ \t]+/.test(lines[i])) {
                    items.push("<li>" + inlineMd(lines[i].replace(/^[ \t]*[-*+][ \t]+/, "")) + "</li>");
                    i++;
                }
                out.push("<ul>" + items.join("") + "</ul>");
                continue;
            }

            if (/^[ \t]*\d+\.[ \t]+/.test(line)) {
                var oitems = [];
                while (i < lines.length && /^[ \t]*\d+\.[ \t]+/.test(lines[i])) {
                    oitems.push("<li>" + inlineMd(lines[i].replace(/^[ \t]*\d+\.[ \t]+/, "")) + "</li>");
                    i++;
                }
                out.push("<ol>" + oitems.join("") + "</ol>");
                continue;
            }

            if (/^[ \t]*>[ \t]?/.test(line)) {
                var quote = [];
                while (i < lines.length && /^[ \t]*>[ \t]?/.test(lines[i])) {
                    quote.push(lines[i].replace(/^[ \t]*>[ \t]?/, ""));
                    i++;
                }
                out.push("<blockquote>" + inlineMd(quote.join(" ")) + "</blockquote>");
                continue;
            }

            if (line.trim() === "") {
                i++;
                continue;
            }

            var para = [];
            while (i < lines.length && lines[i].trim() !== "" && !/^[ \t]*(```|#{1,6}[ \t]|[-*+][ \t]|\d+\.[ \t]|>)/.test(lines[i])) {
                para.push(lines[i]);
                i++;
            }
            if (para.length === 0) {
                para.push(lines[i]);
                i++;
            }
            out.push("<p>" + inlineMd(para.join("\n")).replace(/\n/g, "<br/>") + "</p>");
        }
        return out.join("");
    }

    width: parent ? parent.width : 400
    visible: (!delegateItem.isFinished && AiEngine.isThinking)
        ? false
        : (delegateItem.text !== "" || delegateItem.thoughtText !== "")
    height: visible ? bubbleRect.height : 0

    scale: 0.0
    opacity: 0.0

    Component.onCompleted: {
        popInAnim.start();
    }

    ParallelAnimation {
        id: popInAnim
        NumberAnimation { target: delegateItem; property: "scale"; from: 0.8; to: 1.0; duration: 300; easing.type: Easing.OutBack }
        NumberAnimation { target: delegateItem; property: "opacity"; from: 0.0; to: 1.0; duration: 200; easing.type: Easing.OutQuad }
    }

    SequentialAnimation {
        id: popDoneAnim
        NumberAnimation { target: delegateItem; property: "scale"; from: 1.0; to: 1.02; duration: 100; easing.type: Easing.OutQuad }
        NumberAnimation { target: delegateItem; property: "scale"; from: 1.02; to: 1.0; duration: 150; easing.type: Easing.OutSine }
    }

    onIsFinishedChanged: {
        if (isFinished) popDoneAnim.start();
    }

    StyledRect {
        id: bubbleRect
        readonly property real maxBubbleWidth: delegateItem.width * 0.85
        anchors.right: delegateItem.isUser ? parent.right : undefined
        anchors.rightMargin: delegateItem.isUser ? Tokens.padding.large : 0
        anchors.left: delegateItem.isUser ? undefined : parent.left
        anchors.leftMargin: delegateItem.isUser ? 0 : Tokens.padding.large

        width: Math.min(maxBubbleWidth, bubbleLayout.implicitWidth + Tokens.padding.medium * 2 + 8)
        height: bubbleLayout.implicitHeight + Tokens.padding.medium * 2
        radius: Tokens.rounding.large
        color: delegateItem.isUser ? Colours.palette.m3primary : Colours.tPalette.m3surfaceContainer

        // Asymmetric Material 3 message corners
        topLeftRadius: Tokens.rounding.large
        topRightRadius: Tokens.rounding.large
        bottomLeftRadius: delegateItem.isUser ? Tokens.rounding.large : 4
        bottomRightRadius: delegateItem.isUser ? 4 : Tokens.rounding.large

        Column {
            id: bubbleLayout
            anchors.top: parent.top
            anchors.topMargin: Tokens.padding.medium
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Tokens.spacing.small

            property string delegateThought: delegateItem.thoughtText
            property bool isExpanded: false

            // Collapsible Thought Process Header
            Item {
                visible: bubbleLayout.delegateThought !== ""
                implicitWidth: thoughtRow.implicitWidth
                implicitHeight: thoughtRow.implicitHeight
                height: visible ? implicitHeight : 0

                Row {
                    id: thoughtRow
                    spacing: Tokens.spacing.small

                    StyledText {
                        text: qsTr("Thought Process")
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.body.small
                    }

                    MaterialIcon {
                        id: thoughtArrow
                        text: "expand_more"
                        color: Colours.palette.m3onSurfaceVariant
                        fontStyle: Tokens.font.icon.small
                        rotation: bubbleLayout.isExpanded ? 180 : 0
                        Behavior on rotation { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: bubbleLayout.isExpanded = !bubbleLayout.isExpanded
                }
            }

            // Collapsible Thought Process Content
            Item {
                id: thoughtContentWrapper
                width: thoughtContent.width
                height: bubbleLayout.isExpanded ? thoughtContent.implicitHeight : 0
                clip: true

                Behavior on height { NumberAnimation { duration: 200; easing.type: Easing.InOutQuad } }

                TextEdit {
                    id: thoughtContent
                    width: Math.min(implicitWidth, bubbleRect.maxBubbleWidth - Tokens.padding.medium * 2)
                    textFormat: Text.MarkdownText

                    property string fullThought: bubbleLayout.delegateThought
                    property bool cursorVisible: true

                    Timer {
                        running: !delegateItem.isFinished
                        repeat: true
                        interval: 400
                        onTriggered: thoughtContent.cursorVisible = !thoughtContent.cursorVisible
                    }

                    text: delegateItem.isFinished ? fullThought : fullThought + (cursorVisible ? "▌" : "")
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.body.small
                    wrapMode: Text.Wrap
                    readOnly: true
                    selectByMouse: true
                    selectionColor: Colours.palette.m3primary
                    selectedTextColor: Colours.palette.m3onPrimary
                    opacity: bubbleLayout.isExpanded ? 1.0 : 0.0

                    Behavior on opacity {
                        SequentialAnimation {
                            PauseAnimation { duration: bubbleLayout.isExpanded ? 100 : 0 }
                            NumberAnimation { duration: 150; easing.type: Easing.InOutQuad }
                        }
                    }
                }
            }

            // Main Streaming / Markdown Message Text
            TextEdit {
                id: messageText
                textFormat: delegateItem.hasTable ? Text.RichText : Text.MarkdownText
                width: Math.min(implicitWidth, bubbleRect.maxBubbleWidth - Tokens.padding.medium * 2)

                property string fullText: delegateItem.text !== undefined ? delegateItem.text : ""
                property bool cursorVisible: true

                Timer {
                    running: !delegateItem.isFinished
                    repeat: true
                    interval: 400
                    onTriggered: messageText.cursorVisible = !messageText.cursorVisible
                }

                text: {
                    const base = delegateItem.isFinished ? fullText : fullText + (cursorVisible ? "▌" : "");
                    return delegateItem.hasTable ? delegateItem.markdownToRich(base) : base;
                }
                color: delegateItem.isUser ? Colours.palette.m3onPrimary : Colours.palette.m3onSurface
                font: Tokens.font.body.small
                wrapMode: Text.Wrap
                readOnly: true
                selectByMouse: true
                selectionColor: Colours.palette.m3primary
                selectedTextColor: Colours.palette.m3onPrimary
                onLinkActivated: link => Qt.openUrlExternally(link)

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.IBeamCursor
                    propagateComposedEvents: true
                    onPressed: mouse => mouse.accepted = false
                }
            }
        }
    }
}
