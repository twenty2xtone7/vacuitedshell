import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.containers
import qs.components.controls
import qs.services
import qs.modules.launcher.items
import qs.modules.launcher.services

// Emoji browse/search for the launcher, reached with `>emoji ` (Super+.).
// The list is the launcher's usual drawer-style rows (EmojiItem), and the
// clipboard's sliding tabs along the bottom switch emoji type.
Item {
    id: root

    required property SearchBar search
    required property ScreenState screenState
    required property real maxHeight

    readonly property string searchQuery: {
        const prefix = `${GlobalConfig.launcher.actionPrefix}emoji`;
        if (search.text.startsWith(`${prefix} `))
            return search.text.slice(prefix.length + 1);
        return "";
    }

    property string activeCategory: "all"
    property bool _tabsReady: false
    // Cap the model: rebuilding a 12k-entry array on every keystroke stalls the
    // whole shell. 200 is plenty to browse; searching narrows the rest.
    readonly property int resultLimit: 200

    // Plain array model (not ScriptModel): the old picker used this and did not
    // stall when the query changed.
    property var results: []

    readonly property int count: results.length
    readonly property var currentItem: listView.currentItem

    // Apple Color Emoji is loaded into the shell process only (see shell.qml);
    // real emoji glyphs use it, Nerd Font glyphs use the (nerd) mono face.
    readonly property string emojiFontFamily: "Apple Color Emoji"

    readonly property int rowHeight: Tokens.sizes.launcher.itemHeight
    readonly property int rowSpacing: Tokens.spacing.small
    readonly property int listHeight: Math.max(rowHeight, (rowHeight + rowSpacing) * Math.min(Config.launcher.maxShown, Math.max(1, count)) - rowSpacing)

    implicitWidth: Tokens.sizes.launcher.itemWidth
    implicitHeight: Math.min(maxHeight, listHeight + tabBarWrapper.implicitHeight + rowSpacing)

    function refresh(): void {
        results = Emojis.getCategoryItems(root.activeCategory, root.searchQuery, root.resultLimit);
        listView.currentIndex = results.length > 0 ? 0 : -1;
        listView.positionViewAtBeginning();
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

    function setCategory(id: string): void {
        if (root.activeCategory === id)
            return;
        root.activeCategory = id;
    }

    // Tab / Shift+Tab move between emoji types.
    function cycleCategory(delta: int): void {
        const defs = Emojis.categoryDefs;
        const cur = Math.max(0, defs.findIndex(c => c.id === root.activeCategory));
        const next = (cur + delta + defs.length) % defs.length;
        root.setCategory(defs[next].id);
    }

    Component.onCompleted: {
        Emojis.preload();
        root.refresh();
        Qt.callLater(() => root._tabsReady = true);
    }

    onSearchQueryChanged: root.refresh()

    onActiveCategoryChanged: {
        root.refresh();
        Qt.callLater(() => tabsFlick.ensureVisible());
    }

    Connections {
        function onRevisionChanged(): void {
            root.refresh();
        }

        target: Emojis
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: root.rowSpacing

        StyledListView {
            id: listView

            Layout.fillWidth: true
            Layout.fillHeight: true

            clip: true
            spacing: root.rowSpacing
            orientation: Qt.Vertical
            cacheBuffer: 400
            boundsBehavior: Flickable.StopAtBounds

            preferredHighlightBegin: 0
            preferredHighlightEnd: height
            highlightRangeMode: ListView.ApplyRange
            highlightFollowsCurrentItem: false

            model: root.results

            onCountChanged: {
                if (count === 0)
                    currentIndex = -1;
            }

            highlight: StyledRect {
                radius: Tokens.rounding.large
                color: Colours.palette.m3onSurface
                opacity: 0.08

                y: listView.currentItem?.y ?? 0
                implicitWidth: listView.width
                implicitHeight: listView.currentItem?.implicitHeight ?? 0

                Behavior on y {
                    Anim {}
                }
            }

            StyledScrollBar.vertical: StyledScrollBar {
                flickable: listView
            }

            delegate: EmojiItem {
                list: root
            }
        }

        StyledText {
            Layout.fillWidth: true
            Layout.preferredHeight: root.rowHeight
            visible: listView.count === 0
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: root.searchQuery ? Tr.tr("No emojis found") : Tr.tr("No emojis in this category")
            color: Colours.palette.m3onSurfaceVariant
            font: Tokens.font.body.medium
        }

        // Clipboard-style sliding category tabs.
        Item {
            id: tabBarWrapper

            Layout.fillWidth: true
            Layout.fillHeight: false
            implicitHeight: tabsInner.implicitHeight

            Flickable {
                id: tabsFlick

                anchors.fill: parent
                contentWidth: Math.max(tabsInner.implicitWidth, width)
                contentHeight: height
                clip: true

                function ensureVisible(): void {
                    const tab = tabsRepeater.itemAt(indicator.currentIndex);
                    if (!tab)
                        return;
                    if (tab.x < contentX)
                        contentX = tab.x;
                    else if (tab.x + tab.width > contentX + width)
                        contentX = Math.min(tab.x + tab.width - width, Math.max(0, contentWidth - width));
                }

                Item {
                    id: tabsInner

                    width: implicitWidth
                    height: tabsFlick.height
                    implicitWidth: tabsRow.implicitWidth
                    implicitHeight: tabsRow.implicitHeight + indicator.implicitHeight + 5

                    Row {
                        id: tabsRow

                        spacing: Tokens.spacing.small

                        Repeater {
                            id: tabsRepeater

                            model: Emojis.categoryDefs

                            delegate: Item {
                                id: tab

                                required property var modelData
                                required property int index

                                readonly property bool current: root.activeCategory === tab.modelData.id

                                implicitWidth: tabLabel.implicitWidth + Tokens.padding.small * 2 + 4
                                implicitHeight: tabLabel.implicitHeight + Tokens.padding.small * 2

                                CustomMouseArea {
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor

                                    function onWheel(event: WheelEvent): void {
                                        if (event.angleDelta.y < 0 || event.angleDelta.x < 0)
                                            root.cycleCategory(1);
                                        else if (event.angleDelta.y > 0 || event.angleDelta.x > 0)
                                            root.cycleCategory(-1);
                                    }

                                    StateLayer {
                                        anchors.fill: parent
                                        radius: Tokens.rounding.medium
                                        color: tab.current ? Colours.palette.m3primary : Colours.palette.m3onSurface
                                        onClicked: root.setCategory(tab.modelData.id)
                                    }
                                }

                                StyledText {
                                    id: tabLabel

                                    anchors.centerIn: parent
                                    text: tab.modelData.label
                                    color: tab.current ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                                    font: Tokens.font.label.large
                                }
                            }
                        }
                    }

                    Item {
                        id: indicator

                        readonly property int currentIndex: Math.max(0, Emojis.categoryDefs.findIndex(t => t.id === root.activeCategory))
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
            }
        }
    }
}
