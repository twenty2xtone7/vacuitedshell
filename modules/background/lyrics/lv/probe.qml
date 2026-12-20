import QtQuick
import Quickshell
import Quickshell.Wayland

// Smoke test for the QML port: builds the view, steps it, and reports what it produced.
//   qs -p modules/background/lyrics/lv/probe.qml
PanelWindow {
    id: probe

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    color: "#101014"

    LvLyrics {
        id: view

        anchors.fill: parent
        anchors.margins: 60
        richLines: [
            {
                time: 0.0,
                endTime: 3.0,
                text: "Feel the rhythm moving through the night",
                isWordSynced: true,
                groups: [
                    { text: "Feel", start: 0.15, end: 0.60, trailingSpace: true, syllables: [{ text: "Feel", start: 0.15, end: 0.60 }] },
                    { text: "the", start: 0.60, end: 0.90, trailingSpace: true, syllables: [{ text: "the", start: 0.60, end: 0.90 }] },
                    { text: "rhythm", start: 0.90, end: 1.55, trailingSpace: true, syllables: [{ text: "rhythm", start: 0.90, end: 1.55 }] },
                    { text: "moving", start: 1.55, end: 2.35, trailingSpace: true, syllables: [{ text: "moving", start: 1.55, end: 2.35 }] },
                    { text: "through", start: 2.35, end: 2.75, trailingSpace: true, syllables: [{ text: "through", start: 2.35, end: 2.75 }] },
                    { text: "the", start: 2.75, end: 2.95, trailingSpace: true, syllables: [{ text: "the", start: 2.75, end: 2.95 }] },
                    { text: "night", start: 2.95, end: 3.25, trailingSpace: false, syllables: [{ text: "night", start: 2.95, end: 3.25 }] }
                ]
            },
            { time: 3.0, endTime: 6.0, text: "every heartbeat is a drum", isWordSynced: false, groups: [] },
            { time: 6.0, endTime: 9.0, text: "and the city sings along", isWordSynced: false, groups: [] }
        ]
        currentTime: 1.2
        playing: true
        pointSize: 30
        fontFamily: "Rubik"
        fontWeight: Font.Bold
        activeColor: "#ffd166"
        unsungColor: "#8892a6"
        glowColor: "#ff8c42"
        glowStrength: 0.6
        lyricsScale: 1
    }

    Timer {
        interval: 600
        running: true
        onTriggered: {
            const lines = view.lyrics;
            console.log("PROBE lines=" + lines.length + " models=" + (view.lineModels ? view.lineModels.length : -1)
                        + " active=" + view.activeIndex);
            if (lines.length > 0 && lines[0].parts) {
                let parts = 0;
                for (let i = 0; i < lines[0].parts.length; i++) parts++;
                console.log("PROBE first line parts=" + parts + " text='" + lines[0].text + "'");
            }
            if (view.lineModels && view.lineModels[0]) {
                const m = view.lineModels[0];
                console.log("PROBE model0 y=" + m.y.toFixed(1) + " scale=" + m.scale.toFixed(3) + " lit=" + m.lit.toFixed(3) + " selected=" + m.selected);
            }
            // The pixels, without a compositor: render the item into a texture.
            let kids = view.children ? view.children.length : -1;
            let geometry = "";
            if (view.children && view.children.length > 1) {
                for (let i = 0; i < view.children.length; i++) {
                    const c = view.children[i];
                    if (c.block !== undefined) {
                        geometry += " [line w=" + c.width + " h=" + c.height + " vis=" + c.visible
                                  + " rows=" + (c.rows ? c.rows.length : -1) + "]";
                        break;
                    }
                }
            }
            console.log("PROBE children=" + kids + geometry);
            view.grabToImage(function (result) {
                const ok = result.saveToFile("/home/twenty2xtone/.hermes/cache/scratch/lv-grab.png");
                console.log("PROBE grab saved=" + ok + " size=" + result.width + "x" + result.height);
                Qt.quit();
            });
        }
    }
}
