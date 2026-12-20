pragma ComponentBehavior: Bound

import QtQuick
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.modules.launcher.services

Item {
    id: root

    required property ScreenState screenState
    required property var panels
    required property real maxHeight

    readonly property int padding: Tokens.padding.large
    readonly property int rounding: Tokens.rounding.extraLarge

    implicitWidth: listWrapper.width + padding * 2
    implicitHeight: search.height + listWrapper.height + padding + search.anchors.bottomMargin

    Item {
        id: listWrapper

        implicitWidth: list.implicitWidth
        implicitHeight: list.implicitHeight + root.padding

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: search.top
        anchors.bottomMargin: root.padding

        ContentList {
            id: list

            content: root
            screenState: root.screenState
            panels: root.panels
            maxHeight: root.maxHeight - search.implicitHeight - root.padding * 3
            search: search
            padding: root.padding
            rounding: root.rounding
        }
    }

    SearchBar {
        id: search

        objectName: "launcherSearch"

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: root.padding
        anchors.bottomMargin: CUtils.clamp(root.padding - Config.border.thickness, 0, root.padding)

        topPadding: Math.round((Tokens.padding.medium + Tokens.padding.large) / 2)
        bottomPadding: Math.round((Tokens.padding.medium + Tokens.padding.large) / 2)

        placeholderText: Tr.tr("Type \"%1\" for commands").arg(GlobalConfig.launcher.actionPrefix)

        onAccepted: {
            if (list.showClipboard) {
                list.currentList?.copySelected();
                return;
            }
            if (list.showTranslate) {
                list.currentList?.copyResult();
                return;
            }

            const currentItem = list.currentList?.currentItem;
            if (currentItem) {
                if (list.showWallpapers) {
                    if (Colours.scheme === "dynamic" && currentItem.modelData.path !== Wallpapers.actualCurrent)
                        Wallpapers.previewColourLock = true;
                    Wallpapers.setWallpaper(currentItem.modelData.path);
                    root.screenState.launcher = false;
                } else if (text.startsWith(GlobalConfig.launcher.actionPrefix)) {
                    if (text.startsWith(`${GlobalConfig.launcher.actionPrefix}calc `))
                        currentItem.onClicked();
                    else if (text.startsWith(`${GlobalConfig.launcher.actionPrefix}emoji `) || text.startsWith(`${GlobalConfig.launcher.actionPrefix}windows `) || text.startsWith(`${GlobalConfig.launcher.actionPrefix}keybinds `) || text.startsWith(`${GlobalConfig.launcher.actionPrefix}animations `))
                        currentItem.clicked();
                    else
                        currentItem.modelData.onClicked(list.currentList);
                } else {
                    Apps.launch(currentItem.modelData);
                    root.screenState.launcher = false;
                }
            }
        }

        Keys.onUpPressed: list.currentList?.decrementCurrentIndex()
        Keys.onDownPressed: list.currentList?.incrementCurrentIndex()

        Keys.onEscapePressed: root.screenState.launcher = false

        Keys.onPressed: event => {
            if (list.showClipboard) {
                const ctrl = !!(event.modifiers & Qt.ControlModifier);
                const shift = !!(event.modifiers & Qt.ShiftModifier);
                const alt = !!(event.modifiers & Qt.AltModifier);

                if (shift && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)) {
                    list.currentList?.pasteSelected();
                    event.accepted = true;
                    return;
                }
                if (event.key === Qt.Key_Delete && search.cursorPosition === search.text.length && search.selectedText === "") {
                    list.currentList?.deleteSelected();
                    event.accepted = true;
                    return;
                }
                if (ctrl && event.key === Qt.Key_D) {
                    list.currentList?.deleteSelected();
                    event.accepted = true;
                    return;
                }
                if (ctrl && event.key === Qt.Key_P && (shift || !GlobalConfig.launcher.vimKeybinds)) {
                    list.currentList?.pinSelected();
                    event.accepted = true;
                    return;
                }
                if (ctrl && event.key === Qt.Key_O) {
                    list.currentList?.openSelectedUrl();
                    event.accepted = true;
                    return;
                }
                if (alt && (event.key === Qt.Key_1 || event.key === Qt.Key_2 || event.key === Qt.Key_3 || event.key === Qt.Key_4)) {
                    const filters = ["all", "text", "images", "pinned"];
                    list.currentList?.setFilter(filters[event.key - Qt.Key_1]);
                    event.accepted = true;
                    return;
                }
                if (!GlobalConfig.launcher.vimKeybinds) {
                    if (event.key === Qt.Key_Tab && !shift) {
                        list.currentList?.cycleFilter(1);
                        event.accepted = true;
                        return;
                    }
                    if (event.key === Qt.Key_Backtab || (event.key === Qt.Key_Tab && shift)) {
                        list.currentList?.cycleFilter(-1);
                        event.accepted = true;
                        return;
                    }
                }
            }

            // Emoji picker: Tab / Shift+Tab move between emoji types.
            if (list.showEmoji && (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab)) {
                const shift = !!(event.modifiers & Qt.ShiftModifier);
                const current = list.currentList;
                if (current && current.cycleCategory) {
                    current.cycleCategory(shift || event.key === Qt.Key_Backtab ? -1 : 1);
                    event.accepted = true;
                    return;
                }
            }

            if (list.showWallpapers) {
                const alt = !!(event.modifiers & Qt.AltModifier);
                const shift = !!(event.modifiers & Qt.ShiftModifier);
                const tabs = list.wallpaperTabs || [];

                if (alt && event.key >= Qt.Key_1 && event.key <= Qt.Key_9) {
                    const idx = event.key - Qt.Key_1;
                    if (idx < tabs.length)
                        list.currentWallpaperTab = tabs[idx].id;
                    event.accepted = true;
                    return;
                }
                if (!GlobalConfig.launcher.vimKeybinds && tabs.length > 1) {
                    if (event.key === Qt.Key_Tab && !shift) {
                        const cur = Math.max(0, tabs.findIndex(t => t.id === list.currentWallpaperTab));
                        list.currentWallpaperTab = tabs[(cur + 1) % tabs.length].id;
                        event.accepted = true;
                        return;
                    }
                    if (event.key === Qt.Key_Backtab || (event.key === Qt.Key_Tab && shift)) {
                        const cur = Math.max(0, tabs.findIndex(t => t.id === list.currentWallpaperTab));
                        list.currentWallpaperTab = tabs[(cur - 1 + tabs.length) % tabs.length].id;
                        event.accepted = true;
                        return;
                    }
                }
            }

            if (!GlobalConfig.launcher.vimKeybinds)
                return;

            if (event.modifiers & Qt.ControlModifier) {
                if (event.key === Qt.Key_J || event.key === Qt.Key_N) {
                    list.currentList?.incrementCurrentIndex();
                    event.accepted = true;
                } else if (event.key === Qt.Key_K || event.key === Qt.Key_P) {
                    list.currentList?.decrementCurrentIndex();
                    event.accepted = true;
                }
            } else if (event.key === Qt.Key_Tab) {
                list.currentList?.incrementCurrentIndex();
                event.accepted = true;
            } else if (event.key === Qt.Key_Backtab || (event.key === Qt.Key_Tab && (event.modifiers & Qt.ShiftModifier))) {
                list.currentList?.decrementCurrentIndex();
                event.accepted = true;
            }
        }

        Component.onCompleted: {
            if (Visibilities.launcherInitialSearch) {
                text = Visibilities.launcherInitialSearch;
                Visibilities.launcherInitialSearch = "";
            }
            forceActiveFocus();
        }

        Connections {
            function onLauncherChanged(): void {
                if (root.screenState.launcher) {
                    if (Visibilities.launcherInitialSearch) {
                        search.text = Visibilities.launcherInitialSearch;
                        Visibilities.launcherInitialSearch = "";
                    }
                    Qt.callLater(() => search.forceActiveFocus());
                } else {
                    search.text = "";
                }
            }

            function onSessionChanged(): void {
                if (!root.screenState.session)
                    search.forceActiveFocus();
            }

            target: root.screenState
        }

        Connections {
            function onLauncherInitialSearchChanged(): void {
                if (root.screenState.launcher && Visibilities.launcherInitialSearch) {
                    search.text = Visibilities.launcherInitialSearch;
                    Visibilities.launcherInitialSearch = "";
                    search.forceActiveFocus();
                }
            }

            target: Visibilities
        }
    }
}
