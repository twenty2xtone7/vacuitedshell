pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

Item {
    id: root

    property string renamingId: ""
    property string renamingTitle: ""

    Timer {
        id: searchDebounce

        interval: 120
        repeat: false
        onTriggered: AiEngine.syncHistoryModel()
    }

    function beginRename(id, title) {
        root.renamingId = id;
        root.renamingTitle = title;
        renameInput.text = title;
        renameOverlay.visible = true;
        Qt.callLater(() => renameInput.forceActiveFocus());
    }

    function commitRename() {
        if (root.renamingId !== "" && renameInput.text.trim() !== "")
            AiEngine.renameChat(root.renamingId, renameInput.text);
        renameOverlay.visible = false;
        root.renamingId = "";
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: Tokens.spacing.small

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            StyledRect {
                Layout.fillWidth: true
                implicitHeight: 38
                radius: Tokens.rounding.full
                color: Colours.tPalette.m3surfaceContainerHigh

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Tokens.padding.medium
                    anchors.rightMargin: Tokens.padding.medium
                    spacing: Tokens.spacing.small

                    MaterialIcon {
                        text: "search"
                        color: Colours.palette.m3onSurfaceVariant
                        fontStyle: Tokens.font.icon.small
                    }

                    TextFieldBase {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        verticalAlignment: TextInput.AlignVCenter
                        placeholderText: qsTr("Search chats…")
                        text: AiEngine.sessionSearch
                        onTextChanged: {
                            AiEngine.sessionSearch = text;
                            searchDebounce.restart();
                        }
                    }
                }
            }

            StyledRect {
                implicitWidth: archiveLabel.implicitWidth + Tokens.padding.large * 2
                implicitHeight: 38
                radius: 19
                color: AiEngine.showArchived
                    ? Colours.palette.m3secondaryContainer
                    : Colours.tPalette.m3surfaceContainerHigh

                Behavior on color { CAnim {} }

                StateLayer {
                    radius: 19
                    color: AiEngine.showArchived ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
                    onClicked: AiEngine.toggleShowArchived()
                }

                RowLayout {
                    id: archiveLabel
                    anchors.centerIn: parent
                    spacing: 4

                    MaterialIcon {
                        text: "archive"
                        fontStyle: Tokens.font.icon.small
                        color: AiEngine.showArchived
                            ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant
                    }

                    StyledText {
                        text: qsTr("Archived")
                        font: Tokens.font.label.small
                        color: AiEngine.showArchived
                            ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant
                    }
                }
            }
        }

        GridView {
            id: historyGrid
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true

            cellWidth: width / 2
            cellHeight: 96
            model: AiEngine.historySessionsModel

            delegate: Item {
                id: gridDelegate
                required property var model
                readonly property string chatId: model && model.id ? String(model.id) : ""
                readonly property string chatTitle: model && model.title ? String(model.title) : ""
                readonly property string chatPreview: model && model.preview ? String(model.preview) : ""
                readonly property string chatUpdated: model && model.updated ? String(model.updated) : ""
                readonly property string chatIcon: model && model.providerIcon ? String(model.providerIcon) : "chat"
                readonly property bool chatArchived: model && model.archived === true

                width: historyGrid.cellWidth
                height: historyGrid.cellHeight

                StyledRect {
                    anchors.fill: parent
                    anchors.margins: Tokens.spacing.small
                    radius: Tokens.rounding.medium
                    color: Colours.tPalette.m3surfaceContainerHigh

                    StateLayer {
                        radius: Tokens.rounding.medium
                        onClicked: AiEngine.loadChat(gridDelegate.chatId)
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: Tokens.padding.small
                        spacing: Tokens.spacing.medium

                        StyledRect {
                            Layout.preferredWidth: 32
                            Layout.preferredHeight: 32
                            radius: 16
                            color: Colours.tPalette.m3surfaceContainerHighest

                            MaterialIcon {
                                anchors.centerIn: parent
                                text: gridDelegate.chatArchived ? "archive" : gridDelegate.chatIcon
                                color: Colours.palette.m3onSurfaceVariant
                                fontStyle: Tokens.font.icon.small
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            StyledText {
                                Layout.fillWidth: true
                                text: gridDelegate.chatTitle ? gridDelegate.chatTitle : qsTr("New Chat")
                                color: Colours.palette.m3onSurface
                                font: Tokens.font.label.small
                                elide: Text.ElideRight
                            }

                            StyledText {
                                Layout.fillWidth: true
                                visible: gridDelegate.chatPreview !== ""
                                text: gridDelegate.chatPreview
                                color: Colours.palette.m3onSurfaceVariant
                                font: Tokens.font.body.small
                                elide: Text.ElideRight
                                maximumLineCount: 1
                            }

                            StyledText {
                                Layout.fillWidth: true
                                visible: gridDelegate.chatUpdated !== ""
                                text: gridDelegate.chatUpdated
                                color: Colours.palette.m3onSurfaceVariant
                                font: Tokens.font.label.small
                                elide: Text.ElideRight
                            }
                        }

                        ColumnLayout {
                            Layout.alignment: Qt.AlignTop | Qt.AlignRight
                            spacing: 2

                            Item {
                                implicitWidth: 24
                                implicitHeight: 24

                                StyledRect {
                                    anchors.fill: parent
                                    radius: 12
                                    color: Colours.palette.m3onSurfaceVariant
                                    opacity: editMouse.containsMouse ? 0.12 : 0.0
                                    Behavior on opacity { NumberAnimation { duration: 150 } }
                                }

                                MaterialIcon {
                                    anchors.centerIn: parent
                                    text: "edit"
                                    fontStyle: Tokens.font.icon.small
                                    color: Colours.palette.m3onSurfaceVariant
                                }

                                MouseArea {
                                    id: editMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.beginRename(gridDelegate.chatId, gridDelegate.chatTitle)
                                }
                            }

                            Item {
                                implicitWidth: 24
                                implicitHeight: 24

                                StyledRect {
                                    anchors.fill: parent
                                    radius: 12
                                    color: Colours.palette.m3onSurfaceVariant
                                    opacity: archiveMouse.containsMouse ? 0.12 : 0.0
                                    Behavior on opacity { NumberAnimation { duration: 150 } }
                                }

                                MaterialIcon {
                                    anchors.centerIn: parent
                                    text: gridDelegate.chatArchived ? "unarchive" : "archive"
                                    fontStyle: Tokens.font.icon.small
                                    color: Colours.palette.m3onSurfaceVariant
                                }

                                MouseArea {
                                    id: archiveMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: AiEngine.archiveChat(gridDelegate.chatId, !gridDelegate.chatArchived)
                                }
                            }
                        }
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true

            StyledRect {
                implicitWidth: clearAllLabel.implicitWidth + Tokens.padding.large * 2
                implicitHeight: 32
                radius: 16
                color: Colours.palette.m3errorContainer

                StateLayer {
                    radius: 16
                    onClicked: AiEngine.clearAllHistory()
                }

                RowLayout {
                    id: clearAllLabel
                    anchors.centerIn: parent
                    spacing: Tokens.spacing.small

                    MaterialIcon {
                        text: "delete"
                        color: Colours.palette.m3onErrorContainer
                        fontStyle: Tokens.font.icon.small
                    }

                    StyledText {
                        text: qsTr("Clear All")
                        color: Colours.palette.m3onErrorContainer
                        font: Tokens.font.body.small
                    }
                }
            }

            Item { Layout.fillWidth: true }

            StyledRect {
                implicitWidth: newChatLabel.implicitWidth + Tokens.padding.large * 2
                implicitHeight: 32
                radius: 16
                color: Colours.palette.m3primaryContainer

                StateLayer {
                    radius: 16
                    onClicked: AiEngine.createNewChat()
                }

                RowLayout {
                    id: newChatLabel
                    anchors.centerIn: parent
                    spacing: Tokens.spacing.small

                    MaterialIcon {
                        text: "add"
                        color: Colours.palette.m3onPrimaryContainer
                        fontStyle: Tokens.font.icon.small
                    }

                    StyledText {
                        text: qsTr("New Chat")
                        color: Colours.palette.m3onPrimaryContainer
                        font: Tokens.font.body.small
                    }
                }
            }
        }
    }

    // Rename overlay
    StyledRect {
        id: renameOverlay
        anchors.fill: parent
        visible: false
        radius: Tokens.rounding.large
        color: Qt.rgba(0, 0, 0, 0.55)

        MouseArea {
            anchors.fill: parent
            onClicked: renameOverlay.visible = false
        }

        StyledRect {
            anchors.centerIn: parent
            width: Math.min(parent.width - Tokens.padding.large * 4, 360)
            implicitHeight: renameColumn.implicitHeight + Tokens.padding.large * 2
            radius: Tokens.rounding.large
            color: Colours.tPalette.m3surfaceContainerHigh

            ColumnLayout {
                id: renameColumn
                anchors.fill: parent
                anchors.margins: Tokens.padding.large
                spacing: Tokens.spacing.small

                StyledText {
                    text: qsTr("Rename chat")
                    font: Tokens.font.title.small
                    color: Colours.palette.m3onSurface
                }

                StyledRect {
                    Layout.fillWidth: true
                    implicitHeight: 40
                    radius: Tokens.rounding.small
                    color: Colours.layer(Colours.palette.m3surfaceVariant, 2)

                    TextFieldBase {
                        id: renameInput
                        anchors.fill: parent
                        anchors.leftMargin: Tokens.padding.medium
                        anchors.rightMargin: Tokens.padding.medium
                        verticalAlignment: TextInput.AlignVCenter
                        placeholderText: qsTr("Chat name")
                        onAccepted: root.commitRename()
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.small

                    Item { Layout.fillWidth: true }

                    StyledRect {
                        implicitWidth: cancelLabel.implicitWidth + Tokens.padding.large * 2
                        implicitHeight: 32
                        radius: 16
                        color: Colours.tPalette.m3surfaceContainer

                        StateLayer {
                            radius: 16
                            onClicked: renameOverlay.visible = false
                        }

                        StyledText {
                            id: cancelLabel
                            anchors.centerIn: parent
                            text: qsTr("Cancel")
                            color: Colours.palette.m3onSurfaceVariant
                            font: Tokens.font.label.small
                        }
                    }

                    StyledRect {
                        implicitWidth: saveLabel.implicitWidth + Tokens.padding.large * 2
                        implicitHeight: 32
                        radius: 16
                        color: Colours.palette.m3primary

                        StateLayer {
                            radius: 16
                            onClicked: root.commitRename()
                        }

                        StyledText {
                            id: saveLabel
                            anchors.centerIn: parent
                            text: qsTr("Save")
                            color: Colours.palette.m3onPrimary
                            font: Tokens.font.label.small
                        }
                    }
                }
            }
        }
    }
}
