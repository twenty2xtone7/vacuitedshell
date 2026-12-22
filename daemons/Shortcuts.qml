import QtQuick
import Quickshell
import Caelestia
import Caelestia.Config
import Caelestia.Scheme
import Caelestia.State
import qs.components.misc
import qs.services
import qs.modules.nexus

Scope {
    id: root

    property bool launcherInterrupted
    readonly property bool hasFullscreen: Hypr.hasFullscreenWindow(Hypr.focusedMonitor)

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "nexus"
        description: "Toggle Nexus"
        onPressed: WindowFactory.toggle()
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "showall"
        description: "Toggle launcher, dashboard and osd"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const v = ShellState.forActive();
            v.launcher = v.dashboard = v.osd = v.utilities = !(v.launcher || v.dashboard || v.osd || v.utilities);
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "dashboard"
        description: "Toggle dashboard"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const screenState = ShellState.forActive();
            screenState.dashboard = !screenState.dashboard;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "session"
        description: "Toggle session menu"
        onPressed: {
            if (root.hasFullscreen && GlobalConfig.session.powerHub !== true)
                return;
            const screenState = ShellState.forActive();
            screenState.session = !screenState.session;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "launcher"
        description: "Toggle launcher"
        onPressed: root.launcherInterrupted = false
        onReleased: {
            if (!root.launcherInterrupted && !root.hasFullscreen) {
                const screenState = ShellState.forActive();
                screenState.launcher = !screenState.launcher;
            }
            root.launcherInterrupted = false;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "launcherInterrupt"
        description: "Interrupt launcher keybind"
        onPressed: root.launcherInterrupted = true
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "sidebar"
        description: "Toggle sidebar"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const screenState = ShellState.forActive();
            if (!screenState || !Config.forScreen(screenState.modelData.name).sidebar.enabled)
                return;
            Visibilities.initialSidebarTab = "notifications";
            screenState.sidebar = !screenState.sidebar;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "aiAssistant"
        description: "Toggle AI Assistant"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const screenState = ShellState.forActive();
            if (screenState.sidebar && Visibilities.currentSidebarTab === "ai") {
                screenState.sidebar = false;
            } else {
                Visibilities.initialSidebarTab = "ai";
                Visibilities.pendingAiFocus = true;
                screenState.sidebar = true;
                Visibilities.requestAiFocus();
            }
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "aiAssistantNew"
        description: "Open AI Assistant with new chat"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const screenState = ShellState.forActive();
            Visibilities.initialSidebarTab = "ai";
            Visibilities.pendingNewChat = true;
            Visibilities.pendingAiFocus = true;
            if (!screenState.sidebar) {
                screenState.sidebar = true;
            } else {
                Visibilities.requestNewChat();
            }
            Visibilities.requestAiFocus();
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "utilities"
        description: "Toggle utilities"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const screenState = ShellState.forActive();
            screenState.utilities = !screenState.utilities;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "clipboard"
        description: "Open clipboard history"
        onPressed: {
            if (root.hasFullscreen)
                return;
            Visibilities.launcherInitialSearch = `${GlobalConfig.launcher.actionPrefix}clipboard `;
            const visibilities = Visibilities.getForActive();
            visibilities.launcher = true;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "emoji"
        description: "Open emoji picker"
        onPressed: {
            if (root.hasFullscreen)
                return;
            Visibilities.launcherInitialSearch = `${GlobalConfig.launcher.actionPrefix}emoji `;
            const visibilities = Visibilities.getForActive();
            visibilities.launcher = true;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "windowSwitcher"
        description: "Open window switcher"
        onPressed: {
            if (root.hasFullscreen)
                return;
            Visibilities.launcherInitialSearch = `${GlobalConfig.launcher.actionPrefix}windows `;
            const visibilities = Visibilities.getForActive();
            visibilities.launcher = true;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "wallpaper"
        description: "Open wallpaper picker"
        onPressed: {
            if (root.hasFullscreen)
                return;
            Visibilities.launcherInitialSearch = `${GlobalConfig.launcher.actionPrefix}wallpaper `;
            const visibilities = Visibilities.getForActive();
            visibilities.launcher = true;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "keybinds"
        description: "Open keybinds list"
        onPressed: {
            if (root.hasFullscreen)
                return;
            Visibilities.launcherInitialSearch = `${GlobalConfig.launcher.actionPrefix}keybinds `;
            const visibilities = Visibilities.getForActive();
            visibilities.launcher = true;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "workspaceOverview"
        description: "Toggle workspace overview"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const screenState = ShellState.forActive();
            screenState.workspaceDrawer = !screenState.workspaceDrawer;
        }
    }

    InternalIpc.Handler {
        function toggle(drawer: string): void {
            if (list().split("\n").includes(drawer)) {
                if (root.hasFullscreen && (["launcher", "dashboard"].includes(drawer) || (drawer === "session" && GlobalConfig.session.powerHub !== true)))
                    return;
                const screenState = ShellState.forActive();
                screenState[drawer] = !screenState[drawer];
            } else {
                console.warn(lc, `Drawer "${drawer}" does not exist`);
            }
        }

        function toggleTab(drawer: string, tab: string): void {
            if (list().split("\n").includes(drawer)) {
                if (root.hasFullscreen && (["launcher", "dashboard"].includes(drawer) || (drawer === "session" && GlobalConfig.session.powerHub !== true)))
                    return;
                if (drawer === "sidebar" && tab !== "") {
                    Visibilities.initialSidebarTab = tab;
                    const visibilities = Visibilities.getForActive();
                    visibilities.sidebar = true;
                    return;
                }
                const visibilities = Visibilities.getForActive();
                visibilities[drawer] = !visibilities[drawer];
            } else {
                console.warn(lc, `Drawer "${drawer}" does not exist`);
            }
        }

        function list(): string {
            const screenState = ShellState.forActive();
            return Object.keys(screenState).filter(k => typeof screenState[k] === "boolean").join("\n");
        }

        function isOpen(drawer: string): string {
            const screenState = ShellState.forActive();
            if (typeof screenState[drawer] !== "boolean")
                return "unknown";
            return screenState[drawer] ? "1" : "0";
        }

        target: "drawers"
    }

    InternalIpc.Handler {
        function open(): void {
            WindowFactory.create();
        }

        target: "nexus"
    }

    InternalIpc.Handler {
        function openEmoji(): void {
            if (root.hasFullscreen)
                return;
            Visibilities.launcherInitialSearch = `${GlobalConfig.launcher.actionPrefix}emoji `;
            const visibilities = Visibilities.getForActive();
            visibilities.launcher = true;
        }

        function openClipboard(): void {
            if (root.hasFullscreen)
                return;
            Visibilities.launcherInitialSearch = `${GlobalConfig.launcher.actionPrefix}clipboard `;
            const visibilities = Visibilities.getForActive();
            visibilities.launcher = true;
        }

        target: "launcher"
    }

    InternalIpc.Handler {
        function info(title: string, message: string, icon: string): void {
            Toaster.toast(title, message, icon, Toast.Info);
        }

        function success(title: string, message: string, icon: string): void {
            Toaster.toast(title, message, icon, Toast.Success);
        }

        function warn(title: string, message: string, icon: string): void {
            Toaster.toast(title, message, icon, Toast.Warning);
        }

        function error(title: string, message: string, icon: string): void {
            Toaster.toast(title, message, icon, Toast.Error);
        }

        target: "toaster"
    }

    InternalIpc.Handler {
        function get(): string {
            return WallpaperBridge.current;
        }

        function set(path: string): void {
            WallpaperBridge.setWallpaper(path);
        }

        function preview(path: string): void {
            WallpaperBridge.preview(path);
        }

        function stopPreview(): void {
            WallpaperBridge.stopPreview();
        }

        function random(): void {
            WallpaperBridge.setRandom();
        }

        function pause(): void {
            PersistentState.wallpaperPlaying = false;
        }

        function play(): void {
            PersistentState.wallpaperPlaying = true;
        }

        function togglePlaying(): void {
            PersistentState.wallpaperPlaying = !PersistentState.wallpaperPlaying;
        }

        function isPlaying(): bool {
            return PersistentState.wallpaperPlaying;
        }

        target: "wallpaper"
    }

    LoggingCategory {
        id: lc

        name: "caelestia.qml.shortcuts"
        defaultLogLevel: LoggingCategory.Info
    }
}
