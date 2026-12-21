pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import qs.components
import qs.services

Item {
    id: root

    property var groupData: ({})
    property real currentTime: 0
    property bool isLineActive: false
    property bool isLinePast: false
    property string fontFamily: "Sans Serif"
    property real fontPointSize: 16
    property int fontWeight: Font.Bold
    property color activeColor: Colours.palette.m3primary
    property color unsungColor: Qt.alpha(Colours.palette.m3onSurface, 0.45)
    property color glowColor: activeColor
    property real glowBoost: 0.4
    property bool wordLiftEnabled: true
    property real lyricsScale: 1.0
    property real trailingGapPx: 0
    property bool isBackground: false

    readonly property string wordStr: String(groupData?.text ?? "")
    readonly property real startTime: Number(groupData?.start ?? 0)
    readonly property real endTime: Number(groupData?.end ?? startTime)
    readonly property bool trailingSpace: Boolean(groupData?.trailingSpace ?? false)
    readonly property var syllables: groupData?.syllables ?? []

    readonly property real progress: {
        if (isLinePast)
            return 1.0;
        if (!isLineActive)
            return 0.0;
        if (currentTime <= startTime)
            return 0.0;
        if (currentTime >= endTime)
            return 1.0;

        if (syllables && syllables.length > 1) {
            let totalWeight = 0;
            let doneWeight = 0;
            for (let i = 0; i < syllables.length; i++) {
                const syl = syllables[i];
                const w = Math.max(1, String(syl?.text ?? "").length);
                const sStart = Number(syl?.start ?? startTime);
                const sEnd = Number(syl?.end ?? sStart);
                totalWeight += w;
                if (currentTime >= sEnd) {
                    doneWeight += w;
                } else if (currentTime > sStart) {
                    const sDur = sEnd - sStart;
                    const frac = sDur > 0.001 ? Math.max(0.0, Math.min(1.0, (currentTime - sStart) / sDur)) : 1.0;
                    doneWeight += w * frac;
                }
            }
            return totalWeight > 0 ? Math.max(0.0, Math.min(1.0, doneWeight / totalWeight)) : 0.0;
        }

        const dur = endTime - startTime;
        if (dur <= 0.001)
            return currentTime >= startTime ? 1.0 : 0.0;
        return Math.max(0.0, Math.min(1.0, (currentTime - startTime) / dur));
    }

    readonly property bool isSweeping: isLineActive && !GameMode.enabled && progress > 0.002 && progress < 0.998

    // ---- wobble: the reference viewer's group pop (`wobble` in lyrics-viewer's
    // karaoke.rs, peak (0.05 em, 1.025), wobble_secs 1.0). At the word's stamp it kicks
    // sideways and widens, ramping in over the first 12.5 % and easing back by 75 %.
    readonly property real wobbleSecs: 1.0
    readonly property real wobbleP: {
        if (!isLineActive || isLinePast || GameMode.enabled)
            return 1.0;
        const e = currentTime - startTime;
        if (e <= 0.0)
            return 0.0;
        return Math.min(1.0, e / wobbleSecs);
    }
    // The reference eases with cubic-bezier(0.42, 0, 0.58, 1); smoothstep is the same
    // shape to the eye and needs no solver here.
    readonly property real wobbleK: {
        const p = wobbleP;
        if (p <= 0.0 || p >= 0.75)
            return 0.0;
        if (p < 0.125)
            return p / 0.125;
        const q = (p - 0.125) / 0.625;
        return 1.0 - q * q * (3.0 - 2.0 * q);
    }
    readonly property real em: fontPointSize * 1.333
    readonly property real wobbleX: 0.05 * em * wobbleK
    readonly property real wobbleScaleX: 1.0 + 0.025 * wobbleK

    // ---- letter wave: each letter crests as the sweep reaches it and settles after
    // (`letter_waves` / `letter_float`, wave.secs 0.9, crest 0.05 em, settle 0.02 em,
    // emphasis 1.11 for words held over 1.5 s). Joining and bidi scripts stay whole.
    readonly property real waveSecs: 0.9
    readonly property real waveCrest: 0.05
    readonly property real waveSettle: 0.02
    readonly property real waveEmphasis: 1.11
    readonly property bool longWord: (endTime - startTime) > 1.5
    readonly property var chars: {
        const s = wordStr;
        if (!s)
            return [];
        if (/[\u0590-\u08FF\uFB1D-\uFDFF\uFE70-\uFEFF]/.test(s))
            return [];
        const a = Array.from(s);
        return a.length > 1 ? a : [];
    }
    readonly property bool splitLetters: chars.length > 0

    function letterWave(i: int): var {
        const n = chars.length;
        const d = Math.max(endTime - startTime, 0.0);
        const sd = d * 1.6;
        const lead = d * 0.1;
        const rise = waveSecs * 0.4;
        if (sd <= 0.0)
            return [0.0, waveSecs];
        const begin = Math.max(0.0, Math.min(sd, d * (i / n + 0.1)));
        const finish = Math.max(0.0, Math.min(sd, d * ((i + 1) / n + 0.2)));
        const dur = Math.max(finish - begin, 0.001);
        const touched = begin - lead;
        const lit = touched + dur;
        if (lit - rise > touched)
            return [touched, (lit - touched) / 0.4];
        return [lit - rise, waveSecs];
    }

    function letterLook(i: int): var {
        if (!isLineActive || isLinePast || GameMode.enabled)
            return { lift: 0.0, scale: 1.0 };
        const e = currentTime - startTime;
        if (e < 0.0)
            return { lift: 0.0, scale: 1.0 };
        const w = letterWave(i);
        const p = Math.min(1.0, (e - w[0]) / Math.max(w[1], 0.001));
        if (p <= 0.0)
            return { lift: 0.0, scale: 1.0 };
        const peak = longWord ? waveEmphasis : 1.0;
        if (p < 0.4) {
            const t = p / 0.4;
            const k = t * t * (3.0 - 2.0 * t);
            return { lift: waveCrest * k, scale: 1.0 + (peak - 1.0) * k };
        }
        const t = (p - 0.4) / 0.6;
        const k = 1.0 - (1.0 - t) * (1.0 - t);
        return {
            lift: waveCrest + (waveSettle - waveCrest) * k,
            scale: peak + (1.0 - peak) * k
        };
    }

    readonly property var letterXs: {
        const out = [];
        if (!splitLetters)
            return out;
        let pre = "";
        for (let i = 0; i < chars.length; i++) {
            out.push(wordMetrics.advanceWidth(pre));
            pre += chars[i];
        }
        return out;
    }

    readonly property real wordLiftY: {
        if (!wordLiftEnabled || !isLineActive || isLinePast || GameMode.enabled)
            return 0;
        if (currentTime <= startTime)
            return 0;
        // Analytic per-frame curve (as the viewer does for its rise): ease up while the
        // word is being sung, then settle over 0.18 s once it ends. No property
        // animation, so there is no stepped or springy jump at the end of a word.
        const dur = Math.max(0.001, endTime - startTime);
        const p = Math.min(1.0, (currentTime - startTime) / dur);
        const up = p * p * (3.0 - 2.0 * p);
        const over = Math.max(0.0, currentTime - endTime);
        const settle = Math.min(1.0, over / 0.18);
        const settleE = 1.0 - (1.0 - settle) * (1.0 - settle);
        const amp = 2.8 + (1.0 - 2.8) * settleE;
        return -amp * up * lyricsScale;
    }
    readonly property real sweepScale: {
        if (!wordLiftEnabled || !isLineActive || isLinePast || GameMode.enabled)
            return 1.0;
        if (currentTime <= startTime)
            return 1.0;
        const dur = Math.max(0.001, endTime - startTime);
        const p = Math.min(1.0, (currentTime - startTime) / dur);
        // Smooth in/out swell across the sung word instead of a hard 1.032 step.
        const swell = Math.sin(Math.PI * p);
        return 1.0 + 0.032 * swell * swell;
    }

    implicitWidth: wordMetrics.advanceWidth(wordStr) + 2 + (trailingSpace ? Math.max(0, trailingGapPx - 1) : 0)
    implicitHeight: measureWord.implicitHeight
    width: implicitWidth
    height: implicitHeight

    FontMetrics {
        id: wordMetrics

        font.family: root.fontFamily
        font.pointSize: root.fontPointSize
        font.weight: root.fontWeight
    }

    StyledText {
        id: measureWord

        visible: false
        text: root.wordStr
        font.family: root.fontFamily
        font.pointSize: root.fontPointSize
        font.weight: root.fontWeight
        font.italic: root.isBackground
        leftPadding: 1
        rightPadding: root.isBackground ? 3 : 1
        topPadding: 1
        bottomPadding: 1
    }

    Item {
        id: wordBox

        y: root.wordLiftY
        width: root.implicitWidth
        height: root.implicitHeight
        scale: root.sweepScale
        transformOrigin: Item.Center
        transform: [
            Translate {
                x: root.wobbleX
            },
            Scale {
                origin.x: wordBox.width / 2
                yScale: 1.0
                xScale: root.wobbleScaleX
            }
        ]

        // Per-letter row: lets each letter bob and swell on its own wave.
        Repeater {
            model: root.splitLetters ? root.chars.length : 0

            StyledText {
                id: letterText

                required property int index

                readonly property var look: root.letterLook(index)

                x: 1 + (root.letterXs[index] ?? 0)
                text: root.chars[index]
                renderType: Text.QtRendering
                font.family: root.fontFamily
                font.pointSize: root.fontPointSize
                font.weight: root.fontWeight
                font.italic: root.isBackground
                topPadding: 1
                bottomPadding: 1
                color: (root.isLineActive && (root.isSweeping || root.progress >= 0.998)) ? root.activeColor : root.unsungColor
                transform: [
                    Translate {
                        y: -(letterText.look.lift ?? 0) * root.em
                    },
                    Scale {
                        origin.x: letterText.implicitWidth / 2
                        origin.y: letterText.implicitHeight / 2
                        xScale: letterText.look.scale ?? 1
                        yScale: letterText.look.scale ?? 1
                    }
                ]

                Behavior on color {
                    enabled: false
                }
            }
        }

        // Whole-word fallback for bidi/joining scripts and single-letter words.
        StyledText {
            id: wordText

            visible: !root.splitLetters
            text: root.wordStr
            renderType: Text.QtRendering
            font.family: root.fontFamily
            font.pointSize: root.fontPointSize
            font.weight: root.fontWeight
            font.italic: root.isBackground
            leftPadding: 1
            rightPadding: root.isBackground ? 3 : 1
            topPadding: 1
            bottomPadding: 1
            // Sweep highlight and post-sweep appearance are separate states: the word is
            // painted opaque activeColor while the band crosses it and stays lit for the
            // rest of its active line, then falls back to the plain unsung tone once the
            // line is past (a translucent source would be multiplied twice by the shader).
            color: (root.isLineActive && (root.isSweeping || root.progress >= 0.998)) ? root.activeColor : root.unsungColor

            Behavior on color {
                enabled: false
            }
        }

        layer.enabled: root.isSweeping && wordBox.width > 0 && wordBox.height > 0
        layer.smooth: true
        layer.effect: ShaderEffect {
            property var source: null
            property real progress: root.progress
            property real feather: Math.max(0.06, Math.min(0.24, 14.0 / Math.max(24.0, wordBox.width)))
            // The shader also declares an explicit cut band for callers that pass ramp
            // fractions; this renderer drives the sweep by progress, so keep cuts off.
            property real xs: 0.0
            property real xe: 1.0
            property real cuts: 0.0
            property real glowBoost: root.isBackground ? root.glowBoost * 0.5 : root.glowBoost
            property color activeColor: root.activeColor
            property color unsungColor: root.unsungColor
            property color glowColor: root.glowColor

            blending: true
            fragmentShader: Qt.resolvedUrl("../../../assets/shaders/karaokeword.frag.qsb")
        }
    }
}
