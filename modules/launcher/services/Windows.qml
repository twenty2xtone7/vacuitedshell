pragma Singleton

import QtQuick
import Quickshell.Hyprland
import Caelestia.Config
import qs.services

QtObject {
    id: root

    property var items: []

    function reload(): void {
        updateItems();
    }

    function updateItems(): void {
        const windows = [];
        for (const client of Hyprland.toplevels.values) {
            const ipc = client.lastIpcObject;
            windows.push({
                address: client.address,
                title: client.title || "",
                class: ipc?.class || "",
                workspace: client.workspace?.name || "",
                workspaceAddress: client.workspace?.address || "",
                monitor: client.monitor?.name || "",
                wayland: client.wayland,
                size: ipc?.size || [0, 0],
                at: ipc?.at || [0, 0],
                mapped: ipc?.mapped ?? true,
                hidden: ipc?.hidden ?? false,
                lastIpcObject: ipc
            });
        }
        items = windows;
    }

    function query(search: string): var {
        let results = items;
        if (GlobalConfig.launcher.windowSwitcherActiveWorkspaceOnly) {
            const monitor = Hypr.focusedMonitor;
            const specialWs = Hypr.specialWorkspaceFor(monitor);
            if (specialWs) {
                results = results.filter(w => w.workspaceAddress === specialWs.address);
            } else {
                const activeWs = monitor?.activeWorkspace;
                if (activeWs) {
                    results = results.filter(w => w.workspaceAddress === activeWs.address);
                }
            }
        }
        
        if (!search)
            return results;
        const lower = search.toLowerCase();
        return results.filter(w => w.title.toLowerCase().includes(lower) || w.class.toLowerCase().includes(lower));
    }

    function focusWindow(address: string): void {
        Hypr.dispatch(`hl.dsp.focus({ window = "address:0x${address}" })`);
    }

    Component.onCompleted: {
        updateItems();
        Hyprland.toplevels.onValuesChanged.connect(updateItems);
    }
}
