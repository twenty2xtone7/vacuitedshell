pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia
import Caelestia.Components
import Caelestia.Config
import qs.components
import qs.components.containers
import qs.components.controls
import qs.services
import qs.utils
import Caelestia.Scheme

Item {
    id: root

    property string searchQuery: ""
    property var selectedWallpaper: null
    property bool detailPanelOpen: false
    property int selectedIndex: -1
    property bool filtersExpanded: false

    readonly property bool isSelectedDownloading: selectedWallpaper !== null && WallhavenSearcher.downloadingId === String(selectedWallpaper.id)
    readonly property bool isSelectedDownloaded: {
        const _nonce = WallhavenSearcher.downloadNonce;
        return selectedWallpaper !== null && WallhavenSearcher.isDownloaded(selectedWallpaper);
    }
    readonly property string detailSummary: {
        const w = selectedWallpaper;
        if (!w)
            return "";
        const parts = [];
        if (w.resolution)
            parts.push(String(w.resolution));
        if (w.file_size)
            parts.push(formatFileSize(w.file_size));
        if (w.category)
            parts.push(String(w.category).charAt(0).toUpperCase() + String(w.category).slice(1));
        if (w.purity)
            parts.push(String(w.purity).toUpperCase());
        return parts.join(" · ");
    }

    readonly property var sortOptions: [
        {
            "key": "toplist",
            "label": qsTr("Toplist"),
            "icon": "emoji_events"
        },
        {
            "key": "hot",
            "label": qsTr("Hot"),
            "icon": "local_fire_department"
        },
        {
            "key": "date_added",
            "label": qsTr("Latest"),
            "icon": "fiber_new"
        },
        {
            "key": "random",
            "label": qsTr("Random"),
            "icon": "shuffle"
        },
        {
            "key": "views",
            "label": qsTr("Views"),
            "icon": "visibility"
        },
        {
            "key": "favorites",
            "label": qsTr("Favorites"),
            "icon": "favorite"
        },
        {
            "key": "relevance",
            "label": qsTr("Relevance"),
            "icon": "auto_awesome"
        }
    ]
    readonly property var categoryOptions: [
        {
            "index": 0,
            "label": qsTr("General")
        },
        {
            "index": 1,
            "label": qsTr("Anime")
        },
        {
            "index": 2,
            "label": qsTr("People")
        }
    ]
    readonly property var topRangeOptions: ["1d", "3d", "1w", "1M", "3M", "6M", "1y"]
    readonly property var resolutionOptions: [
        {
            "value": "",
            "label": qsTr("Any")
        },
        {
            "value": "1920x1080",
            "label": "1080p"
        },
        {
            "value": "2560x1440",
            "label": "1440p"
        },
        {
            "value": "3840x2160",
            "label": "4K"
        }
    ]
    readonly property var ratioOptions: [
        {
            "value": "",
            "label": qsTr("Any")
        },
        {
            "value": "landscape",
            "label": qsTr("Landscape")
        },
        {
            "value": "portrait",
            "label": qsTr("Portrait")
        },
        {
            "value": "16x9",
            "label": "16:9"
        },
        {
            "value": "21x9",
            "label": "21:9"
        }
    ]

    function formatFileSize(bytes: var): string {
        const b = Number(bytes) || 0;
        if (b <= 0)
            return "";
        if (b >= 1048576)
            return (b / 1048576).toFixed(1) + " MB";
        if (b >= 1024)
            return Math.round(b / 1024) + " KB";
        return b + " B";
    }

    function toModelEntry(item: var, idx: int): var {
        return {
            "wallId": String(item.id || ""),
            "thumbLarge": String(item.thumbs?.large || ""),
            "thumbSmall": String(item.thumbs?.small || ""),
            "resolution": String(item.resolution || ""),
            "purity": String(item.purity || "sfw"),
            "category": String(item.category || ""),
            "resultIndex": idx
        };
    }

    function syncModel(): void {
        resultsModel.clear();
        const items = WallhavenSearcher.results || [];
        for (let i = 0; i < items.length; i++) {
            resultsModel.append(toModelEntry(items[i], i));
        }
    }

    function appendResults(newItems: var): void {
        const items = newItems || [];
        const baseIdx = resultsModel.count;
        for (let i = 0; i < items.length; i++) {
            resultsModel.append(toModelEntry(items[i], baseIdx + i));
        }
    }

    function submitSearch(): void {
        WallhavenSearcher.search(root.searchQuery, 1);
    }

    function selectWallpaper(index: int): void {
        const items = WallhavenSearcher.results || [];
        if (index >= 0 && index < items.length) {
            root.selectedWallpaper = items[index];
            root.selectedIndex = index;
            root.detailPanelOpen = true;
        }
    }

    function selectNext(): void {
        const items = WallhavenSearcher.results || [];
        if (root.selectedIndex < items.length - 1) {
            selectWallpaper(root.selectedIndex + 1);
        }
    }

    function selectPrev(): void {
        if (root.selectedIndex > 0) {
            selectWallpaper(root.selectedIndex - 1);
        }
    }

    function filterByColor(hexColor: string): void {
        const clean = String(hexColor || "").replace(/^#/, "").toLowerCase();
        if (!clean)
            return;
        WallhavenSearcher.setFilter("colors", clean);
        root.detailPanelOpen = false;
        WallhavenSearcher.search(root.searchQuery, 1);
    }

    function saveApiKey(): void {
        WallhavenSearcher.setApiKey(apiKeyField.text);
        Toaster.toast(qsTr("Wallhaven API key updated"), WallhavenSearcher.apiKey ? qsTr("Saved to wallhaven.json") : qsTr("API key cleared"), "key", Toast.Success);
    }

    anchors.fill: parent

    onDetailPanelOpenChanged: {
        if (!detailPanelOpen) {
            clearWallpaperTimer.restart();
        }
    }

    Component.onCompleted: {
        searchField.text = WallhavenSearcher.lastQuery || "";
        root.searchQuery = searchField.text;
        apiKeyField.text = WallhavenSearcher.apiKey || "";

        if ((WallhavenSearcher.results || []).length > 0) {
            syncModel();
        } else if (!WallhavenSearcher.loading) {
            WallhavenSearcher.search(root.searchQuery, 1);
        }
    }

    ListModel {
        id: resultsModel
    }

    StyledFlickable {
        id: mainFlickable

        anchors.fill: parent
        enabled: !root.detailPanelOpen
        opacity: root.detailPanelOpen ? 0 : 1
        flickableDirection: Flickable.VerticalFlick
        contentHeight: mainLayout.implicitHeight + Tokens.padding.extraLarge * 2

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }

        StyledScrollBar.vertical: StyledScrollBar {
            flickable: mainFlickable
        }

        ColumnLayout {
            id: mainLayout

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.rightMargin: Tokens.padding.medium
            spacing: Tokens.spacing.medium

            // Search bar
            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.small

                StyledTextField {
                    id: searchField

                    Layout.fillWidth: true
                    leadingIcon: "search"
                    placeholderText: qsTr("Search Wallhaven (tags, anime, nature...)")
                    onTextChanged: root.searchQuery = text
                    onAccepted: root.submitSearch()
                }

                IconButton {
                    icon: "close"
                    type: IconButton.Tonal
                    isRound: true
                    visible: searchField.text !== ""
                    onClicked: {
                        searchField.text = "";
                        root.searchQuery = "";
                        WallhavenSearcher.search("", 1);
                    }
                }

                IconButton {
                    icon: "search"
                    type: IconButton.Filled
                    isRound: true
                    disabled: WallhavenSearcher.loading
                    onClicked: root.submitSearch()
                }

                IconButton {
                    icon: "shuffle"
                    type: IconButton.Tonal
                    isRound: true
                    disabled: WallhavenSearcher.loading
                    onClicked: WallhavenSearcher.searchRandom(root.searchQuery)
                }

                IconButton {
                    icon: "tune"
                    type: IconButton.Tonal
                    isRound: true
                    isToggle: true
                    checked: root.filtersExpanded
                    onClicked: root.filtersExpanded = !root.filtersExpanded
                }

                IconButton {
                    icon: "refresh"
                    type: IconButton.Tonal
                    isRound: true
                    disabled: WallhavenSearcher.loading
                    onClicked: WallhavenSearcher.search(root.searchQuery, 1)
                }
            }

            // Sort pills
            Flow {
                Layout.fillWidth: true
                spacing: Tokens.spacing.extraSmall

                Repeater {
                    model: root.sortOptions

                    delegate: IconTextButton {
                        id: sortBtn

                        required property var modelData

                        readonly property bool isActive: WallhavenSearcher.activeSorting === modelData.key

                        visible: modelData.key !== "relevance" || root.searchQuery.trim() !== "" || isActive
                        icon: modelData.icon
                        text: modelData.label
                        type: isActive ? IconTextButton.Filled : IconTextButton.Tonal
                        isRound: true
                        font: root.Tokens.font.label.medium
                        disabled: WallhavenSearcher.loading
                        onClicked: {
                            WallhavenSearcher.setSorting(sortBtn.modelData.key);
                            WallhavenSearcher.search(root.searchQuery, 1);
                        }
                    }
                }
            }

            // Collapsible filters card
            StyledRect {
                id: filtersCard

                visible: root.filtersExpanded
                Layout.fillWidth: true
                implicitHeight: filtersCol.implicitHeight + Tokens.padding.large * 2
                radius: Tokens.rounding.large
                color: Colours.tPalette.surfaceContainer

                ColumnLayout {
                    id: filtersCol

                    anchors.fill: parent
                    anchors.margins: Tokens.padding.large
                    spacing: Tokens.spacing.medium

                    // Categories row
                    Flow {
                        Layout.fillWidth: true
                        spacing: Tokens.spacing.small

                        StyledText {
                            text: qsTr("Categories:")
                            font: Tokens.font.label.medium
                            color: Colours.palette.onSurfaceVariant
                            height: 30
                            verticalAlignment: Text.AlignVCenter
                        }

                        Repeater {
                            model: root.categoryOptions

                            delegate: TextButton {
                                id: catChip

                                required property var modelData

                                readonly property bool active: (WallhavenSearcher.filters.categories || "111")[modelData.index] === "1"

                                text: modelData.label
                                type: active ? TextButton.Filled : TextButton.Tonal
                                isRound: true
                                font: root.Tokens.font.label.medium
                                onClicked: {
                                    WallhavenSearcher.toggleCategory(catChip.modelData.index);
                                    WallhavenSearcher.search(root.searchQuery, 1);
                                }
                            }
                        }
                    }

                    // Purity row
                    Flow {
                        Layout.fillWidth: true
                        spacing: Tokens.spacing.small

                        StyledText {
                            text: qsTr("Purity:")
                            font: Tokens.font.label.medium
                            color: Colours.palette.onSurfaceVariant
                            height: 30
                            verticalAlignment: Text.AlignVCenter
                        }

                        TextButton {
                            readonly property string p: String(WallhavenSearcher.filters.purity || "100").padEnd(3, "0")
                            readonly property bool active: p[0] === "1"

                            text: qsTr("SFW")
                            type: active ? TextButton.Filled : TextButton.Tonal
                            isRound: true
                            font: Tokens.font.label.medium
                            onClicked: {
                                WallhavenSearcher.setPurity(!active, p[1] === "1", p[2] === "1");
                                WallhavenSearcher.search(root.searchQuery, 1);
                            }
                        }

                        TextButton {
                            readonly property string p: String(WallhavenSearcher.filters.purity || "100").padEnd(3, "0")
                            readonly property bool active: p[1] === "1"

                            text: qsTr("Sketchy")
                            type: active ? TextButton.Filled : TextButton.Tonal
                            isRound: true
                            font: Tokens.font.label.medium
                            onClicked: {
                                WallhavenSearcher.setPurity(p[0] === "1", !active, p[2] === "1");
                                WallhavenSearcher.search(root.searchQuery, 1);
                            }
                        }

                        IconTextButton {
                            readonly property string p: String(WallhavenSearcher.filters.purity || "100").padEnd(3, "0")
                            readonly property bool active: p[2] === "1" && WallhavenSearcher.apiKey !== ""

                            icon: WallhavenSearcher.apiKey ? "explicit" : "lock"
                            text: qsTr("NSFW")
                            type: active ? IconTextButton.Filled : IconTextButton.Tonal
                            isRound: true
                            font: Tokens.font.label.medium
                            disabled: WallhavenSearcher.apiKey === ""
                            onClicked: {
                                WallhavenSearcher.setPurity(p[0] === "1", p[1] === "1", !active);
                                WallhavenSearcher.search(root.searchQuery, 1);
                            }
                        }
                    }

                    // Top range (only for Toplist)
                    Flow {
                        visible: WallhavenSearcher.activeSorting === "toplist"
                        Layout.fillWidth: true
                        spacing: Tokens.spacing.extraSmall

                        StyledText {
                            text: qsTr("Top range:")
                            font: Tokens.font.label.medium
                            color: Colours.palette.onSurfaceVariant
                            height: 30
                            verticalAlignment: Text.AlignVCenter
                        }

                        Repeater {
                            model: root.topRangeOptions

                            delegate: TextButton {
                                id: rangeChip

                                required property string modelData

                                readonly property bool active: (WallhavenSearcher.filters.topRange || "1M") === modelData

                                text: modelData
                                type: active ? TextButton.Filled : TextButton.Tonal
                                isRound: true
                                font: root.Tokens.font.label.medium
                                onClicked: {
                                    WallhavenSearcher.setFilter("topRange", rangeChip.modelData);
                                    WallhavenSearcher.search(root.searchQuery, 1);
                                }
                            }
                        }
                    }

                    // Resolution row
                    Flow {
                        Layout.fillWidth: true
                        spacing: Tokens.spacing.extraSmall

                        StyledText {
                            text: qsTr("Min res:")
                            font: Tokens.font.label.medium
                            color: Colours.palette.onSurfaceVariant
                            height: 30
                            verticalAlignment: Text.AlignVCenter
                        }

                        Repeater {
                            model: root.resolutionOptions

                            delegate: TextButton {
                                id: resChip

                                required property var modelData

                                readonly property bool active: (WallhavenSearcher.filters.atleast || "") === modelData.value

                                text: modelData.label
                                type: active ? TextButton.Filled : TextButton.Tonal
                                isRound: true
                                font: root.Tokens.font.label.medium
                                onClicked: {
                                    WallhavenSearcher.setFilter("atleast", resChip.modelData.value);
                                    WallhavenSearcher.search(root.searchQuery, 1);
                                }
                            }
                        }
                    }

                    // Aspect ratio row
                    Flow {
                        Layout.fillWidth: true
                        spacing: Tokens.spacing.extraSmall

                        StyledText {
                            text: qsTr("Ratio:")
                            font: Tokens.font.label.medium
                            color: Colours.palette.onSurfaceVariant
                            height: 30
                            verticalAlignment: Text.AlignVCenter
                        }

                        Repeater {
                            model: root.ratioOptions

                            delegate: TextButton {
                                id: ratioChip

                                required property var modelData

                                readonly property bool active: (WallhavenSearcher.filters.ratios || "") === modelData.value

                                text: modelData.label
                                type: active ? TextButton.Filled : TextButton.Tonal
                                isRound: true
                                font: root.Tokens.font.label.medium
                                onClicked: {
                                    WallhavenSearcher.setFilter("ratios", ratioChip.modelData.value);
                                    WallhavenSearcher.search(root.searchQuery, 1);
                                }
                            }
                        }
                    }

                    // API key & Reset row
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Tokens.spacing.small

                        StyledTextField {
                            id: apiKeyField

                            Layout.fillWidth: true
                            leadingIcon: "key"
                            placeholderText: qsTr("Optional API key (for NSFW)")
                            echoMode: TextInput.Password
                            onAccepted: root.saveApiKey()
                        }

                        IconButton {
                            icon: "save"
                            type: IconButton.Tonal
                            isRound: true
                            onClicked: root.saveApiKey()
                        }

                        IconButton {
                            icon: "close"
                            type: IconButton.Tonal
                            isRound: true
                            visible: apiKeyField.text !== "" || WallhavenSearcher.apiKey !== ""
                            onClicked: {
                                apiKeyField.text = "";
                                root.saveApiKey();
                            }
                        }

                        IconTextButton {
                            icon: "restart_alt"
                            text: qsTr("Reset")
                            type: IconTextButton.Tonal
                            isRound: true
                            font: Tokens.font.label.medium
                            onClicked: {
                                WallhavenSearcher.resetFilters();
                                WallhavenSearcher.search(root.searchQuery, 1);
                            }
                        }
                    }
                }
            }

            // Error banner
            StyledRect {
                visible: WallhavenSearcher.lastError !== ""
                Layout.fillWidth: true
                implicitHeight: errRow.implicitHeight + Tokens.padding.medium * 2
                radius: Tokens.rounding.large
                color: Colours.palette.errorContainer

                RowLayout {
                    id: errRow

                    anchors.fill: parent
                    anchors.margins: Tokens.padding.medium
                    spacing: Tokens.spacing.medium

                    MaterialIcon {
                        text: "warning"
                        color: Colours.palette.onErrorContainer
                        fontStyle: Tokens.font.icon.medium
                    }

                    StyledText {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: WallhavenSearcher.lastError
                        color: Colours.palette.onErrorContainer
                        font: Tokens.font.body.small
                        wrapMode: Text.Wrap
                    }

                    IconTextButton {
                        icon: "refresh"
                        text: qsTr("Retry")
                        type: IconTextButton.Filled
                        onClicked: WallhavenSearcher.search(root.searchQuery, 1)
                    }
                }
            }

            // Results header
            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.small

                CircularIndicator {
                    implicitSize: 20
                    running: visible
                    visible: WallhavenSearcher.loading && !WallhavenSearcher.loadingMore
                }

                StyledText {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    elide: Text.ElideRight
                    font: Tokens.font.body.small
                    color: Colours.palette.onSurfaceVariant
                    text: {
                        if (WallhavenSearcher.loading && resultsModel.count === 0)
                            return qsTr("Fetching wallpapers from Wallhaven...");
                        if (resultsModel.count > 0) {
                            const totalText = WallhavenSearcher.totalResults > 0 ? qsTr(" of %1").arg(WallhavenSearcher.totalResults) : "";
                            return qsTr("Showing %1%2 wallpapers (page %3 / %4)").arg(resultsModel.count).arg(totalText).arg(WallhavenSearcher.currentPage).arg(WallhavenSearcher.lastPage);
                        }
                        return WallhavenSearcher.hasLoadedOnce ? qsTr("No wallpapers found") : qsTr("Browse or search Wallhaven");
                    }
                }

                IconTextButton {
                    visible: (WallhavenSearcher.filters.colors || "") !== ""
                    icon: "palette"
                    text: "#" + (WallhavenSearcher.filters.colors || "") + " ×"
                    type: IconTextButton.Tonal
                    isRound: true
                    font: Tokens.font.label.medium
                    onClicked: {
                        WallhavenSearcher.setFilter("colors", "");
                        WallhavenSearcher.search(root.searchQuery, 1);
                    }
                }
            }

            // Initial centered loading state
            Item {
                visible: WallhavenSearcher.loading && resultsModel.count === 0
                Layout.fillWidth: true
                implicitHeight: 220

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: Tokens.spacing.medium

                    CircularIndicator {
                        Layout.alignment: Qt.AlignHCenter
                        implicitSize: 38
                        running: visible
                        visible: WallhavenSearcher.loading && resultsModel.count === 0
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: qsTr("Loading wallpapers...")
                        font: Tokens.font.body.medium
                        color: Colours.palette.onSurfaceVariant
                    }
                }
            }

            // Empty state card
            StyledRect {
                visible: !WallhavenSearcher.loading && resultsModel.count === 0 && WallhavenSearcher.lastError === "" && WallhavenSearcher.hasLoadedOnce
                Layout.fillWidth: true
                implicitHeight: emptyCol.implicitHeight + Tokens.padding.extraLarge * 2
                radius: Tokens.rounding.large
                color: Colours.tPalette.surfaceContainer

                ColumnLayout {
                    id: emptyCol

                    anchors.centerIn: parent
                    spacing: Tokens.spacing.small

                    MaterialIcon {
                        Layout.alignment: Qt.AlignHCenter
                        text: "hide_image"
                        color: Colours.palette.outline
                        fontStyle: Tokens.font.icon.large
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: root.searchQuery.trim() ? qsTr("No wallpapers matched \"%1\"").arg(root.searchQuery.trim()) : qsTr("No wallpapers matched the active filters")
                        color: Colours.palette.onSurfaceVariant
                        font: Tokens.font.body.medium
                    }

                    IconTextButton {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.topMargin: Tokens.spacing.extraSmall
                        icon: "explore"
                        text: qsTr("Browse Toplist")
                        type: IconTextButton.Tonal
                        isRound: true
                        onClicked: {
                            searchField.text = "";
                            root.searchQuery = "";
                            WallhavenSearcher.resetFilters();
                            WallhavenSearcher.search("", 1);
                        }
                    }
                }
            }

            // Responsive results grid
            LazyGridView {
                id: resultsGrid

                visible: resultsModel.count > 0
                Layout.fillWidth: true
                implicitHeight: contentHeight
                columns: Math.max(2, Config.nexus.wallpapersPerRow > 0 ? Config.nexus.wallpapersPerRow : 3)
                rowSpacing: Tokens.spacing.medium
                columnSpacing: Tokens.spacing.medium
                useCustomViewport: true
                viewport: Qt.rect(0, mainFlickable.contentY - mapToItem(mainFlickable.contentItem, 0, 0).y, width, mainFlickable.height)

                model: resultsModel

                delegate: ClipRect {
                    id: card

                    required property string wallId
                    required property string thumbLarge
                    required property string thumbSmall
                    required property string resolution
                    required property string purity
                    required property int resultIndex

                    readonly property bool isDownloaded: {
                        const _nonce = WallhavenSearcher.downloadNonce;
                        const items = WallhavenSearcher.results || [];
                        const item = items[resultIndex];
                        return item ? WallhavenSearcher.isDownloaded(item) : false;
                    }

                    implicitHeight: Math.max(96, Math.round(width * 0.6))
                    radius: root.Tokens.rounding.largeIncreased
                    color: Colours.tPalette.surfaceContainer

                        Image {
                            id: thumbImg

                            anchors.fill: parent
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: true
                            source: card.thumbLarge || card.thumbSmall || ""
                            sourceSize: Qt.size(
                                Math.max(1, Math.round(width * ((QsWindow.window as QsWindow)?.devicePixelRatio ?? 1))),
                                Math.max(1, Math.round(height * ((QsWindow.window as QsWindow)?.devicePixelRatio ?? 1)))
                            )
                            opacity: status === Image.Ready ? 1 : 0

                            Behavior on opacity {
                                Anim {
                                    type: Anim.DefaultEffects
                                }
                            }
                        }

                        // Resolution pill (bottom-right)
                        StyledRect {
                            visible: card.resolution !== ""
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.margins: root.Tokens.padding.small
                            implicitWidth: resText.implicitWidth + root.Tokens.padding.small * 2
                            implicitHeight: resText.implicitHeight + root.Tokens.padding.extraSmall
                            radius: root.Tokens.rounding.small
                            color: Qt.alpha(Qt.rgba(0, 0, 0, 1), 0.72)

                            StyledText {
                                id: resText

                                anchors.centerIn: parent
                                text: card.resolution
                                font: root.Tokens.font.label.small
                                color: "#ffffff"
                            }
                        }

                        // Downloaded badge (top-right)
                        StyledRect {
                            visible: card.isDownloaded
                            anchors.top: parent.top
                            anchors.right: parent.right
                            anchors.margins: root.Tokens.padding.small
                            width: 26
                            height: 26
                            radius: root.Tokens.rounding.full
                            color: Colours.palette.primary

                            MaterialIcon {
                                anchors.centerIn: parent
                                text: "check"
                                color: Colours.palette.onPrimary
                                fontStyle: root.Tokens.font.icon.small
                            }
                        }

                    // StateLayer last so hover/ripple renders on top of thumbnail
                    StateLayer {
                        anchors.fill: parent
                        radius: card.radius
                        onClicked: root.selectWallpaper(card.resultIndex)
                    }
                }

                FrameAnimation {
                    running: resultsGrid.animating
                    onTriggered: resultsGrid.step(frameTime)
                }
            }

            // Pagination footer
            RowLayout {
                visible: resultsModel.count > 0 && WallhavenSearcher.currentPage < WallhavenSearcher.lastPage
                Layout.fillWidth: true
                Layout.topMargin: Tokens.spacing.small
                Layout.bottomMargin: Tokens.spacing.small

                Item {
                    Layout.fillWidth: true
                }

                IconTextButton {
                    icon: "expand_more"
                    text: WallhavenSearcher.loadingMore ? qsTr("Loading more...") : qsTr("Load more")
                    type: IconTextButton.Tonal
                    isRound: true
                    horizontalPadding: Tokens.padding.extraLarge
                    disabled: WallhavenSearcher.loading
                    onClicked: WallhavenSearcher.searchNextPage()
                }

                CircularIndicator {
                    implicitSize: 20
                    running: visible
                    visible: WallhavenSearcher.loadingMore
                }

                Item {
                    Layout.fillWidth: true
                }
            }
        }
    }

    // Opaque wallpaper detail panel overlay
    StyledRect {
        id: detailPanel

        anchors.fill: parent
        z: 10
        radius: Tokens.rounding.large
        color: Colours.palette.surfaceContainerLow
        visible: opacity > 0.01
        opacity: root.detailPanelOpen ? 1 : 0
        scale: root.detailPanelOpen ? 1 : 0.97
        enabled: root.detailPanelOpen
        focus: root.detailPanelOpen

        Keys.onEscapePressed: root.detailPanelOpen = false
        Keys.onLeftPressed: root.selectPrev()
        Keys.onRightPressed: root.selectNext()

        Behavior on opacity {
            Anim {}
        }

        Behavior on scale {
            Anim {}
        }

        // Block pointer/wheel pass-through to browse grid behind overlay
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.AllButtons
            onWheel: wheel => wheel.accepted = true
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Tokens.padding.large
            anchors.bottomMargin: Tokens.padding.extraLarge + Tokens.padding.small
            spacing: Tokens.spacing.medium

            // Top action bar
            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.small

                IconButton {
                    icon: "close"
                    type: IconButton.Tonal
                    isRound: true
                    onClicked: root.detailPanelOpen = false
                }

                StyledText {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    elide: Text.ElideRight
                    text: root.detailSummary
                    font: Tokens.font.body.small
                    color: Colours.palette.onSurfaceVariant
                }

                IconButton {
                    icon: "open_in_new"
                    type: IconButton.Tonal
                    isRound: true
                    disabled: !(root.selectedWallpaper?.url)
                    onClicked: {
                        if (root.selectedWallpaper?.url)
                            Quickshell.execDetached(["xdg-open", String(root.selectedWallpaper.url)]);
                    }
                }

                IconTextButton {
                    icon: root.isSelectedDownloaded ? "check" : "download"
                    text: root.isSelectedDownloaded ? qsTr("Saved") : qsTr("Save")
                    type: IconTextButton.Tonal
                    isRound: true
                    disabled: root.isSelectedDownloading || root.isSelectedDownloaded || !root.selectedWallpaper
                    onClicked: {
                        if (root.selectedWallpaper)
                            WallhavenSearcher.saveWallpaper(root.selectedWallpaper);
                    }
                }

                IconTextButton {
                    icon: root.isSelectedDownloaded ? "wallpaper" : "download_done"
                    text: root.isSelectedDownloading ? qsTr("Downloading...") : (root.isSelectedDownloaded ? qsTr("Apply") : qsTr("Download & Set"))
                    type: IconTextButton.Filled
                    isRound: true
                    disabled: root.isSelectedDownloading || !root.selectedWallpaper
                    onClicked: {
                        if (root.selectedWallpaper)
                            WallhavenSearcher.downloadWallpaper(root.selectedWallpaper);
                    }
                }
            }

            // Center preview with prev/next arrows
            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: Tokens.spacing.medium

                IconButton {
                    icon: "chevron_left"
                    type: IconButton.Tonal
                    isRound: true
                    disabled: root.selectedIndex <= 0
                    onClicked: root.selectPrev()
                }

                ClipRect {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: Tokens.rounding.large
                    color: Colours.palette.surfaceContainer

                    Image {
                        anchors.fill: parent
                        anchors.margins: Tokens.padding.small
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                        visible: fullPreview.status !== Image.Ready && fullPreview.status !== Image.Error
                        source: root.selectedWallpaper?.thumbs?.large || ""
                        sourceSize: Qt.size(
                            Math.max(1, Math.round(width * ((QsWindow.window as QsWindow)?.devicePixelRatio ?? 1))),
                            Math.max(1, Math.round(height * ((QsWindow.window as QsWindow)?.devicePixelRatio ?? 1)))
                        )
                    }

                    Image {
                        id: fullPreview

                        anchors.fill: parent
                        anchors.margins: Tokens.padding.small
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                        cache: false
                        source: root.selectedWallpaper?.path || ""
                        sourceSize: Qt.size(
                            Math.max(1, Math.round(width * ((QsWindow.window as QsWindow)?.devicePixelRatio ?? 1))),
                            Math.max(1, Math.round(height * ((QsWindow.window as QsWindow)?.devicePixelRatio ?? 1)))
                        )
                        opacity: status === Image.Ready ? 1 : 0

                        Behavior on opacity {
                            Anim {
                                type: Anim.DefaultEffects
                            }
                        }
                    }

                    CircularIndicator {
                        anchors.centerIn: parent
                        implicitSize: 36
                        running: visible
                        visible: fullPreview.status === Image.Loading
                    }

                    ColumnLayout {
                        anchors.centerIn: parent
                        visible: fullPreview.status === Image.Error
                        spacing: Tokens.spacing.small

                        MaterialIcon {
                            Layout.alignment: Qt.AlignHCenter
                            text: "broken_image"
                            color: Colours.palette.outline
                            fontStyle: Tokens.font.icon.large
                        }

                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            text: qsTr("Failed to load preview image")
                            font: Tokens.font.body.small
                            color: Colours.palette.onSurfaceVariant
                        }
                    }
                }

                IconButton {
                    icon: "chevron_right"
                    type: IconButton.Tonal
                    isRound: true
                    disabled: root.selectedIndex >= (WallhavenSearcher.results || []).length - 1
                    onClicked: root.selectNext()
                }
            }

            // Bottom metadata bar: color swatches + stats + counter
            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.small

                Repeater {
                    model: root.selectedWallpaper?.colors ?? []

                    delegate: StyledRect {
                        id: swatch

                        required property string modelData

                        width: 22
                        height: 22
                        radius: root.Tokens.rounding.full
                        color: modelData
                        border.width: 1
                        border.color: Qt.alpha(Colours.palette.outline, 0.45)

                        StateLayer {
                            anchors.fill: parent
                            radius: swatch.radius
                            onClicked: root.filterByColor(swatch.modelData)
                        }
                    }
                }

                Item {
                    Layout.fillWidth: true
                }

                MaterialIcon {
                    visible: (root.selectedWallpaper?.views ?? 0) > 0
                    text: "visibility"
                    fontStyle: Tokens.font.icon.small
                    color: Colours.palette.outline
                }

                StyledText {
                    visible: (root.selectedWallpaper?.views ?? 0) > 0
                    text: String(root.selectedWallpaper?.views ?? "")
                    font: Tokens.font.label.small
                    color: Colours.palette.outline
                }

                MaterialIcon {
                    visible: (root.selectedWallpaper?.favorites ?? 0) > 0
                    text: "favorite"
                    fontStyle: Tokens.font.icon.small
                    color: Colours.palette.outline
                }

                StyledText {
                    visible: (root.selectedWallpaper?.favorites ?? 0) > 0
                    text: String(root.selectedWallpaper?.favorites ?? "")
                    font: Tokens.font.label.small
                    color: Colours.palette.outline
                }

                StyledText {
                    Layout.leftMargin: Tokens.spacing.small
                    text: "%1 / %2".arg(root.selectedIndex + 1).arg((WallhavenSearcher.results || []).length)
                    font: Tokens.font.label.medium
                    color: Colours.palette.onSurfaceVariant
                }
            }
        }
    }

    // Timer to clear selectedWallpaper after close animation
    Timer {
        id: clearWallpaperTimer

        interval: Tokens.anim.durations.expressiveDefaultEffects
        onTriggered: {
            if (!root.detailPanelOpen)
                root.selectedWallpaper = null;
        }
    }

    Connections {
        function onSearchComplete(results, meta) {
            if (WallhavenSearcher.currentPage === 1) {
                root.syncModel();
            }
        }

        function onResultsAppended(newResults, meta) {
            root.appendResults(newResults);
        }

        function onDownloadComplete(id, path) {
            console.log("Wallhaven: Wallpaper saved to", path);
            if (root.selectedWallpaper && String(root.selectedWallpaper.id) === id) {
                root.detailPanelOpen = false;
            }
        }

        function onDownloadFailed(id, error) {
            console.error("Wallhaven: Download failed", error);
        }

        target: WallhavenSearcher
    }
}
