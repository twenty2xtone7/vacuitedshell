pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import qs.components
import qs.components.containers
import qs.components.controls
import qs.services
import qs.modules.launcher.items
import qs.modules.launcher.services

Item {
    id: root

    required property SearchBar search
    required property ScreenState screenState
    required property real maxHeight

    readonly property string searchQuery: {
        const prefix = `${GlobalConfig.launcher.actionPrefix}clipboard`;
        if (search.text.startsWith(`${prefix} `))
            return search.text.slice(prefix.length + 1);
        return "";
    }

    readonly property var filterDefs: [
        { id: "all", label: qsTr("All") },
        { id: "text", label: qsTr("Text") },
        { id: "images", label: qsTr("Images") },
        { id: "pinned", label: qsTr("Pinned") }
    ]

    property string activeFilter: "all"
    property string displayedFilter: activeFilter
    property bool _tabsReady: false
    property bool confirmClear: false
    property int currentIndex: listView.currentIndex

    readonly property int count: listView.count
    readonly property var currentItem: listView.currentItem
    readonly property var selectedData: {
        const vals = scriptModel.values;
        if (!vals || vals.length === 0)
            return null;
        const idx = Math.max(0, Math.min(listView.currentIndex, vals.length - 1));
        return vals[idx] ?? null;
    }

    readonly property int preferredTotalWidth: {
        const scr = (QsWindow.window as QsWindow)?.screen;
        const scrMax = scr ? Math.round(scr.width - Config.border.thickness * 2 - Tokens.padding.extraLarge * 4) : 920;
        return Math.round(Math.min(920, Math.max(640, scrMax)));
    }
    readonly property int preferredTotalHeight: Math.round(Math.min(root.maxHeight, 444))

    implicitWidth: preferredTotalWidth
    implicitHeight: preferredTotalHeight

    Behavior on displayedFilter {
        SequentialAnimation {
            ParallelAnimation {
                Anim {
                    target: listContainer
                    property: "opacity"
                    to: 0
                    duration: Tokens.anim.durations.small
                    easing: Tokens.anim.standardAccel
                }
                Anim {
                    target: listContainer
                    property: "scale"
                    to: 0.96
                    duration: Tokens.anim.durations.small
                    easing: Tokens.anim.standardAccel
                }
            }
            PropertyAction {}
            ScriptAction {
                script: {
                    listView.currentIndex = listView.count > 0 ? 0 : -1;
                    listView.positionViewAtBeginning();
                }
            }
            ParallelAnimation {
                Anim {
                    target: listContainer
                    property: "opacity"
                    to: 1
                    duration: Tokens.anim.durations.small
                    easing: Tokens.anim.standardDecel
                }
                Anim {
                    target: listContainer
                    property: "scale"
                    to: 1
                    duration: Tokens.anim.durations.small
                    easing: Tokens.anim.standardDecel
                }
            }
        }
    }

    function incrementCurrentIndex(): void {
        if (listView.count === 0)
            return;
        if (listView.currentIndex < listView.count - 1)
            listView.currentIndex++;
        else
            listView.currentIndex = 0;
    }

    function decrementCurrentIndex(): void {
        if (listView.count === 0)
            return;
        if (listView.currentIndex > 0)
            listView.currentIndex--;
        else
            listView.currentIndex = listView.count - 1;
    }

    function selectIndex(idx: int): void {
        if (idx >= 0 && idx < listView.count)
            listView.currentIndex = idx;
    }

    function setFilter(filterId: string): void {
        if (root.activeFilter === filterId)
            return;
        root.activeFilter = filterId;
        root.confirmClear = false;
    }

    function cycleFilter(delta: int): void {
        const ids = ["all", "text", "images", "pinned"];
        const cur = ids.indexOf(root.activeFilter);
        const next = (cur + delta + ids.length) % ids.length;
        setFilter(ids[next]);
    }

    function copyItem(item: var): void {
        if (!item)
            return;
        root.screenState.launcher = false;
        Clipboard.copyItem(item);
    }

    function copySelected(): void {
        copyItem(root.selectedData);
    }

    function pasteSelected(): void {
        if (!root.selectedData)
            return;
        const item = root.selectedData;
        root.screenState.launcher = false;
        Clipboard.pasteItem(item);
    }

    function deleteSelected(): void {
        if (!root.selectedData)
            return;
        const prevIdx = listView.currentIndex;
        if (Clipboard.deleteItem(root.selectedData)) {
            Qt.callLater(() => {
                if (listView.count > 0)
                    listView.currentIndex = Math.min(prevIdx, listView.count - 1);
            });
        }
    }

    function pinSelected(): void {
        if (!root.selectedData)
            return;
        Clipboard.togglePin(root.selectedData);
    }

    function openSelectedUrl(): void {
        const item = root.selectedData;
        if (!item || item.kind !== "url" || !item.urlInfo?.url)
            return;
        root.screenState.launcher = false;
        Clipboard.openUrl(item.urlInfo.url);
    }

    Component.onCompleted: {
        Clipboard.reload();
        Qt.callLater(() => root._tabsReady = true);
    }

    onVisibleChanged: {
        if (visible) {
            root.confirmClear = false;
            Clipboard.reload();
        }
    }

    onSearchQueryChanged: {
        listView.currentIndex = 0;
        listView.positionViewAtBeginning();
    }

    Timer {
        id: confirmResetTimer

        interval: 3000
        repeat: false
        onTriggered: root.confirmClear = false
    }

    // 2-column split pane: left list + bottom tabs (46%), right full-height preview (54%)
    RowLayout {
        anchors.fill: parent
        spacing: Tokens.spacing.large

        // Left column: virtualized fading list + bottom filter bar
        ColumnLayout {
            Layout.preferredWidth: Math.round((root.width - Tokens.spacing.large) * 0.46)
            Layout.fillWidth: false
            Layout.fillHeight: true
            spacing: Tokens.spacing.small

            // Left pane: virtualized list with soft vertical edge fades
            Item {
                id: listContainer

                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true

                VerticalFadeListView {
                    id: listView

                    anchors.fill: parent
                    fadeAmount: 0.12
                    spacing: Tokens.spacing.extraSmall
                    cacheBuffer: 180
                    clip: true

                    model: ScriptModel {
                        id: scriptModel

                        values: {
                            void Clipboard.revision;
                            return Clipboard.getItems(root.displayedFilter, root.searchQuery);
                        }
                        onValuesChanged: {
                            if (values.length === 0)
                                listView.currentIndex = -1;
                            else if (listView.currentIndex < 0)
                                listView.currentIndex = 0;
                            else if (listView.currentIndex >= values.length)
                                listView.currentIndex = values.length - 1;
                        }
                    }

                    preferredHighlightBegin: 0
                    preferredHighlightEnd: height
                    highlightRangeMode: ListView.ApplyRange

                    highlightFollowsCurrentItem: false
                    highlight: StyledRect {
                        visible: listView.currentItem !== null
                        radius: Tokens.rounding.large
                        color: Colours.palette.m3onSurface
                        opacity: 0.08

                        y: listView.currentItem?.y ?? 0
                        implicitWidth: listView.width
                        implicitHeight: listView.currentItem?.implicitHeight ?? 58

                        Behavior on y {
                            Anim {}
                        }
                    }

                    StyledScrollBar.vertical: StyledScrollBar {
                        flickable: listView
                    }

                    delegate: ClipItem {
                        controller: root
                    }
                }

                // Inline empty state
                ColumnLayout {
                    anchors.centerIn: parent
                    width: Math.min(parent.width - Tokens.padding.large * 2, 280)
                    visible: listView.count === 0
                    spacing: Tokens.spacing.small

                    MaterialIcon {
                        Layout.alignment: Qt.AlignHCenter
                        text: {
                            if (!Clipboard.available)
                                return "error_outline";
                            if (root.displayedFilter === "pinned")
                                return "keep";
                            if (root.displayedFilter === "images")
                                return "image";
                            if (root.searchQuery)
                                return "manage_search";
                            return "content_paste";
                        }
                        color: Colours.palette.m3onSurfaceVariant
                        fontStyle: Tokens.font.icon.extraLarge
                    }

                    StyledText {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: {
                            if (!Clipboard.available)
                                return qsTr("cliphist not found");
                            if (root.displayedFilter === "pinned")
                                return qsTr("No pinned items");
                            if (root.displayedFilter === "images")
                                return qsTr("No images in history");
                            if (root.searchQuery)
                                return qsTr("No matching entries");
                            return qsTr("Clipboard is empty");
                        }
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.body.builders.medium.weight(Font.Medium).build()
                        wrapMode: Text.WordWrap
                    }

                    StyledText {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: {
                            if (!Clipboard.available)
                                return qsTr("Install cliphist and wl-clipboard to use clipboard history");
                            if (root.displayedFilter === "pinned")
                                return qsTr("Press Ctrl+P or click the pin icon on any entry");
                            if (root.searchQuery)
                                return qsTr("Try another search term or switch filter");
                            return qsTr("Copy text or images to see them here");
                        }
                        color: Colours.palette.m3outline
                        font: Tokens.font.body.small
                        wrapMode: Text.WordWrap
                    }
                }
            }

            // Bottom bar under left list: wallpaper-style sliding tabs + right-aligned clear unpinned button
            Item {
                id: tabBarWrapper

                Layout.fillWidth: true
                Layout.fillHeight: false
                implicitHeight: Math.max(tabsInner.implicitHeight, 34)

                Item {
                    id: tabsInner

                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    implicitWidth: tabsRow.implicitWidth
                    implicitHeight: tabsRow.implicitHeight + indicator.implicitHeight + 5

                    Row {
                        id: tabsRow

                        spacing: Tokens.spacing.small

                        Repeater {
                            id: tabsRepeater

                            model: root.filterDefs

                            delegate: Item {
                                id: tab

                                required property var modelData
                                required property int index

                                readonly property bool current: root.activeFilter === tab.modelData.id
                                readonly property int badgeCount: tab.modelData.id === "pinned" ? Clipboard.pinnedCount : 0

                                implicitWidth: tabLabelRow.implicitWidth + root.Tokens.padding.small * 2 + 4
                                implicitHeight: tabLabelRow.implicitHeight + root.Tokens.padding.small * 2

                                CustomMouseArea {
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor

                                    function onWheel(event: WheelEvent): void {
                                        if (event.angleDelta.y < 0 || event.angleDelta.x < 0)
                                            root.cycleFilter(1);
                                        else if (event.angleDelta.y > 0 || event.angleDelta.x > 0)
                                            root.cycleFilter(-1);
                                    }

                                    StateLayer {
                                        anchors.fill: parent
                                        radius: root.Tokens.rounding.medium
                                        color: tab.current ? Colours.palette.m3primary : Colours.palette.m3onSurface
                                        onClicked: root.setFilter(tab.modelData.id)
                                    }
                                }

                                Row {
                                    id: tabLabelRow

                                    anchors.centerIn: parent
                                    spacing: 5

                                    StyledText {
                                        text: tab.modelData.label
                                        color: tab.current ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                                        font: root.Tokens.font.label.large
                                    }

                                    StyledText {
                                        visible: tab.badgeCount > 0
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: String(tab.badgeCount)
                                        color: tab.current ? Qt.alpha(Colours.palette.m3primary, 0.78) : Colours.palette.m3outline
                                        font: root.Tokens.font.label.small
                                    }
                                }
                            }
                        }
                    }

                    Item {
                        id: indicator

                        readonly property int currentIndex: Math.max(0, root.filterDefs.findIndex(t => t.id === root.activeFilter))
                        readonly property Item currentTab: tabsRepeater.itemAt(currentIndex)

                        anchors.top: tabsRow.bottom
                        anchors.topMargin: 5
                        implicitWidth: currentTab ? currentTab.implicitWidth : 0
                        implicitHeight: 3
                        x: currentTab ? tabsRow.x + currentTab.x : 0
                        clip: true

                        StyledRect {
                            anchors.top: parent.top
                            anchors.left: parent.left
                            anchors.right: parent.right
                            implicitHeight: parent.implicitHeight * 2
                            color: Colours.palette.m3primary
                            radius: Tokens.rounding.full
                        }

                        Behavior on x {
                            enabled: root._tabsReady

                            Anim {}
                        }

                        Behavior on implicitWidth {
                            enabled: root._tabsReady

                            Anim {}
                        }
                    }
                }

                // 2-click inline Confirm Clear Unpinned (icon-only circle -> red squircle)
                IconButton {
                    id: clearBtn

                    visible: Clipboard.totalCount > Clipboard.pinnedCount
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    isRound: true
                    isToggle: false
                    checked: root.confirmClear
                    type: IconButton.Filled
                    icon: root.confirmClear ? "delete_forever" : "delete_sweep"
                    font: Tokens.font.icon.small
                    padding: Tokens.padding.extraSmall + 1
                    checkedRadius: Tokens.rounding.small
                    inactiveColour: "transparent"
                    inactiveOnColour: Colours.palette.m3onSurfaceVariant
                    activeColour: Colours.palette.m3errorContainer
                    activeOnColour: Colours.palette.m3onErrorContainer
                    onClicked: {
                        if (!root.confirmClear) {
                            root.confirmClear = true;
                            confirmResetTimer.restart();
                        } else {
                            confirmResetTimer.stop();
                            root.confirmClear = false;
                            Clipboard.clearUnpinned();
                        }
                    }
                }
            }
        }

        // Right column: full-height borderless M3 tonal preview card (54%)
        ClipboardPreview {
            Layout.fillWidth: true
            Layout.fillHeight: true
            item: root.selectedData
            controller: root
        }
    }
}
