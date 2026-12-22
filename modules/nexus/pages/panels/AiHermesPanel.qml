pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

PageBase {
    id: root

    title: qsTr("Hermes")
    isSubPage: true

    property string notice: ""
    property string draftMcpName: ""
    property string draftMcpCommand: ""
    property string draftMcpArgs: ""
    property string draftMcpUrl: ""
    property string draftTaskPrompt: ""
    property string draftSkillId: ""

    function refreshAll(): void {
        root.notice = "";
        AiEngine.refreshHermesSkills();
        AiEngine.refreshHermesMcp();
        AiEngine.refreshHermesMemory();
        AiEngine.refreshHermesModels();
        AiEngine.refreshHermesTasks();
    }

    function report(msg, what): void {
        if (msg && msg.ok === false)
            root.notice = what + ": " + (msg.error || qsTr("failed"));
    }

    Component.onCompleted: refreshAll()

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        SectionHeader {
            first: true
            text: qsTr("Model")
        }

        RowButton {
            first: true
            icon: "refresh"
            text: qsTr("Reload Hermes configuration")
            subtext: qsTr("%1 model(s), %2 server(s), %3 skill(s)")
                .arg(AiEngine.hermesModels.reduce((n, p) => n + (p.models ? p.models.length : 0), 0))
                .arg(AiEngine.hermesMcpServers.length)
                .arg(AiEngine.hermesSkills.length)
            onClicked: root.refreshAll()
        }

        TextFieldRow {
            last: true
            label: qsTr("Default model")
            subtext: qsTr("Applied with hermes config set model.default")
            value: AiEngine.hermesModelInfo.model || ""
            placeholderText: "provider/model"
            onEditingFinished: value => {
                if (value.trim() === "" || value === AiEngine.hermesModelInfo.model)
                    return;
                AiEngine.hermesSetDefaultModel(value.trim(), msg => root.report(msg, qsTr("Model")));
            }
        }

        StyledText {
            Layout.fillWidth: true
            visible: root.notice !== ""
            text: root.notice
            color: Colours.palette.error
            font: Tokens.font.label.small
            wrapMode: Text.Wrap
        }

        // --- Skills ---
        SectionHeader {
            text: qsTr("Skills")
        }

        Repeater {
            model: AiEngine.hermesSkills

            delegate: ConnectedRect {
                id: skillRow
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: skillLayout.implicitHeight + Tokens.padding.medium * 2

                RowLayout {
                    id: skillLayout
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.margins: Tokens.padding.largeIncreased
                    spacing: Tokens.spacing.medium

                    MaterialIcon {
                        text: "auto_awesome"
                        color: Colours.palette.onSurfaceVariant
                        fontStyle: Tokens.font.icon.medium
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0

                        StyledText {
                            Layout.fillWidth: true
                            text: skillRow.modelData.name
                            font: Tokens.font.body.small
                            elide: Text.ElideRight
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: [skillRow.modelData.category, skillRow.modelData.source]
                                .filter(part => part !== "").join(" · ")
                            visible: text !== ""
                            color: Colours.palette.outline
                            font: Tokens.font.label.small
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: skillRow.modelData.description
                            visible: text !== ""
                            color: Colours.palette.outline
                            font: Tokens.font.label.small
                            maximumLineCount: 2
                            elide: Text.ElideRight
                            wrapMode: Text.Wrap
                        }
                    }

                    IconButton {
                        icon: skillRow.modelData.enabled ? "toggle_on" : "toggle_off"
                        type: IconButton.Text
                        onClicked: AiEngine.hermesAdmin("skills.set_enabled", {
                            "name": skillRow.modelData.name,
                            "enabled": !skillRow.modelData.enabled
                        }, msg => {
                            root.report(msg, qsTr("Skills"));
                            AiEngine.refreshHermesSkills();
                        })
                    }

                    IconButton {
                        icon: "delete"
                        type: IconButton.Text
                        onClicked: AiEngine.hermesAdmin("skills.delete", {
                            "path": skillRow.modelData.path,
                            "name": skillRow.modelData.name
                        }, msg => {
                            root.report(msg, qsTr("Skills"));
                            AiEngine.refreshHermesSkills();
                        })
                    }
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            StyledTextField {
                Layout.fillWidth: true
                placeholderText: qsTr("Install a skill by identifier or SKILL.md URL")
                text: root.draftSkillId
                onTextChanged: root.draftSkillId = text
            }

            RowButton {
                first: true
                last: true
                icon: "download"
                text: qsTr("Install skill")
                subtext: qsTr("Runs hermes skills install --yes; trust prompts stay in the CLI")
                onClicked: {
                    if (root.draftSkillId.trim() === "")
                        return;
                    AiEngine.hermesAdmin("skills.install", { "identifier": root.draftSkillId.trim() }, msg => {
                        root.report(msg, qsTr("Skills"));
                        if (msg && msg.ok)
                            root.draftSkillId = "";
                        AiEngine.refreshHermesSkills();
                    });
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            visible: AiEngine.hermesSkills.length === 0
            text: qsTr("No skills installed.")
            color: Colours.palette.outline
            font: Tokens.font.label.small
            leftPadding: Tokens.padding.small
        }

        // --- MCP servers ---
        SectionHeader {
            text: qsTr("MCP servers")
        }

        Repeater {
            model: AiEngine.hermesMcpServers

            delegate: RowLayout {
                id: mcpRow
                required property var modelData
                Layout.fillWidth: true
                spacing: Tokens.spacing.small

                ToggleRow {
                    Layout.fillWidth: true
                    text: mcpRow.modelData.name
                    subtext: (mcpRow.modelData.url
                        ? mcpRow.modelData.url
                        : (mcpRow.modelData.command + " " + (mcpRow.modelData.args || []).join(" ")).trim())
                        + " · " + (mcpRow.modelData.tools || "all")
                    checked: mcpRow.modelData.enabled
                    onToggled: {
                        AiEngine.hermesAdmin("mcp.toggle", {
                            "name": mcpRow.modelData.name,
                            "enabled": checked
                        }, msg => {
                            root.report(msg, qsTr("MCP"));
                            AiEngine.refreshHermesMcp();
                        });
                    }
                }

                IconButton {
                    icon: "delete"
                    type: IconButton.Text
                    onClicked: AiEngine.hermesAdmin("mcp.remove", {
                        "name": mcpRow.modelData.name
                    }, msg => {
                        root.report(msg, qsTr("MCP"));
                        AiEngine.refreshHermesMcp();
                    })
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            StyledTextField {
                Layout.fillWidth: true
                placeholderText: qsTr("Server name")
                text: root.draftMcpName
                onTextChanged: root.draftMcpName = text
            }

            StyledTextField {
                Layout.fillWidth: true
                placeholderText: qsTr("Command (stdio) or URL (http)")
                text: root.draftMcpCommand
                onTextChanged: root.draftMcpCommand = text
            }

            StyledTextField {
                Layout.fillWidth: true
                placeholderText: qsTr("Arguments, space separated")
                text: root.draftMcpArgs
                onTextChanged: root.draftMcpArgs = text
            }

            RowButton {
                first: true
                last: true
                icon: "add"
                text: qsTr("Add MCP server")
                subtext: qsTr("Written to ~/.hermes/config.yaml without losing comments")
                onClicked: {
                    var raw = root.draftMcpCommand.trim();
                    var isUrl = raw.indexOf("http://") === 0 || raw.indexOf("https://") === 0;
                    var payload = {
                        "name": root.draftMcpName.trim(),
                        "command": isUrl ? "" : raw,
                        "url": isUrl ? raw : "",
                        "args": isUrl ? [] : root.draftMcpArgs.split(/\s+/).filter(s => s !== "")
                    };
                    if (!payload.name || !(payload.command || payload.url)) {
                        root.notice = qsTr("MCP: give a name and a command or URL.");
                        return;
                    }
                    AiEngine.hermesAdmin("mcp.add", payload, msg => {
                        root.report(msg, qsTr("MCP"));
                        if (msg && msg.ok) {
                            root.draftMcpName = "";
                            root.draftMcpCommand = "";
                            root.draftMcpArgs = "";
                        }
                        AiEngine.refreshHermesMcp();
                    });
                }
            }
        }

        // --- Memory ---
        SectionHeader {
            text: qsTr("Memory")
        }

        Repeater {
            model: AiEngine.hermesMemory

            delegate: ColumnLayout {
                id: memoryFile
                required property var modelData
                Layout.fillWidth: true
                spacing: 2

                StyledText {
                    Layout.fillWidth: true
                    Layout.leftMargin: Tokens.padding.small
                    text: memoryFile.modelData.file
                    color: Colours.palette.onSurfaceVariant
                    font: Tokens.font.label.medium
                }

                Repeater {
                    model: memoryFile.modelData.entries

                    delegate: ConnectedRect {
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: memoryLayout.implicitHeight + Tokens.padding.medium * 2

                        RowLayout {
                            id: memoryLayout
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.margins: Tokens.padding.largeIncreased
                            spacing: Tokens.spacing.medium

                            StyledText {
                                Layout.fillWidth: true
                                text: modelData.text
                                font: Tokens.font.body.small
                                wrapMode: Text.Wrap
                                maximumLineCount: 3
                                elide: Text.ElideRight
                            }

                            IconButton {
                                icon: "delete"
                                type: IconButton.Text
                                onClicked: AiEngine.hermesAdmin("memory.delete", {
                                    "file": memoryFile.modelData.file,
                                    "index": modelData.index
                                }, msg => {
                                    root.report(msg, qsTr("Memory"));
                                    AiEngine.refreshHermesMemory();
                                })
                            }
                        }
                    }
                }

                StyledTextField {
                    Layout.fillWidth: true
                    placeholderText: qsTr("New %1 entry").arg(memoryFile.modelData.file)
                    onAccepted: {
                        if (text.trim() === "")
                            return;
                        AiEngine.hermesAdmin("memory.add", {
                            "file": memoryFile.modelData.file,
                            "text": text
                        }, msg => {
                            root.report(msg, qsTr("Memory"));
                            AiEngine.refreshHermesMemory();
                        });
                        text = "";
                    }
                }
            }
        }

        // --- Background tasks ---
        SectionHeader {
            text: qsTr("Background tasks")
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            StyledTextField {
                Layout.fillWidth: true
                placeholderText: qsTr("Prompt to run headless with hermes -z")
                text: root.draftTaskPrompt
                onTextChanged: root.draftTaskPrompt = text
            }

            RowButton {
                first: true
                last: true
                icon: "play_arrow"
                text: qsTr("Start background task")
                subtext: qsTr("Runs detached; output is kept in ~/.local/state/caelestia/hermes-tasks")
                onClicked: {
                    if (root.draftTaskPrompt.trim() === "")
                        return;
                    AiEngine.hermesAdmin("tasks.start", {
                        "prompt": root.draftTaskPrompt,
                        "model": AiEngine.hermesModel
                    }, msg => {
                        root.report(msg, qsTr("Tasks"));
                        if (msg && msg.ok)
                            root.draftTaskPrompt = "";
                        AiEngine.refreshHermesTasks();
                    });
                }
            }
        }

        Repeater {
            model: AiEngine.hermesTasks

            delegate: ConnectedRect {
                id: taskRow
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: taskLayout.implicitHeight + Tokens.padding.medium * 2

                RowLayout {
                    id: taskLayout
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.margins: Tokens.padding.largeIncreased
                    spacing: Tokens.spacing.medium

                    MaterialIcon {
                        text: taskRow.modelData.running ? "autorenew" : "task_alt"
                        color: taskRow.modelData.running
                            ? Colours.palette.primary : Colours.palette.onSurfaceVariant
                        fontStyle: Tokens.font.icon.medium
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0

                        StyledText {
                            Layout.fillWidth: true
                            text: taskRow.modelData.prompt
                            font: Tokens.font.body.small
                            maximumLineCount: 2
                            elide: Text.ElideRight
                            wrapMode: Text.Wrap
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: taskRow.modelData.running
                                ? qsTr("Running")
                                : (taskRow.modelData.exitCode === -15
                                    ? qsTr("Stopped")
                                    : qsTr("Finished with exit code %1").arg(taskRow.modelData.exitCode === null ? "?" : taskRow.modelData.exitCode))
                            color: Colours.palette.outline
                            font: Tokens.font.label.small
                        }
                    }

                    IconButton {
                        icon: "stop"
                        type: IconButton.Text
                        visible: taskRow.modelData.running
                        onClicked: AiEngine.hermesAdmin("tasks.stop", { "id": taskRow.modelData.id }, msg => {
                            root.report(msg, qsTr("Tasks"));
                            AiEngine.refreshHermesTasks();
                        })
                    }

                    IconButton {
                        icon: "delete"
                        type: IconButton.Text
                        visible: !taskRow.modelData.running
                        onClicked: AiEngine.hermesAdmin("tasks.remove", { "id": taskRow.modelData.id }, msg => {
                            root.report(msg, qsTr("Tasks"));
                            AiEngine.refreshHermesTasks();
                        })
                    }
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            visible: AiEngine.hermesTasks.length === 0
            text: qsTr("No background tasks yet.")
            color: Colours.palette.outline
            font: Tokens.font.label.small
            leftPadding: Tokens.padding.small
        }
    }
}
