import QtQuick
import Quickshell

import "lv.js" as Lv
import "layout.js" as Layout
import "view.js" as ViewLib

// The QML-native lyric view: a port of ~/lyrics-viewer-cpp's lv::View. It owns the layout,
// the selection/exit state, the scroll animations and the per-line model; the lines paint
// themselves (LvLine → LvWord).
Item {
    id: root

    // ---- inputs (the widget's own data, unchanged) ----
    property var richLines: []
    property double currentTime: 0
    property bool playing: false
    property real playbackRate: 1
    property real anchor: 0.37
    property real lyricsScale: 1
    property real pointSize: 30
    property string fontFamily
    property int fontWeight: Font.Bold
    property color activeColor: "white"
    property color unsungColor: "#b4b4b4"
    property color glowColor: "white"
    property real glowStrength: 0.4

    // ---- derived ----
    readonly property real fontSize: Math.max(1, Math.round(pointSize * 4 / 3))
    property real now: 0
    property var lineModels: []
    property var blocksModel: []
    property int activeIndex: -1

    // The port's LyricStyle, at the defaults of style/preset.hpp (the "classic" theme).
    readonly property var style: ({
        rem: 10,
        font_rem: [[0, 3]],
        line_height: 1.333,
        letter_spacing_em: 0,
        line_padding_rem: 2.0,
        padding_inline: [0, 0],
        anchor: root.anchor,
        fill: "sweep",
        dim_alpha: 0.3,
        sung_color: "white",
        line_fade_secs: 0.33,
        rest_scale: 0.95,
        active_scale: 1.0,
        scale_secs: 0.166,
        glow_ratio: 1.2,
        glow_min_secs: 1.2,
        glow_rem: 0.8,
        glow_alpha: root.glowStrength,
        long_glow_alpha: root.glowStrength,
        glow_ease: null,
        sweep_lead: 0.1,
        sweep_ratio: 1.6,
        sweep_soft: null,
        sweep_end: null,
        exit_fade: null,
        sung_fade: null,
        scroll_secs: 0.75,
        scroll_ease: Lv.SCROLL_EASE,
        scroll_offset: 0.5,
        early_scroll: 0.54,
        word_gap_em: 0
    })

    // The engine's own model: richLines → lv::Lyrics (lines with parts in milliseconds).
    readonly property var lyrics: buildLyrics()

    function buildLyrics() {
        const out = [];
        for (let i = 0; i < richLines.length; i++) {
            const src = richLines[i];
            const line = {
                start: Math.round((src.time || 0) * 1000),
                dur: Math.round(((src.endTime || (src.time || 0) + 3) - (src.time || 0)) * 1000),
                text: src.text || "",
                instrumental: !!src.isInstrumental,
                parts: []
            };
            const groups = src.groups || [];
            for (let g = 0; g < groups.length; g++) {
                const group = groups[g];
                const syllables = group.syllables || [];
                if (syllables.length) {
                    for (let s = 0; s < syllables.length; s++) {
                        const syl = syllables[s];
                        line.parts.push({
                            start: Math.round((syl.start || 0) * 1000),
                            dur: Math.round(((syl.end || 0) - (syl.start || 0)) * 1000),
                            text: syl.text || ""
                        });
                    }
                } else {
                    line.parts.push({
                        start: Math.round((group.start || 0) * 1000),
                        dur: Math.round(((group.end || 0) - (group.start || 0)) * 1000),
                        text: group.text || ""
                    });
                }
                if (group.trailingSpace)
                    line.parts.push({ start: 0, dur: 0, text: " " });
            }
            out.push(line);
        }
        return out;
    }

    // Advances: one per code point, from the same font the items paint with. QML's shaper
    // would kern; the port's layout_text sums plain advances, so do the same.
    FontMetrics {
        id: metrics

        font.family: root.fontFamily
        font.pixelSize: root.fontSize
        font.weight: root.fontWeight
    }

    function measure(text) {
        return metrics.advanceWidth(text);
    }

    readonly property var engine: ViewLib.View ? new ViewLib.View(Lv, Layout) : null

    onLyricsChanged: if (engine) engine.reset()

    function step() {
        if (!engine || width <= 0)
            return;
        const out = engine.update({
            lines: lyrics,
            key: richLines.length ? (richLines[0].time + ":" + richLines.length + ":" + richLines[0].text) : "empty",
            t: currentTime,
            now: now,
            playing: playing,
            width: width,
            height: height,
            style: style,
            scale: lyricsScale,
            sizePx: fontSize,
            anchor: anchor,
            click: null,
            measure: measure
        });
        lineModels = out.blocks;
        blocksModel = engine.blocks;
        activeIndex = out.active;
        if (!out.animating)
            frame.running = false;
    }

    onCurrentTimeChanged: wake()
    onPlayingChanged: wake()
    onRichLinesChanged: wake()
    onWidthChanged: wake()

    function wake() {
        if (!frame.running)
            frame.running = true;
    }

    FrameAnimation {
        id: frame

        running: true
        onTriggered: {
            root.now += frameTime;
            root.step();
        }
    }

    Repeater {
        model: root.blocksModel

        delegate: LvLine {
            required property int index

            readonly property var lineModel: root.lineModels[index]

            visible: lineModel !== null && lineModel !== undefined
            width: root.width
            block: root.blocksModel[index]
            style: root.style
            songTime: root.currentTime + Lv.LINE_OFFSET
            lineY: lineModel ? lineModel.y : 0
            lineScale: lineModel ? lineModel.scale : 1
            lit: lineModel ? lineModel.lit : 0
            live: lineModel ? lineModel.selected : false
            rem: 10
            lineHeight: Math.max(1, Math.round(root.fontSize * 1.333))
            fontSize: root.fontSize
            fontFamily: root.fontFamily
            fontWeight: root.fontWeight
            letterSpacing: 0
            sungColor: root.activeColor
            unsungColor: root.unsungColor
            glowColor: root.glowColor
        }
    }
}
