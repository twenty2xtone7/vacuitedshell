pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.services
import qs.utils

Singleton {
    id: root

    readonly property string ctlDir: "/sys/kernel/thinkpad_fan_ctl"
    readonly property string levelPath: `${ctlDir}/level`
    readonly property string tempPath: `${ctlDir}/temp`
    readonly property string speedPath: `${ctlDir}/speed`
    readonly property string thermalConfPath: "/etc/cmdline.d/90-cpu-thermal.conf"
    readonly property string thermalParamPath: "/sys/module/processor/parameters/ignore_ppc"
    readonly property string thermalRuntimePath: "/sys/devices/system/cpu/cpufreq/policy0/therm_ignore"

    // CPU thermal/BIOS throttling toggle (cpu-thermal-toggle).
    // New kernel: policyN/therm_ignore takes effect live.
    // Old kernel: module params read at bootonly -> reboot needed.
    property bool thermalOff: false
    property bool thermalApplied: false

    readonly property bool thermalPending: thermalOff !== thermalApplied

    function syncThermal(): void {
        if (CUtils.fileExists(root.thermalRuntimePath)) {
            thermalOff = CUtils.readFile(root.thermalRuntimePath).trim() === "1";
            thermalApplied = thermalOff;
            return;
        }
        thermalOff = CUtils.fileExists(root.thermalConfPath) &&
            CUtils.readFile(root.thermalConfPath).includes("ignore_ppc=1");
        thermalApplied = CUtils.fileExists(root.thermalParamPath) &&
            CUtils.readFile(root.thermalParamPath).trim() === "1";
    }

    function setThermal(enabled: bool): void {
        thermalOff = !enabled;
        Quickshell.execDetached(["/usr/local/bin/cpu-thermal-toggle", enabled ? "on" : "off"]);
    }

    property bool thinkpadAvailable: false

    // Hardware.isSupported is the Vacuite hardware helper integration
    readonly property bool available: Hardware.isSupported || thinkpadAvailable

    readonly property string currentLevel: {
        if (Hardware.isSupported) {
            return Hardware.fanMode;
        }
        return tpLevel;
    }

    property string tpLevel: ""
    property string tpTempC: ""
    property string tpRpm: ""

    readonly property string tempC: {
        if (Hardware.isSupported) {
            return Hardware.cpuTemp > 0 ? `${Hardware.cpuTemp}°C` : "";
        }
        return tpTempC;
    }

    readonly property string rpm: {
        if (Hardware.isSupported) {
            return Hardware.fan1Rpm > 0 ? `${Hardware.fan1Rpm} RPM` : "";
        }
        return tpRpm;
    }

    property string tempText: ""

    function updateTempText(): void {
        const t = tempC;
        const r = rpm;
        tempText = t !== "" && r !== "" ? `${t} · ${r}` : t + r;
    }

    onTempCChanged: updateTempText()
    onRpmChanged: updateTempText()

    readonly property string modeLabel: {
        if (Hardware.isSupported) {
            return Hardware.fanMode === "max" ? Tr.tr("Max Boost") : Tr.tr("Auto");
        }
        const c = root.currentLevel;
        if (c === "auto")
            return Tr.tr("Auto");
        if (c === "full-speed" || c === "max")
            return Tr.tr("Max");
        if (c === "disengaged")
            return Tr.tr("Disengaged");
        if (c !== "" && !isNaN(parseInt(c, 10)))
            return Tr.tr("Level %1").arg(c);
        return Tr.tr("Unknown");
    }

    property int sliderPos: 0

    function syncSliderFromBackend(): void {
        if (Hardware.isSupported) {
            sliderPos = Hardware.fanMode === "max" ? 9 : 0;
        } else if (thinkpadAvailable) {
            sliderPos = posForValue(tpLevel);
        }
    }

    function valueForPos(p: int): string {
        if (p <= 0)
            return "auto";
        if (p >= 9)
            return "max";
        return String(p - 1);
    }

    function posForValue(v: string): int {
        if (v === "auto")
            return 0;
        if (v === "max" || v === "full-speed")
            return 9;
        const n = parseInt(v, 10);
        return isNaN(n) ? 0 : n + 1;
    }

    function setLevel(value: string): void {
        if (Hardware.isSupported) {
            Hardware.setFanMode(value === "auto" ? "auto" : "max");
            sliderPos = value === "auto" ? 0 : 9;
            return;
        }
        if (thinkpadAvailable) {
            const p = posForValue(value);
            if (p >= 0)
                sliderPos = p;
            Quickshell.execDetached(["sh", "-c", `echo ${value} > ${root.levelPath}`]);
        }
    }

    function setSliderPos(p: int): void {
        const clamped = Math.min(9, Math.max(0, p));
        sliderPos = clamped;
        if (Hardware.isSupported) {
            Hardware.setFanMode(clamped > 0 ? "max" : "auto");
        } else {
            setLevel(valueForPos(clamped));
        }
    }

    function nudge(delta: int): void {
        const p = Math.min(9, Math.max(0, sliderPos + delta));
        if (p !== sliderPos)
            setSliderPos(p);
    }

    function reload(): void {
        syncThermal();
        if (Hardware.isSupported) {
            Hardware.refreshStatus();
            syncSliderFromBackend();
        }
        if (thinkpadAvailable || !Hardware.isSupported) {
            getLevel.running = true;
            getTemp.running = true;
            getSpeed.running = true;
        }
    }

    Connections {
        target: Hardware
        function onFanModeChanged(): void {
            if (Hardware.isSupported)
                root.syncSliderFromBackend();
        }
    }

    Process {
        id: getLevel
        running: true
        command: ["cat", root.levelPath]
        stdout: StdioCollector {
            onStreamFinished: {
                const v = text.trim();
                root.tpLevel = v;
                root.thinkpadAvailable = v !== "";
                if (!Hardware.isSupported) {
                    const p = root.posForValue(v);
                    if (p >= 0)
                        root.sliderPos = p;
                }
            }
        }
        onExited: (exitCode) => {
            if (exitCode !== 0)
                root.thinkpadAvailable = false;
        }
    }

    Process {
        id: getTemp
        command: ["cat", root.tempPath]
        stdout: StdioCollector {
            onStreamFinished: {
                const mC = parseInt(text.trim(), 10);
                root.tpTempC = isNaN(mC) ? "" : `${Math.round(mC / 1000)}°C`;
                root.updateTempText();
            }
        }
    }

    Process {
        id: getSpeed
        command: ["cat", root.speedPath]
        stdout: StdioCollector {
            onStreamFinished: {
                const s = parseInt(text.trim(), 10);
                root.tpRpm = isNaN(s) ? "" : `${s} RPM`;
                root.updateTempText();
            }
        }
    }
}
