pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import qs.components
import qs.services
import Caelestia.Scheme

Item {
    id: root

    property var groupData: ({})
    property real currentTime: 0
    property bool isLineActive: false
    property bool isLinePast: false
    // True while the line is animating out after it stopped being active.
    // lineExitAt is the playback time the line handed over to the next line.
    property bool lineExiting: false
    property real lineExitAt: -1
    property real lineExitLit: 1.0
    property string fontFamily: "Sans Serif"
    property real fontPointSize: 16
    property int fontWeight: Font.Bold
    property color activeColor: Colours.palette.primary
    property color unsungColor: Qt.alpha(Colours.palette.onSurface, 0.45)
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
    readonly property bool lineSynced: Boolean(groupData?.lineSynced ?? false)

    // CSS cubic-bezier evaluators, same solver as the reference viewer
    // (karaoke.rs Bezier::at: 8 Newton steps then bisection). Needed so the
    // letter wave, wobble and a dozen timings match the viewer's curves exactly.
    function bezierCurve(t: real, a: real, b: real): real {
        const u = 1.0 - t;
        return 3.0 * u * u * t * a + 3.0 * u * t * t * b + t * t * t;
    }
    function bezierSlope(t: real, a: real, b: real): real {
        const u = 1.0 - t;
        return 3.0 * u * u * a + 6.0 * u * t * (b - a) + 3.0 * t * t * (1.0 - b);
    }
    function bezier(x: real, x1: real, y1: real, x2: real, y2: real): real {
        if (x <= 0.0)
            return 0.0;
        if (x >= 1.0)
            return 1.0;
        let t = x;
        for (let i = 0; i < 8; i++) {
            const e = root.bezierCurve(t, x1, x2) - x;
            if (Math.abs(e) < 1e-6)
                return root.bezierCurve(t, y1, y2);
            const d = root.bezierSlope(t, x1, x2);
            if (Math.abs(d) < 1e-6)
                break;
            t = Math.max(0.0, Math.min(1.0, t - e / d));
        }
        let lo = 0.0;
        let hi = 1.0;
        t = x;
        for (let i = 0; i < 40; i++) {
            const v = root.bezierCurve(t, x1, x2);
            if (Math.abs(v - x) < 1e-6)
                break;
            if (v < x)
                lo = t;
            else
                hi = t;
            t = (lo + hi) * 0.5;
        }
        return root.bezierCurve(t, y1, y2);
    }
    function ease(x: real): real { return root.bezier(x, 0.25, 0.1, 0.25, 1.0) }
    function easeInOut(x: real): real { return root.bezier(x, 0.42, 0.0, 0.58, 1.0) }
    function easeOut(x: real): real { return root.bezier(x, 0.0, 0.0, 0.58, 1.0) }

    readonly property real wordDur: Math.max(endTime - startTime, 0.0)
    readonly property real elapsed: currentTime - startTime
    readonly property real sweepP: {
        if (wordDur <= 0.0)
            return 1.0;
        return Math.max(0.0, Math.min(1.0, (elapsed + wordDur * 0.1) / (wordDur * 1.6)));
    }
    // The viewer's swipe ramp: gradient edges run -0.2..-0.1 → 1.4..1.5 in
    // word-width fractions over 1.6× the word's duration, 10 % ahead of it.
    readonly property real sweepStart: -0.2 + 1.6 * sweepP
    readonly property real sweepEnd: -0.1 + 1.6 * sweepP
    // Line-synced words carry no duration: the viewer fades the lit copy in over
    // `line_fade_secs` (0.33 s) with `ease` instead of sweeping. Mixing the ink
    // stands in for its dim+lit layers.
    readonly property real lineSyncedFade: {
        if (!lineSynced)
            return 1.0;
        if (elapsed <= 0.0)
            return 0.0;
        return root.ease(Math.min(1.0, elapsed / 0.33));
    }
    readonly property real litMix: lineSynced ? lineSyncedFade : 1.0
    readonly property bool isSweeping: isLineActive && !isLinePast && !GameMode.enabled && !lineSynced && elapsed >= 0.0 && sweepP < 1.0

    function mixColor(c1: color, c2: color, t: real): color {
        const k = Math.max(0.0, Math.min(1.0, t));
        return Qt.rgba(c1.r + (c2.r - c1.r) * k, c1.g + (c2.g - c1.g) * k, c1.b + (c2.b - c1.b) * k, c1.a + (c2.a - c1.a) * k);
    }
    // Line exit: words that had already started when the line handed over keep
    // their illuminated state; the lit layer fades over 0.5 s with the viewer's
    // EASE curve (`lineExitLit`) while the resting unsung layer stays beneath.
    // Words never reached stay unsung, matching the viewer's exit branch
    // (`exit_t < w.start` -> none). Snapshotting against the handover time,
    // rather than the line's endTime, prevents a finished line from snapping
    // to the unsung tone during the gap before the next line starts.
    readonly property bool wasLitAtExit: lineExiting && lineExitAt >= 0.0 && startTime <= lineExitAt
    readonly property color currentColor: {
        if (isLineActive && elapsed >= 0.0) {
            if (lineSynced)
                return mixColor(unsungColor, activeColor, litMix);
            return activeColor;
        }
        if (wasLitAtExit)
            return mixColor(unsungColor, activeColor, lineExitLit);
        return unsungColor;
    }

    // ---- wobble: the reference viewer's group pop (`wobble` in lyrics-viewer's
    // karaoke.rs, peak (0.05 em, 1.025), wobble_secs 1.0). Inline groups longer
    // than 20 characters don't wobble; timing runs through cubic-bezier(). 
    readonly property real wobbleSecs: 1.0
    readonly property bool wobbles: Array.from(wordStr).length <= 20
    readonly property var wobble: {
        const e = root.elapsed;
        if (!wobbles || !isLineActive || isLinePast || GameMode.enabled || e < 0.0 || e >= wobbleSecs)
            return { tx: 0.0, sx: 1.0 };
        const p = root.ease(e / wobbleSecs);
        if (p < 0.125) {
            const k = p / 0.125;
            return { tx: 0.05 * k, sx: 1.0 + 0.025 * k };
        }
        if (p < 0.75) {
            const k = root.easeInOut((p - 0.125) / 0.625);
            return { tx: 0.05 - 0.05 * k, sx: 1.025 - 0.025 * k };
        }
        return { tx: 0.0, sx: 1.0 };
    }
    readonly property real em: fontPointSize * 1.333
    readonly property real wobbleX: wobble.tx * em
    readonly property real wobbleScaleX: wobble.sx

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
        if (/[\u0590-\u08FF\u1800-\u18AF\uFB1D-\uFDFF\uFE70-\uFEFF]/.test(s))
            return [];
        return Array.from(s);
    }
    readonly property bool splitLetters: chars.length > 0

    function letterWave(i: int): var {
        const n = chars.length;
        const d = wordDur;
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
        const e = root.elapsed;
        if (e < 0.0)
            return { lift: 0.0, scale: 1.0 };
        const w = letterWave(i);
        const pp = (e - w[0]) / Math.max(w[1], 0.001);
        if (pp < 0.0)
            return { lift: 0.0, scale: 1.0 };
        const p = Math.min(pp, 1.0);
        const peak = longWord ? waveEmphasis : 1.0;
        if (p < 0.4) {
            const k = root.easeInOut(p / 0.4);
            return { lift: waveCrest * k, scale: 1.0 + (peak - 1.0) * k };
        }
        const k = root.easeOut((p - 0.4) / 0.6);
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

    readonly property real glyphWidth: wordMetrics.advanceWidth(wordStr)
    implicitWidth: glyphWidth + 2 + (trailingSpace ? Math.max(0, trailingGapPx - 1) : 0)
    implicitHeight: measureWord.implicitHeight
    width: implicitWidth
    height: implicitHeight

    FontMetrics {
        id: wordMetrics

        font.family: root.fontFamily
        font.pointSize: root.fontPointSize
        font.weight: root.fontWeight
        font.variableAxes: ({})
    }

    StyledText {
        id: measureWord

        visible: false
        text: root.wordStr
        font.family: root.fontFamily
        font.pointSize: root.fontPointSize
        font.weight: root.fontWeight
        font.italic: root.isBackground
        font.variableAxes: ({})
        leftPadding: 1
        rightPadding: root.isBackground ? 3 : 1
        topPadding: 1
        bottomPadding: 1
    }

    Item {
        id: wordBox

        width: root.implicitWidth
        height: root.implicitHeight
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

        // Whole-word fallback for bidi/joining scripts: one gradient across the word.
        layer.enabled: root.isSweeping && !root.splitLetters && width > 0 && height > 0
        layer.smooth: true
        layer.effect: ShaderEffect {
            property var source: null
            property real progress: root.sweepP
            property real feather: 0.08
            // Map the gradient's word-width fractions into this painted box's
            // coordinate space (painted box adds 1 px padding on each side).
            property real xs: (1.0 + root.sweepStart * root.glyphWidth) / Math.max(1.0, wordBox.width)
            property real xe: (1.0 + root.sweepEnd * root.glyphWidth) / Math.max(1.0, wordBox.width)
            property real cuts: 1.0
            property real glowBoost: 0.0
            property color activeColor: root.activeColor
            property color unsungColor: root.unsungColor
            property color glowColor: root.glowColor

            blending: true
            fragmentShader: Qt.resolvedUrl("../../../assets/shaders/karaokeword.frag.qsb")
        }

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
                font.variableAxes: ({})
                topPadding: 1
                bottomPadding: 1
                color: root.currentColor
                layer.enabled: root.isSweeping && width > 0 && height > 0
                layer.smooth: true
                layer.effect: ShaderEffect {
                    property var source: null
                    property real progress: root.sweepP
                    property real feather: 0.08
                    // Viewer gradient in letter-index space: X = letter + x/width,
                    // thresholds at sweepStart×letters .. sweepEnd×letters.
                    property real xs: root.sweepStart * root.chars.length - index
                    property real xe: root.sweepEnd * root.chars.length - index
                    property real cuts: 1.0
                    property real glowBoost: 0.0
                    property color activeColor: root.activeColor
                    property color unsungColor: root.unsungColor
                    property color glowColor: root.glowColor

                    blending: true
                    fragmentShader: Qt.resolvedUrl("../../../assets/shaders/karaokeword.frag.qsb")
                }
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
            font.variableAxes: ({})
            leftPadding: 1
            rightPadding: root.isBackground ? 3 : 1
            topPadding: 1
            bottomPadding: 1
            // Sweep highlight and post-sweep appearance are separate states: the word is
            // painted opaque activeColor while the band crosses it and stays lit for the
            // rest of its active line, then falls back to the plain unsung tone once the
            // line is past (a translucent source would be multiplied twice by the shader).
            color: root.currentColor

            Behavior on color {
                enabled: false
            }
        }
    }
}
