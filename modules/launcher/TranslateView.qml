pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.modules.launcher.services

// Translation mini-app. The launcher displays this view when the
// `/translate` action is selected or text is typed after it; the search bar
// remains the input field and results update as it changes.
Item {
    id: root

    required property var screenState
    required property SearchBar search

    readonly property string prefix: `${GlobalConfig.launcher.actionPrefix}translate`
    readonly property string query: search.text.startsWith(`${prefix} `) ? search.text.slice(prefix.length + 1) : ""
    readonly property string sourceLabel: {
        if (Translator.source !== "auto")
            return Translator.languageName(Translator.source);
        if (Translator.detected !== "")
            return Translator.languageName(Translator.detected);
        return Tr.tr("Detect language");
    }
    readonly property bool pickerOpen: picker !== ""
    readonly property string pickerSelected: picker === "source" ? Translator.source : Translator.target
    readonly property var pickerResults: {
        const q = pickerQuery.trim().toLowerCase();
        const matches = Translator.languages.filter(lang => {
            if (picker === "target" && lang.code === "auto")
                return false;
            return q === "" || lang.name.toLowerCase().includes(q);
        });
        const auto = matches.filter(lang => lang.code === "auto");
        const rest = matches.filter(lang => lang.code !== "auto").sort((a, b) => a.name < b.name ? -1 : a.name > b.name ? 1 : 0);
        return auto.concat(rest);
    }

    property string picker: ""
    property string pickerQuery: ""

    function copyResult(): void {
        if (!Translator.output)
            return;
        Quickshell.clipboardText = Translator.output;
        Toaster.toast(Tr.tr("Copied to clipboard"), Translator.output, "translate");
        root.screenState.launcher = false;
    }

    // Keep the launcher's list navigation handlers harmless while this view is open.
    function incrementCurrentIndex(): void {}
    function decrementCurrentIndex(): void {}

    function togglePicker(which: string): void {
        if (picker === which) {
            closePicker();
            return;
        }
        picker = which;
        pickerQuery = "";
        Qt.callLater(() => {
            pickerFlick.contentY = 0;
            pickerSearch.forceActiveFocus();
        });
    }

    function closePicker(): void {
        picker = "";
        pickerQuery = "";
        search.forceActiveFocus();
    }

    function selectLanguage(code: string): void {
        if (picker === "source")
            Translator.source = code;
        else if (picker === "target")
            Translator.target = code;
        closePicker();
    }

    implicitWidth: Tokens.sizes.launcher.itemWidth * 1.4
    implicitHeight: layout.implicitHeight

    onQueryChanged: Translator.input = root.query.trim()
    onPickerQueryChanged: pickerFlick.contentY = 0

    Component.onCompleted: {
        Translator.input = root.query.trim();
        search.forceActiveFocus();
    }

    Connections {
        function onActiveFocusChanged(): void {
            if (root.search.activeFocus && root.pickerOpen) {
                root.picker = "";
                root.pickerQuery = "";
            }
        }

        target: root.search
    }

    ColumnLayout {
        id: layout

        anchors.left: parent.left
        anchors.right: parent.right

        spacing: Tokens.spacing.medium

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            LangSelector {
                label: root.sourceLabel
                expanded: root.picker === "source"
                onClicked: root.togglePicker("source")
            }

            IconButton {
                icon: "swap_horiz"
                type: IconButton.Text
                onClicked: Translator.swap()
                Layout.alignment: Qt.AlignVCenter
            }

            LangSelector {
                label: Translator.languageName(Translator.target)
                expanded: root.picker === "target"
                onClicked: root.togglePicker("target")
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 220

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.IBeamCursor
                    onClicked: root.search.forceActiveFocus()
                }

                StyledText {
                    anchors.fill: parent
                    anchors.margins: Tokens.padding.large
                    text: root.query !== "" ? root.query : Tr.tr("Enter text")
                    color: root.query !== "" ? Colours.palette.m3onSurface : Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.headline.small
                    wrapMode: Text.Wrap
                    elide: Text.ElideRight
                    verticalAlignment: Text.AlignTop
                    clip: true
                }
            }

            StyledRect {
                Layout.fillWidth: true
                Layout.preferredHeight: 220
                radius: Tokens.rounding.large
                color: Colours.palette.m3surfaceContainerHigh
                clip: true

                StyledText {
                    anchors.fill: parent
                    anchors.margins: Tokens.padding.large
                    anchors.rightMargin: Tokens.padding.extraLarge * 2
                    text: {
                        if (Translator.error !== "")
                            return Translator.error;
                        if (Translator.loading)
                            return Tr.tr("Translating...");
                        if (Translator.output !== "")
                            return Translator.output;
                        return Tr.tr("Translation");
                    }
                    color: Translator.error !== "" ? Colours.palette.m3error : (Translator.output !== "" && !Translator.loading ? Colours.palette.m3onSurface : Colours.palette.m3onSurfaceVariant)
                    font: Tokens.font.headline.small
                    wrapMode: Text.Wrap
                    elide: Text.ElideRight
                    verticalAlignment: Text.AlignTop
                    clip: true
                }

                IconButton {
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.margins: Tokens.padding.small
                    icon: "content_copy"
                    type: IconButton.Text
                    visible: Translator.output !== "" && !Translator.loading
                    onClicked: root.copyResult()
                }
            }
        }
    }

    StyledRect {
        id: pickerPopup

        anchors.top: layout.top
        anchors.topMargin: 56
        x: root.picker === "source" ? 0 : root.width - width
        z: 10
        visible: root.pickerOpen
        width: Math.min(root.width, 600)
        height: Math.max(0, root.height - 56)
        radius: Tokens.rounding.large
        color: Colours.palette.m3surfaceContainerHigh
        border.width: 1
        border.color: Qt.alpha(Colours.palette.m3outline, 0.35)
        clip: true

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Tokens.padding.small
            spacing: Tokens.spacing.small

            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.small

                StyledRect {
                    Layout.fillWidth: true
                    implicitHeight: 42
                    radius: Tokens.rounding.medium
                    color: "transparent"
                    border.width: pickerSearch.activeFocus ? 2 : 1
                    border.color: pickerSearch.activeFocus ? Colours.palette.m3primary : Qt.alpha(Colours.palette.m3outline, 0.6)

                    StateLayer {
                        anchors.fill: parent
                        radius: parent.radius
                        cursorShape: Qt.IBeamCursor
                        disabled: pickerSearch.activeFocus
                        onClicked: pickerSearch.forceActiveFocus()
                    }

                    StyledText {
                        anchors.left: parent.left
                        anchors.right: pickerSearchIcon.left
                        anchors.leftMargin: Tokens.padding.medium
                        anchors.rightMargin: Tokens.spacing.small
                        anchors.verticalCenter: parent.verticalCenter
                        visible: pickerSearch.text === ""
                        text: root.picker === "source" ? Tr.tr("Translate from") : Tr.tr("Translate into")
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.body.medium
                        elide: Text.ElideRight
                    }

                    TextFieldBase {
                        id: pickerSearch

                        anchors.left: parent.left
                        anchors.right: pickerSearchIcon.left
                        anchors.leftMargin: Tokens.padding.medium
                        anchors.rightMargin: Tokens.spacing.small
                        anchors.verticalCenter: parent.verticalCenter
                        font: Tokens.font.body.medium
                        color: Colours.palette.m3onSurface
                        onTextEdited: root.pickerQuery = text
                        Keys.onEscapePressed: root.closePicker()
                        onAccepted: {
                            if (root.pickerResults.length > 0)
                                root.selectLanguage(root.pickerResults[0].code);
                        }
                    }

                    MaterialIcon {
                        id: pickerSearchIcon

                        anchors.right: parent.right
                        anchors.rightMargin: Tokens.padding.medium
                        anchors.verticalCenter: parent.verticalCenter
                        text: "search"
                        color: Colours.palette.m3onSurfaceVariant
                        fontStyle: Tokens.font.icon.builders.medium.scale(0.9).build()
                    }
                }

                IconButton {
                    icon: "close"
                    type: IconButton.Text
                    onClicked: root.closePicker()
                    Layout.alignment: Qt.AlignVCenter
                }
            }

            Flickable {
                id: pickerFlick

                Layout.fillWidth: true
                Layout.fillHeight: true
                contentWidth: width
                contentHeight: Math.max(pickerGrid.implicitHeight, height)
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                interactive: contentHeight > height

                ScrollBar.vertical: StyledScrollBar {
                    flickable: pickerFlick
                    policy: ScrollBar.AsNeeded
                }

                GridLayout {
                    id: pickerGrid

                    columns: 3
                    rows: Math.ceil(root.pickerResults.length / 3)
                    flow: GridLayout.TopToBottom
                    columnSpacing: Tokens.spacing.small
                    rowSpacing: 2
                    width: pickerFlick.width

                    Repeater {
                        model: root.pickerResults

                        Item {
                            id: langItem

                            required property var modelData

                            readonly property bool current: modelData.code === root.pickerSelected

                            Layout.fillWidth: true
                            Layout.preferredWidth: Math.max(0, (pickerGrid.width - Tokens.spacing.small * 2) / 3)
                            Layout.preferredHeight: 34

                            StateLayer {
                                anchors.fill: parent
                                radius: Tokens.rounding.small
                                onClicked: root.selectLanguage(langItem.modelData.code)
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: Tokens.padding.small
                                anchors.rightMargin: Tokens.padding.small
                                spacing: Tokens.spacing.small

                                MaterialIcon {
                                    opacity: langItem.current ? 1 : 0
                                    text: "check"
                                    color: Colours.palette.m3primary
                                    fontStyle: Tokens.font.icon.small
                                    Layout.alignment: Qt.AlignVCenter
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    text: langItem.modelData.name
                                    color: langItem.current ? Colours.palette.m3primary : Colours.palette.m3onSurface
                                    font: Tokens.font.body.medium
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }
                }
            }

            StyledText {
                Layout.fillWidth: true
                visible: root.pickerResults.length === 0
                text: Tr.tr("No languages found")
                color: Colours.palette.m3onSurfaceVariant
                font: Tokens.font.body.medium
                horizontalAlignment: Text.AlignHCenter
            }
        }
    }

    component LangSelector: StyledRect {
        id: selector

        property string label
        property bool expanded

        signal clicked

        Layout.fillWidth: true
        implicitHeight: 48
        radius: Tokens.rounding.medium
        color: Colours.tPalette.m3surfaceContainer
        border.width: selector.expanded ? 2 : 1
        border.color: selector.expanded ? Colours.palette.m3primary : Qt.alpha(Colours.palette.m3outline, 0.5)

        StateLayer {
            anchors.fill: parent
            radius: selector.radius
            onClicked: selector.clicked()
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Tokens.padding.large
            anchors.rightMargin: Tokens.padding.small
            spacing: Tokens.spacing.extraSmall

            StyledText {
                Layout.fillWidth: true
                text: selector.label
                font: Tokens.font.body.medium
                elide: Text.ElideRight
            }

            MaterialIcon {
                text: "arrow_drop_down"
                color: Colours.palette.m3onSurfaceVariant
                fontStyle: Tokens.font.icon.medium
                Layout.alignment: Qt.AlignVCenter
            }
        }
    }
}
