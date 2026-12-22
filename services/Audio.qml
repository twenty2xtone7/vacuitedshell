pragma Singleton

import QtQuick
import QtMultimedia
import Quickshell
import Quickshell.Services.Pipewire
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Services
import qs.components.misc

Singleton {
    id: root

    property string previousSinkName: ""
    property string previousSourceName: ""

    property list<PwNode> sinks: []
    property list<PwNode> sources: []
    property list<PwNode> streams: []

    readonly property PwNode sink: Pipewire.defaultAudioSink
    readonly property PwNode source: Pipewire.defaultAudioSource

    readonly property bool muted: !!sink?.audio?.muted
    readonly property real volume: sink?.audio?.volume ?? 0

    readonly property bool sourceMuted: !!source?.audio?.muted
    readonly property real sourceVolume: source?.audio?.volume ?? 0

    readonly property alias cava: cava
    readonly property alias beatTracker: beatTracker

    function setVolume(newVolume: real): void {
        if (sink?.ready && sink?.audio) {
            sink.audio.muted = false;
            sink.audio.volume = Math.max(0, Math.min(GlobalConfig.services.maxVolume, newVolume));
        }
    }

    function incrementVolume(amount: real): void {
        setVolume(volume + (amount || GlobalConfig.services.audioIncrement));
    }

    function decrementVolume(amount: real): void {
        setVolume(volume - (amount || GlobalConfig.services.audioIncrement));
    }

    function setSourceVolume(newVolume: real): void {
        if (source?.ready && source?.audio) {
            source.audio.muted = false;
            source.audio.volume = Math.max(0, Math.min(GlobalConfig.services.maxVolume, newVolume));
        }
    }

    function incrementSourceVolume(amount: real): void {
        setSourceVolume(sourceVolume + (amount || GlobalConfig.services.audioIncrement));
    }

    function decrementSourceVolume(amount: real): void {
        setSourceVolume(sourceVolume - (amount || GlobalConfig.services.audioIncrement));
    }

    function setAudioSink(newSink: PwNode): void {
        Pipewire.preferredDefaultAudioSink = newSink;
        if (newSink?.name)
            Quickshell.execDetached(["sh", "-c", 'for i in $(pactl list short sink-inputs 2>/dev/null | cut -f1); do pactl move-sink-input "$i" "$1" >/dev/null 2>&1; done', "move-sinks", newSink.name]);
    }

    function setAudioSource(newSource: PwNode): void {
        Pipewire.preferredDefaultAudioSource = newSource;
    }

    function cycleNextAudioOutput(): void {
        if (sinks.length === 0)
            return;

        let currentIndex = -1;
        for (let i = 0; i < sinks.length; i++) {
            if (sinks[i]?.id === sink?.id) {
                currentIndex = i;
                break;
            }
        }
        const nextIndex = (currentIndex + 1) % sinks.length;
        setAudioSink(sinks[nextIndex]);
    }

    function setStreamVolume(stream: PwNode, newVolume: real): void {
        if (stream?.ready && stream?.audio) {
            stream.audio.muted = false;
            stream.audio.volume = Math.max(0, Math.min(GlobalConfig.services.maxVolume, newVolume));
        }
    }

    function setStreamMuted(stream: PwNode, muted: bool): void {
        if (stream?.ready && stream?.audio) {
            stream.audio.muted = muted;
        }
    }

    function getStreamVolume(stream: PwNode): real {
        return stream?.audio?.volume ?? 0;
    }

    function getStreamMuted(stream: PwNode): bool {
        return !!stream?.audio?.muted;
    }

    function getStreamName(stream: PwNode): string {
        if (!stream)
            return Tr.trCtx("Unknown", "unknown audio stream");
        // Try application name first, then description, then name
        return stream.properties?.["application.name"] || stream.description || stream.name || Tr.trCtx("Unknown application", "unknown application audio stream");
    }

    function isHiddenStream(stream: PwNode): bool {
        if (!stream)
            return true;

        const name = getStreamName(stream).toLowerCase();
        const appName = (stream.properties?.["application.name"] ?? "").toLowerCase();
        const nodeName = (stream.name ?? "").toLowerCase();
        const binary = (stream.properties?.["application.process.binary"] ?? "").toLowerCase();
        const mediaName = (stream.properties?.["media.name"] ?? "").toLowerCase();

        const isInternal = name.includes("quickshell") || name.includes("caelestia")
            || appName.includes("quickshell") || appName.includes("caelestia")
            || nodeName.includes("quickshell") || nodeName.includes("caelestia")
            || binary.includes("quickshell") || binary.includes("caelestia");

        const isWallpaper = name.includes("wallpaper") || appName.includes("wallpaper")
            || nodeName.includes("wallpaper") || binary.includes("wallpaper")
            || name.includes("skwd") || appName.includes("skwd")
            || nodeName.includes("skwd") || binary.includes("skwd")
            || mediaName.includes(" - mpv") || (nodeName === "mpv" && binary !== "mpv");

        return isInternal || isWallpaper;
    }

    function playSound(sfx: SoundEffect, setting: bool): void {
        if (!GlobalConfig.audio.sounds.enabled || !setting)
            return;
        sfx.play();
    }

    function playNotification(): void {
        if (GlobalConfig.audio.sounds.enabled) {
            notificationSound.play();
        }
    }

    function playFocusEnd(): void {
        if (GlobalConfig.audio.sounds.enabled && GlobalConfig.focus.chime) {
            sfxFocusEnd.play();
        }
    }

    function playBreakEnd(): void {
        if (GlobalConfig.audio.sounds.enabled && GlobalConfig.focus.chime) {
            sfxBreakEnd.play();
        }
    }

    function playCameraClick(): void {
        playSound(sfxCameraClick, GlobalConfig.audio.sounds.cameraClick);
    }

    function playChargingStarted(): void {
        playSound(sfxChargingStarted, GlobalConfig.audio.sounds.chargingStarted);
    }

    function playEffectTick(): void {
        playSound(sfxEffectTick, GlobalConfig.audio.sounds.effectTick);
    }

    function playLock(): void {
        playSound(sfxLock, GlobalConfig.audio.sounds.lock);
    }

    function playUnlock(): void {
        playSound(sfxUnlock, GlobalConfig.audio.sounds.unlock);
    }

    function playLowBattery(): void {
        playSound(sfxLowBattery, GlobalConfig.audio.sounds.lowBattery);
    }

    function playVideoRecord(): void {
        playSound(sfxVideoRecord, GlobalConfig.audio.sounds.screenRecord);
    }

    function playVideoStop(): void {
        playSound(sfxVideoStop, GlobalConfig.audio.sounds.screenRecord);
    }

    function refreshNodes(): void {
        const newSinks = [];
        const newSources = [];
        const newStreams = [];

        for (const node of Pipewire.nodes.values) {
            if (!node.isStream) {
                if (node.isSink)
                    newSinks.push(node);
                else if (node.audio)
                    newSources.push(node);
            } else if (node.audio && !isHiddenStream(node)) {
                newStreams.push(node);
            }
        }

        root.sinks = newSinks;
        root.sources = newSources;
        root.streams = newStreams;
    }

    onSinkChanged: {
        if (!sink?.ready)
            return;

        const newSinkName = sink.description || sink.name || Tr.trCtx("Unknown device", "unknown audio device");

        if (previousSinkName && previousSinkName !== newSinkName && GlobalConfig.utilities.toasts.audioOutputChanged)
            Toaster.toast(Tr.tr("Audio output changed"), Tr.tr("Now using: %1").arg(newSinkName), "volume_up");

        previousSinkName = newSinkName;
    }

    onSourceChanged: {
        if (!source?.ready)
            return;

        const newSourceName = source.description || source.name || Tr.trCtx("Unknown device", "unknown audio device");

        if (previousSourceName && previousSourceName !== newSourceName && GlobalConfig.utilities.toasts.audioInputChanged)
            Toaster.toast(Tr.tr("Audio input changed"), Tr.tr("Now using: %1").arg(newSourceName), "mic");

        previousSourceName = newSourceName;
    }

    // Populate immediately: Pipewire.nodes may already be filled by the time this
    // lazily-loaded singleton is created, so onValuesChanged would never fire.
    Component.onCompleted: {
        refreshNodes();
        previousSinkName = sink?.description || sink?.name || Tr.trCtx("Unknown device", "unknown audio device");
        previousSourceName = source?.description || source?.name || Tr.trCtx("Unknown device", "unknown audio device");
    }

    Connections {
        function onValuesChanged(): void {
            root.refreshNodes();
        }

        target: Pipewire.nodes
    }

    // Always track the current defaults so volume/mute bind even if the lists
    // momentarily lag behind the default node.
    PwObjectTracker {
        objects: [root.sink, root.source, ...root.sinks, ...root.sources, ...root.streams].filter(n => n)
    }

    CavaProvider {
        id: cava

        bars: GlobalConfig.services.visualiserBars
    }

    BeatTracker {
        id: beatTracker
    }

    InternalIpc.Handler {
        function cycleOutput(): void {
            root.cycleNextAudioOutput();
        }

        function volumeUp(): void {
            root.incrementVolume();
        }

        function volumeDown(): void {
            root.decrementVolume();
        }

        target: "audio"
    }

    SoundEffect {
        id: sfxCameraClick

        source: Qt.resolvedUrl("../assets/sounds/camera_click.wav")
        volume: GlobalConfig.audio.sounds.sfxVolume
    }

    SoundEffect {
        id: sfxChargingStarted

        source: Qt.resolvedUrl("../assets/sounds/ChargingStarted.wav")
        volume: GlobalConfig.audio.sounds.sfxVolume
    }

    SoundEffect {
        id: sfxEffectTick

        source: Qt.resolvedUrl("../assets/sounds/Effect_Tick.wav")
        volume: GlobalConfig.audio.sounds.sfxVolume
    }

    SoundEffect {
        id: sfxLock

        source: Qt.resolvedUrl("../assets/sounds/Lock.wav")
        volume: GlobalConfig.audio.sounds.sfxVolume
    }

    SoundEffect {
        id: sfxUnlock

        source: Qt.resolvedUrl("../assets/sounds/Unlock.wav")
        volume: GlobalConfig.audio.sounds.sfxVolume
    }

    SoundEffect {
        id: sfxLowBattery

        source: Qt.resolvedUrl("../assets/sounds/LowBattery.wav")
        volume: GlobalConfig.audio.sounds.sfxVolume
    }

    SoundEffect {
        id: sfxVideoRecord

        source: Qt.resolvedUrl("../assets/sounds/VideoRecord.wav")
        volume: GlobalConfig.audio.sounds.sfxVolume
    }

    SoundEffect {
        id: sfxVideoStop

        source: Qt.resolvedUrl("../assets/sounds/VideoStop.wav")
        volume: GlobalConfig.audio.sounds.sfxVolume
    }

    SoundEffect {
        id: notificationSound

        source: Qt.resolvedUrl("../assets/sounds/notifications/" + GlobalConfig.audio.sounds.notificationSound)
        volume: GlobalConfig.audio.sounds.notificationVolume
    }

    SoundEffect {
        id: sfxFocusEnd

        source: Qt.resolvedUrl("../assets/sounds/notifications/" + GlobalConfig.focus.focusEndSound)
        volume: GlobalConfig.audio.sounds.notificationVolume
    }

    SoundEffect {
        id: sfxBreakEnd

        source: Qt.resolvedUrl("../assets/sounds/notifications/" + GlobalConfig.focus.breakEndSound)
        volume: GlobalConfig.audio.sounds.notificationVolume
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "volumeUp"
        description: "Increase volume"
        onPressed: root.incrementVolume()
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "volumeDown"
        description: "Decrease volume"
        onPressed: root.decrementVolume()
    }

    Connections {
        target: Recorder
        property bool wasRunning: Recorder.running

        function onRunningChanged(): void {
            if (Recorder.running && !wasRunning)
                root.playVideoRecord();
            else if (!Recorder.running && wasRunning)
                root.playVideoStop();
            wasRunning = Recorder.running;
        }
    }
}
