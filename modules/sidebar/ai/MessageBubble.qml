pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Caelestia.Config
import qs.components
import qs.services
import "LatexFormatter.js" as LatexFormatter
import Caelestia.Scheme

Item {
    id: delegateItem

    required property string text
    required property bool isUser
    required property bool isFinished
    required property string thoughtText
    required property string toolCallsJson

    readonly property var toolCalls: {
        if (!toolCallsJson || toolCallsJson === "[]") return [];
        try {
            var parsed = JSON.parse(toolCallsJson);
            return Array.isArray(parsed) ? parsed : [];
        } catch (e) {
            return [];
        }
    }
    readonly property bool hasTools: toolCalls.length > 0
    property bool toolsExpanded: false

    function formatMs(ms) {
        var value = Number(ms || 0);
        if (value <= 0) return "";
        if (value < 1000) return value + "ms";
        return (value / 1000).toFixed(1) + "s";
    }

    function toolMeta(tool) {
        var bits = [];
        var args = (tool.args || "").toString();
        if (args && args !== "{}") bits.push(args);
        var result = (tool.result || "").toString();
        if (tool.status === "error") bits.push(result || "failed");
        return bits.join("\n");
    }

    // Markdown -> RichText renderer. Qt's MarkdownText has no GFM tables, task
    // lists, strikethrough or monospace inline code, so every message goes
    // through this converter instead.
    readonly property string codeColor: Colours.palette.m3tertiary.toString()

    function escHtml(s) {
        return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
    }

    function inlineMd(s) {
        var codes = [];
        var links = [];

        s = s.replace(/`([^`]+)`/g, (m, c) => {
            codes.push(c);
            return "\u0001C" + (codes.length - 1) + "\u0001";
        });
        s = s.replace(/\[([^\]]+)\]\(([^)\s]+)\)/g, (m, t, u) => {
            links.push([t, u]);
            return "\u0001L" + (links.length - 1) + "\u0001";
        });

        var out = escHtml(s);

        out = out.replace(/\*\*([^*]+)\*\*/g, "<b>$1</b>");
        out = out.replace(/~~([^~]+)~~/g, "<s>$1</s>");
        out = out.replace(/(^|[^*\w])\*([^*\n]+)\*/g, "$1<i>$2</i>");
        out = out.replace(/(^|[\s(])(https?:\/\/[^\s<)]+)/g, '$1<a href="$2">$2</a>');

        out = out.replace(/\u0001C(\d+)\u0001/g, (m, i) => '<span style="font-family:\'JetBrains Mono\'; color:' + delegateItem.codeColor + '">' + escHtml(codes[+i]) + "</span>");
        out = out.replace(/\u0001L(\d+)\u0001/g, (m, i) => '<a href="' + escHtml(links[+i][1]) + '">' + escHtml(links[+i][0]) + "</a>");

        return out;
    }

    function tableCells(line) {
        var s = line.trim();
        if (s.startsWith("|"))
            s = s.substring(1);
        if (s.endsWith("|") && !s.endsWith("\\|"))
            s = s.substring(0, s.length - 1);
        var cells = [];
        var cur = "";
        for (var i = 0; i < s.length; i++) {
            var ch = s[i];
            if (ch === "\\" && s[i + 1] === "|") {
                cur += "|";
                i++;
                continue;
            }
            if (ch === "|") {
                cells.push(cur.trim());
                cur = "";
                continue;
            }
            cur += ch;
        }
        cells.push(cur.trim());
        return cells;
    }

    function isTableSeparator(line) {
        return line.indexOf("|") !== -1 && /^[ \t|:-]+$/.test(line) && line.indexOf("-") !== -1;
    }

    function tableAligns(line) {
        return tableCells(line).map(c => {
            var left = c.startsWith(":");
            var right = c.endsWith(":");
            if (left && right)
                return "center";
            if (right)
                return "right";
            return "left";
        });
    }

    function buildTableHtml(header, aligns, rows) {
        var cols = header.length;
        var html = '<table border="1" cellspacing="0" cellpadding="6">';
        html += "<tr>";
        for (var h = 0; h < cols; h++)
            html += '<th align="' + (aligns[h] || "left") + '"><b>' + inlineMd(header[h] || "") + "</b></th>";
        html += "</tr>";
        for (var r = 0; r < rows.length; r++) {
            html += "<tr>";
            for (var c = 0; c < cols; c++)
                html += '<td align="' + (aligns[c] || "left") + '">' + inlineMd(rows[r][c] || "") + "</td>";
            html += "</tr>";
        }
        return html + "</table>";
    }

    function listItemHtml(line, body) {
        var indent = Math.floor(line.match(/^[ \t]*/)[0].replace(/\t/g, "  ").length / 2);
        var pad = new Array(indent + 1).join("&nbsp;&nbsp;");
        var task = body.match(/^\[([ xX])\][ \t]+(.*)$/);
        if (task)
            body = (task[1].trim() === "" ? "☐ " : "☑ ") + task[2];
        return "<li>" + pad + inlineMd(body) + "</li>";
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
                var aligns = tableAligns(lines[i + 1]);
                i += 2;
                var rows = [];
                while (i < lines.length && lines[i].indexOf("|") !== -1 && lines[i].trim() !== "") {
                    rows.push(tableCells(lines[i]));
                    i++;
                }
                out.push(buildTableHtml(header, aligns, rows));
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
                    items.push(listItemHtml(lines[i], lines[i].replace(/^[ \t]*[-*+][ \t]+/, "")));
                    i++;
                }
                out.push("<ul>" + items.join("") + "</ul>");
                continue;
            }

            var ordered = line.match(/^[ \t]*(\d+)\.[ \t]+/);
            if (ordered) {
                var oitems = [];
                var start = parseInt(ordered[1], 10) || 1;
                while (i < lines.length && /^[ \t]*\d+\.[ \t]+/.test(lines[i])) {
                    oitems.push(listItemHtml(lines[i], lines[i].replace(/^[ \t]*\d+\.[ \t]+/, "")));
                    i++;
                }
                out.push('<ol start="' + start + '">' + oitems.join("") + "</ol>");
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
    visible: delegateItem.hasTools || ((!delegateItem.isFinished && AiEngine.isThinking)
        ? false
        : (delegateItem.text !== "" || delegateItem.thoughtText !== ""))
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
        color: delegateItem.isUser ? Colours.palette.primary : Colours.tPalette.surfaceContainer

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

            // Tool execution cards (native agent loop and Hermes)
            Column {
                id: toolsCard
                visible: delegateItem.hasTools
                width: Math.min(implicitWidth, bubbleRect.maxBubbleWidth - Tokens.padding.medium * 2)
                spacing: 4

                Row {
                    id: toolsHeader
                    spacing: Tokens.spacing.small

                    MaterialIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "handyman"
                        color: Colours.palette.m3primary
                        fontStyle: Tokens.font.icon.small
                    }

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: delegateItem.toolCalls.length === 1
                            ? qsTr("1 tool call")
                            : qsTr("%1 tool calls").arg(delegateItem.toolCalls.length)
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.label.small
                    }

                    MaterialIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "expand_more"
                        color: Colours.palette.m3onSurfaceVariant
                        fontStyle: Tokens.font.icon.small
                        rotation: delegateItem.toolsExpanded ? 180 : 0
                        Behavior on rotation { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
                    }
                }

                MouseArea {
                    anchors.fill: toolsHeader
                    cursorShape: Qt.PointingHandCursor
                    onClicked: delegateItem.toolsExpanded = !delegateItem.toolsExpanded
                }

                Repeater {
                    model: delegateItem.toolsExpanded ? delegateItem.toolCalls : []

                    delegate: Column {
                        id: toolRow
                        required property var modelData
                        width: toolsCard.width
                        spacing: 1

                        Row {
                            spacing: Tokens.spacing.small

                            MaterialIcon {
                                anchors.verticalCenter: parent.verticalCenter
                                text: toolRow.modelData.status === "error"
                                    ? "error"
                                    : (toolRow.modelData.status === "running" ? "autorenew" : "check_circle")
                                color: toolRow.modelData.status === "error"
                                    ? Colours.palette.m3error
                                    : (toolRow.modelData.status === "running"
                                        ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant)
                                fontStyle: Tokens.font.icon.small
                            }

                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: toolRow.modelData.name || "tool"
                                color: Colours.palette.m3onSurface
                                font: Tokens.font.label.small
                            }

                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: delegateItem.formatMs(toolRow.modelData.durationMs) !== ""
                                text: delegateItem.formatMs(toolRow.modelData.durationMs)
                                color: Colours.palette.m3onSurfaceVariant
                                font: Tokens.font.label.small
                            }
                        }

                        StyledText {
                            width: parent.width
                            visible: text !== ""
                            text: delegateItem.toolMeta(toolRow.modelData)
                            color: toolRow.modelData.status === "error"
                                ? Colours.palette.m3error : Colours.palette.m3onSurfaceVariant
                            font: Tokens.font.mono.small
                            wrapMode: Text.WrapAnywhere
                            maximumLineCount: toolRow.modelData.status === "error" ? 6 : 3
                            elide: Text.ElideRight
                        }
                    }
                }
            }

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
                        color: Colours.palette.onSurfaceVariant
                        font: Tokens.font.body.small
                    }

                    MaterialIcon {
                        id: thoughtArrow
                        text: "expand_more"
                        color: Colours.palette.onSurfaceVariant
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

                    property string fullThought: LatexFormatter.formatMarkdownWithLatex(bubbleLayout.delegateThought)
                    property bool cursorVisible: true

                    Timer {
                        running: !delegateItem.isFinished
                        repeat: true
                        interval: 400
                        onTriggered: thoughtContent.cursorVisible = !thoughtContent.cursorVisible
                    }

                    text: delegateItem.isFinished ? fullThought : fullThought + (cursorVisible ? "▌" : "")
                    color: Colours.palette.onSurfaceVariant
                    font: Tokens.font.body.small
                    wrapMode: Text.Wrap
                    readOnly: true
                    selectByMouse: true
                    selectionColor: Colours.palette.primary
                    selectedTextColor: Colours.palette.onPrimary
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
                textFormat: Text.RichText
                width: Math.min(implicitWidth, bubbleRect.maxBubbleWidth - Tokens.padding.medium * 2)

                property string fullText: LatexFormatter.formatMarkdownWithLatex(delegateItem.text !== undefined ? delegateItem.text : "")
                property bool cursorVisible: true

                Timer {
                    running: !delegateItem.isFinished
                    repeat: true
                    interval: 400
                    onTriggered: messageText.cursorVisible = !messageText.cursorVisible
                }

                text: delegateItem.isFinished ? fullText : fullText + (cursorVisible ? "▌" : "")
                color: delegateItem.isUser ? Colours.palette.onPrimary : Colours.palette.onSurface
                font: Tokens.font.body.small
                wrapMode: Text.Wrap
                readOnly: true
                selectByMouse: true
                selectionColor: Colours.palette.primary
                selectedTextColor: Colours.palette.onPrimary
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
