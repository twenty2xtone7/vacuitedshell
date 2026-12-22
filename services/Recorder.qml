pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import qs.services

Singleton {
    id: root

    readonly property alias running: props.running
    readonly property alias paused: props.paused
    readonly property alias elapsed: props.elapsed
    property bool available: false
    property bool availChecked: false
    property bool pendingStart: false
    property int refCount: 0
    property bool needsStart
    property list<string> startArgs
    property bool needsPause
    property bool stopping: false
    property bool stopSent: false
    property int stopTries: 0

    function start(extraArgs = []): void {
        if (!root.available) {
            // The Recorder singleton is created lazily by the first radial action, so
            // its availability probe is still running on that click. Queue the start
            // and decide when the probe exits instead of telling the user to install
            // a tool that is already there.
            if (!root.availChecked) {
                root.pendingStart = true;
                root.startArgs = extraArgs;
                return;
            }
            Toaster.toast(qsTr("Screen recorder unavailable"), qsTr("Install gpu-screen-recorder to record the screen"), "videocam_off");
            return;
        }
        needsStart = true;
        startArgs = extraArgs;
        checkProc.running = true;
    }

    function stop(): void {
        // Keep `running` true until the recorder process is actually gone, and ignore
        // repeat clicks while that happens. The old path fired the CLI stop and flipped
        // the shell state to stopped immediately, so the first stop click could be lost
        // while the recorder still existed and the second click was needed.
        if (root.stopping || !props.running)
            return;
        root.stopping = true;
        root.stopSent = false;
        root.stopTries = 0;
        stopTimer.start();
    }

    function togglePause(): void {
        needsPause = true;
        checkProc.running = true;
    }

    PersistentProperties {
        id: props

        property bool running: false
        property bool paused: false
        property real elapsed: 0 // Might get too large for int

        reloadableId: "recorder"
    }

    Process {
        id: availProc

        running: true
        command: ["sh", "-c", "command -v gpu-screen-recorder >/dev/null 2>&1"]
        onExited: code => {
            root.available = (code === 0);
            root.availChecked = true;
            if (root.pendingStart) {
                root.pendingStart = false;
                if (root.available)
                    root.start(root.startArgs);
                else
                    Toaster.toast(qsTr("Screen recorder unavailable"), qsTr("Install gpu-screen-recorder to record the screen"), "videocam_off");
            }
        }
    }

    Process {
        id: checkProc

        running: true
        command: ["pidof", "gpu-screen-recorder"]
        onExited: code => {
            const running = code === 0;

            // All CLI invocations are detached: an attached child inherits the
            // shell's stdin pipe (which made slurp hang invisibly forever) and
            // `caelestia record` blocks on its toasts / region selection, which
            // would serialize every later command behind it.
            if (running && root.needsPause) {
                Quickshell.execDetached(["caelestia", "record", "-p"]);
                props.paused = !props.paused;
            } else if (!running && root.needsStart) {
                Quickshell.execDetached(["caelestia", "record", ...root.startArgs]);
                props.running = true;
                props.paused = false;
                props.elapsed = 0;
                Audio.playVideoRecord();
            } else if (running !== props.running) {
                // The recording was started/stopped outside the shell (e.g. via
                // keybind), or a region selection is pending/was cancelled
                props.running = running;
                props.paused = false;
                props.elapsed = 0;
            }

            root.needsStart = false;
            root.needsPause = false;
        }
    }

    Timer {
        id: stopTimer

        interval: 150
        onTriggered: stopCheck.running = true
    }

    Process {
        id: stopCheck

        command: ["pidof", "gpu-screen-recorder"]
        onExited: code => {
            if (!root.stopping)
                return;
            if (code === 0) {
                // Still alive: ask the CLI to stop once, then keep polling until the
                // process is really gone (the CLI waits for the file to be finalized).
                if (!root.stopSent) {
                    root.stopSent = true;
                    Quickshell.execDetached(["caelestia", "record"]);
                }
                if (++root.stopTries > 200) {
                    root.stopping = false;
                    return;
                }
                stopTimer.restart();
                return;
            }
            // A pending start may not have spawned the recorder yet: give it a few
            // ticks before declaring the stop complete.
            if (!root.stopSent && ++root.stopTries <= 20) {
                stopTimer.restart();
                return;
            }
            root.stopping = false;
            stopTimer.stop();
            props.running = false;
            props.paused = false;
            props.elapsed = 0;
            Audio.playVideoStop();
        }
    }


    // Only poll while something is showing the state, i.e. the utilities drawer is open
    Timer {
        interval: 1000
        running: root.refCount > 0
        repeat: true
        triggeredOnStart: true

        onTriggered: checkProc.running = true
    }

    Connections {
        enabled: props.running && !props.paused
        function onSecondsChanged(): void {
            props.elapsed++;
        }

        target: Time
    }
}
