pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland as Wayland
import Quickshell.Services.UPower
import Caelestia.Config
import Caelestia.Services
import Caelestia.State
import qs.services

Scope {
    id: root

    readonly property bool hasPlayer: Players.list.some(p => p.isPlaying)
    readonly property bool isCharging: !UPower.onBattery
    readonly property bool enabled: {
        if (RuntimeState.inhibitIdle || IdleInhibitor.preventLock)
            return false;
        if (GlobalConfig.general.idle.inhibitWhenAudio && hasPlayer)
            return false;
        if (GlobalConfig.general.idle.inhibitWhenCharging && isCharging)
            return false;
        return true;
    }

    function handleIdleAction(action: var, isReturn = false): void {
        if (!action)
            return;

        if (action === "lock") {
            if (!IdleInhibitor.preventLock)
                SessionManager.lockRequested();
        }
        else if (action === "unlock")
            SessionManager.unlockRequested();
        else if (action === "dpms off") {
            if (!IdleInhibitor.preventSleep) {
                Hypr.dispatch('hl.dsp.dpms({ action = "disable" })');
                ScreenTime.setDpmsAsleep(true);
                dpmsRefreshTimer.restart();
            }
        }
        else if (action === "dpms on") {
            Hypr.dispatch('hl.dsp.dpms({ action = "enable" })');
            ScreenTime.setDpmsAsleep(false);
            dpmsRefreshTimer.restart();
        }
        else if (typeof action === "string") {
            if (isReturn || !IdleInhibitor.preventSleep)
                Hypr.dispatch(action);
        }
        else if ((isReturn || !IdleInhibitor.preventSleep) && !SessionManager.exec(action))
            Quickshell.execDetached(action);
    }

    Timer {
        id: dpmsRefreshTimer

        interval: 200
        repeat: false
        onTriggered: Hyprland.refreshMonitors()
    }

    Connections {
        function onAboutToSleep(): void {
            if (GlobalConfig.general.idle.lockBeforeSleep)
                SessionManager.lockRequested();
        }

        target: SessionManager
    }

    Variants {
        model: GlobalConfig.general.idle.timeouts.values

        Wayland.IdleMonitor {
            required property var modelData

            enabled: {
                if (!root.enabled || !(modelData.enabled ?? true))
                    return false;
                if (IdleInhibitor.preventSleep && modelData.idleAction !== "lock")
                    return false;
                if (modelData.inhibitWhenAudio && root.hasPlayer)
                    return false;
                if (modelData.inhibitWhenCharging && root.isCharging)
                    return false;
                return true;
            }
            timeout: modelData.timeout
            respectInhibitors: modelData.respectInhibitors ?? true
            onIsIdleChanged: root.handleIdleAction(isIdle ? modelData.idleAction : modelData.returnAction, !isIdle)
        }
    }
}
