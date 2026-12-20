import QtQuick

import "lv.js" as Lv

// One block: its resting and lit words, scaled about its own centre the way the port scales
// every line about (rect.centerX, y + height/2) — which is why the two layers never drift
// apart (the "ghost" bug in PORT.md 7.2).
Item {
    id: line

    property var block: null
    property var style: ({})
    property real songTime: 0
    property real lineY: 0
    property real lineScale: 1
    property real lit: 0
    property real rem: 10
    property real lineHeight: 40
    property real fontSize: 40
    property var fontFamily: undefined
    property int fontWeight: Font.Bold
    property real letterSpacing: 0
    property color sungColor: "white"
    property color unsungColor: "white"
    property color glowColor: "white"
    property bool live: false

    y: lineY
    height: block ? block.height : 0
    transform: Scale {
        origin.x: line.width / 2
        origin.y: line.height / 2
        xScale: line.lineScale
        yScale: line.lineScale
    }

    // Geometry only: one entry per painted row, so a wrapped line keeps the port's rows.
    readonly property var rows: buildRows()

    function buildRows() {
        if (!block || !block.words)
            return [];
        const out = [];
        const lh = lineHeight;
        for (let i = 0; i < block.words.length; i++) {
            const w = block.words[i];
            const g = w.galley;
            if (!g || !g.rows.length) {
                out.push({ text: w.text, x: w.x, y: w.y, width: w.w, rowHeight: lh, word: w });
                continue;
            }
            for (let r = 0; r < g.rows.length; r++) {
                const row = g.rows[r];
                let text = "";
                for (let k = 0; k < row.glyphs.length; k++)
                    text += String.fromCodePoint(row.glyphs[k].cp);
                out.push({
                    text: text,
                    x: w.x,
                    y: w.y + r * lh,
                    width: Math.max(1, row.width),
                    rowHeight: lh,
                    word: w
                });
            }
        }
        return out;
    }

    // What this row's word looks like this frame (word_look + the line's own light).
    function lookAt(row) {
        const sweepEnd = (style && style.sweep_end) ? style.sweep_end : [Lv.SWIPE_START[1], Lv.SWIPE_END[1]];
        if (!live || lit <= 0.0001)
            return { opacity: 0, start: Lv.SWIPE_START[0], end: Lv.SWIPE_END[0], glow: 0, glowAlpha: 0 };
        const look = Lv.wordLook(row.word, line.songTime, style, sweepEnd, block.start, true, line.rem);
        return {
            opacity: look.opacity,
            start: look.start,
            end: look.end,
            glow: look.glow,
            glowAlpha: look.glowAlpha
        };
    }

    Repeater {
        model: line.rows

        delegate: LvWord {
            required property var modelData

            readonly property var look: line.lookAt(modelData)

            x: modelData.x
            y: modelData.y
            width: modelData.width
            text: modelData.text
            textWidth: modelData.width
            rowHeight: modelData.rowHeight
            fontSize: line.fontSize
            fontFamily: line.fontFamily
            fontWeight: line.fontWeight
            letterSpacing: line.letterSpacing
            sungColor: line.sungColor
            unsungColor: line.unsungColor
            glowColor: line.glowColor
            // The sweep cuts live in the word's own box: start and end are fractions of it.
            xs: look.start * modelData.width
            xe: look.end * modelData.width
            lit: look.opacity * line.lit
            dimAlpha: line.style && line.style.dim_alpha !== undefined ? line.style.dim_alpha : 0.3
            glowAlpha: look.glowAlpha
            glowRadius: look.glow
            lineScale: line.lineScale
        }
    }
}
