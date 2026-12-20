pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import qs.components
import qs.services

// One word of a line, lit letter by letter.
//
// The word is drawn twice: the resting copy in the unsung colour, and a lit copy on top
// that is revealed from the left. The band that does the revealing travels over 1.6x the
// word's duration, starting 10 % of it early (ytm-rs src/ui/karaoke.rs SWIPE_LEAD /
// SWIPE_DURATION), so neighbouring words overlap instead of lighting strictly in turn.
// Inside the word the band passes one cell at a time -- a syllable for the sources that
// time them, a character otherwise -- and each cell rises and swells as it is lit.
//
// The structure never changes while a word is being sung: cells are decided by the word
// itself, and the lit copy is a plain clipped Text with an opacity (no per-cell render
// target, no layer toggling), which is what keeps it from flickering.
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
    // Passed by the callers; the sweep is driven by the word's own times.
    property real prevEnd: startTime
    property real nextStart: endTime
    property bool isFirstWord: false
    property bool isLastWord: false

    // Never dim a word that has just been sung: an accent darker than plain text keeps
    // onSurface contrast instead.
    readonly property real accentLuminance: 0.2126 * activeColor.r + 0.7152 * activeColor.g + 0.0722 * activeColor.b
    readonly property real plainLuminance: 0.2126 * Colours.palette.m3onSurface.r + 0.7152 * Colours.palette.m3onSurface.g + 0.0722 * Colours.palette.m3onSurface.b
    readonly property color sungColor: accentLuminance >= plainLuminance ? activeColor : Qt.alpha(Colours.palette.m3onSurface, 1.0)

    readonly property string wordStr: String(groupData?.text ?? "")
    readonly property real startTime: Number(groupData?.start ?? 0)
    readonly property real endTime: Number(groupData?.end ?? startTime)
    readonly property bool trailingSpace: Boolean(groupData?.trailingSpace ?? false)
    // A word of a line that has no word timing: it fades in at its own stamp and then
    // rests, which is how the reference lights a line-only lyric.
    readonly property bool lineSynced: Boolean(groupData?.lineSynced ?? false)
    readonly property real lineFadeSecs: 0.33
    readonly property var syllables: groupData?.syllables ?? []
    readonly property real dur: Math.max(0.001, endTime - startTime)

    // ---- the sweep: p runs 0..1 over 1.6x the word's duration, starting 10 % of the
    // duration early. The word is half lit when it is sung, fully lit half a word-length
    // after it ends.
    readonly property real swipeLead: 0.1
    readonly property real swipeRatio: 1.6

    readonly property real lineFadeP: {
        if (isLinePast)
            return 1.0;
        if (!isLineActive)
            return 0.0;
        const e = currentTime - startTime;
        if (e <= 0.0)
            return 0.0;
        return Math.min(1.0, easeOut(e / lineFadeSecs));
    }

    readonly property real sweepP: {
        if (isLinePast)
            return 1.0;
        if (!isLineActive)
            return 0.0;
        const e = currentTime - startTime;
        // Nothing is lit before the word starts; the 10 % lead is a head start on the
        // ramp, not a pre-lit band.
        if (e < 0.0)
            return 0.0;
        const span = dur * swipeRatio;
        if (span <= 0.001)
            return 1.0;
        return Math.max(0.0, Math.min(1.0, (e + dur * swipeLead) / span));
    }

    // The band's two edges, as fractions of the word: lit left of `sweepStartFrac`, unlit
    // right of `sweepEndFrac`. It stays a tenth of the word wide at every moment.
    readonly property real sweepStartFrac: -0.2 + 1.6 * sweepP
    readonly property real sweepEndFrac: -0.1 + 1.6 * sweepP

    readonly property bool fullyLit: sweepP >= 0.999
    readonly property bool sweeping: isLineActive && !GameMode.enabled && sweepP > 0.0 && !fullyLit

    readonly property real effectiveGlowBoost: {
        const base = root.isBackground ? root.glowBoost * 0.5 : root.glowBoost;
        if (!root.sweeping || base <= 0.001)
            return 0.0;
        let mult = 1.0;
        if (root.isFirstWord && root.sweepP < 0.15)
            mult = Math.max(0.0, Math.min(1.0, (root.sweepP + 0.1) / 0.25));
        if (root.isLastWord && root.sweepP > 0.85)
            mult = Math.min(mult, Math.max(0.0, Math.min(1.0, (1.1 - root.sweepP) / 0.25)));
        return base * mult;
    }

    // ---- cells: the pieces a word lights in turn. A source that times syllables (YRC/QRC/
    // TTML karaoke) lights each one in its own time; otherwise the word is split per
    // character. Decided by the word, never by the clock, so the structure holds still.
    readonly property bool syllableTimed: {
        if (!syllables || syllables.length < 2)
            return false;
        let prevEnd = -1;
        for (let i = 0; i < syllables.length; i++) {
            const s = Number(syllables[i]?.start ?? NaN);
            const e = Number(syllables[i]?.end ?? NaN);
            if (!isFinite(s) || !isFinite(e) || e < s)
                return false;
            if (i > 0 && s < prevEnd - 0.001)
                return false;
            prevEnd = e;
        }
        return true;
    }

    readonly property bool canSplit: {
        if (isBackground || syllableTimed)
            return true;
        const n = Array.from(wordStr).length;
        if (n < 2 || n > 16)
            return false;
        // Right-to-left and joining scripts would read backwards letter by letter.
        if (/[\u0590-\u08FF\uFB1D-\uFDFF\uFE70-\uFEFF]/.test(wordStr))
            return false;
        return true;
    }

    // Cells exist until the word is fully sung; from then on the whole word is drawn at
    // once. The two renders are identical at that moment, so the swap cannot be seen.
    // `cellMetrics.height` is in the chain because FontMetrics resolves its font one notch
    // after construction.
    readonly property var cells: (canSplit && !lineSynced && !fullyLit) ? buildCells(cellMetrics.height) : []

    function buildCells(metricsHeight: real): var {
        if (syllableTimed) {
            const out = [];
            let prev = 0;
            for (let i = 0; i < syllables.length; i++) {
                const adv = cellMetrics.advanceWidth(cellsText(i));
                out.push({
                    text: String(syllables[i].text ?? ""),
                    x: prev,
                    w: Math.max(0.1, adv - prev),
                    start: Number(syllables[i].start),
                    end: Number(syllables[i].end)
                });
                prev = adv;
            }
            return out;
        }
        const chars = Array.from(wordStr);
        const out = [];
        let prev = 0;
        for (let i = 0; i < chars.length; i++) {
            const adv = cellMetrics.advanceWidth(chars.slice(0, i + 1).join(""));
            out.push({ text: chars[i], x: prev, w: Math.max(0.1, adv - prev) });
            prev = adv;
        }
        return out;
    }

    function cellsText(upTo: int): string {
        let s = "";
        for (let i = 0; i <= upTo; i++)
            s += String(syllables[i]?.text ?? "");
        return s;
    }

    // ---- the letter wave, straight from the reference (karaoke.rs letter_waves /
    // letter_float, preset.rs LetterWave::default): every letter rides up over its own
    // slice of the sweep and settles back, so the lift runs along the word instead of
    // the word jumping as a block.
    readonly property real waveCrestEm: 0.05   // up to here at the top of the rise
    readonly property real waveSettleEm: 0.02  // where it comes to rest
    readonly property real waveSecs: 0.9       // how long one letter's float lasts
    readonly property real letterCrestAt: 0.4

    function bezierAt(x: real, x1: real, y1: real, x2: real, y2: real): real {
        if (x <= 0)
            return 0;
        if (x >= 1)
            return 1;
        const curve = (t, a, b) => 3 * (1 - t) * (1 - t) * t * a + 3 * (1 - t) * t * t * b + t * t * t;
        let t = x;
        for (let i = 0; i < 8; i++) {
            const e = curve(t, x1, x2) - x;
            if (Math.abs(e) < 1e-6)
                return curve(t, y1, y2);
            const d = 3 * (1 - t) * (1 - t) * x1 + 6 * (1 - t) * t * (x2 - x1) + 3 * t * t * (1 - x2);
            if (Math.abs(d) < 1e-6)
                break;
            t = Math.max(0, Math.min(1, t - e / d));
        }
        let lo = 0, hi = 1;
        for (let k = 0; k < 40; k++) {
            const v = curve(t, x1, x2);
            if (Math.abs(v - x) < 1e-6)
                break;
            if (v < x)
                lo = t;
            else
                hi = t;
            t = (lo + hi) * 0.5;
        }
        return curve(t, y1, y2);
    }

    function easeInOut(t: real): real {
        return bezierAt(t, 0.42, 0.0, 0.58, 1.0);
    }

    function easeOut(t: real): real {
        return bezierAt(t, 0.0, 0.0, 0.58, 1.0);
    }

    /// (delay, duration) in seconds for each letter: where its slice of the sweep begins
    /// and how long its float takes.
    readonly property var waves: {
        const n = Math.max(1, cells.length);
        const d = dur;
        const sd = d * swipeRatio;
        const lead = d * swipeLead;
        const rise = waveSecs * letterCrestAt;
        const out = [];
        for (let i = 0; i < n; i++) {
            if (sd <= 0.0) {
                out.push([0, waveSecs]);
                continue;
            }
            const begin = Math.max(0, Math.min(sd, sd * (i / n - -0.1) / (1.5 - -0.1)));
            const finish = Math.max(0, Math.min(sd, sd * ((i + 1) / n - -0.2) / (1.4 - -0.2)));
            const len = Math.max(0.001, finish - begin);
            const touched = begin - lead;
            const lit = touched + len;
            if (lit - rise > touched)
                out.push([touched, (lit - touched) / letterCrestAt]);
            else
                out.push([lit - rise, waveSecs]);
        }
        return out;
    }

    /// A letter's float this frame: lift in em and its scale, cresting then settling.
    function letterFloat(e: real, delay: real, len: real, longWord: bool): var {
        const span = Math.max(0.001, len);
        if (e < delay)
            return { lift: 0, scale: 1 };
        const p = Math.min(1, (e - delay) / span);
        const peak = longWord ? 1.11 : 1.0;
        if (p < letterCrestAt) {
            const k = easeInOut(p / letterCrestAt);
            return { lift: waveCrestEm * k, scale: 1 + (peak - 1) * k };
        }
        const k = easeOut((p - letterCrestAt) / (1 - letterCrestAt));
        return { lift: waveCrestEm + (waveSettleEm - waveCrestEm) * k, scale: peak + (1 - peak) * k };
    }

    // How much of the band has passed one cell: 1 once the band is beyond its middle,
    // 0 while it has not reached it. Syllable-timed cells run their own ramp instead.
    function cellFill(cell: var, index: int): real {
        if (!cell)
            return 0;
        if (cell.start !== undefined && cell.end !== undefined) {
            if (isLinePast)
                return 1.0;
            if (currentTime < cell.start)
                return 0.0;
            const d = Math.max(0.001, cell.end - cell.start);
            return Math.max(0.0, Math.min(1.0, (currentTime - cell.start + d * swipeLead) / (d * swipeRatio)));
        }
        const n = Math.max(1, cells.length);
        const xs = sweepStartFrac * n - index;
        const xe = sweepEndFrac * n - index;
        const m = 0.5; // the cell's middle
        const t = Math.max(0.0, Math.min(1.0, (m - xs) / Math.max(1e-4, xe - xs)));
        const smooth = t * t * (3 - 2 * t);
        return 1 - smooth;
    }

    readonly property real fontPx: Math.max(1, wordText.font.pixelSize)

    FontMetrics {
        id: cellMetrics

        font.family: root.fontFamily
        font.pointSize: root.fontPointSize
        font.weight: root.fontWeight
        font.italic: root.isBackground
    }

    implicitWidth: wordText.implicitWidth + (trailingSpace ? Math.max(0, trailingGapPx - 1) : 0)
    implicitHeight: wordText.implicitHeight + Math.round(4 * lyricsScale)
    width: implicitWidth
    height: implicitHeight

    Item {
        id: lift

        width: root.width
        height: root.height
        // With cells, every letter lifts on its own; without them the word lifts as a whole.
        y: {
            if (root.wordLiftEnabled && !root.lineSynced && cells.length === 0 && root.isLineActive && !GameMode.enabled && root.sweepP > 0.0 && !root.fullyLit)
                return -2.8 * root.lyricsScale;
            return 0;
        }
        scale: (root.wordLiftEnabled && cells.length === 0 && root.sweeping) ? 1.032 : 1.0
        transformOrigin: Item.Center

        Behavior on y {
            enabled: !GameMode.enabled && cells.length === 0

            NumberAnimation {
                duration: Tokens.anim.durations.expressiveFastSpatial
                easing: Tokens.anim.expressiveDefaultSpatial
            }
        }

        Behavior on scale {
            enabled: !GameMode.enabled && cells.length === 0

            NumberAnimation {
                duration: Tokens.anim.durations.expressiveFastSpatial
                easing: Tokens.anim.emphasizedDecel
            }
        }

        // The resting copy: the unsung colour, always. The lit copy covers it.
        StyledText {
            id: wordText

            x: 0
            y: 0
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
            color: root.unsungColor
        }

        // Letter by letter: each cell is a clipped window onto the *same* shaped word, so
        // its glyphs sit exactly where the resting copy drew them, and it carries the fill
        // as an opacity -- no render target per letter, nothing to toggle.
        Item {
            id: cellLayer

            x: 0
            y: 0
            width: lift.width
            height: lift.height

            Repeater {
                model: root.cells

                delegate: Item {
                    required property var modelData
                    required property int index

                    readonly property real fill: root.cellFill(modelData, index)
                    readonly property bool timedCell: modelData.start !== undefined && modelData.end !== undefined
                    // The letter's own slice of the sweep: a syllable-timed cell rides its
                    // own window, the rest share the word's wave.
                    readonly property real cellE: root.currentTime
                        - (timedCell ? Number(modelData.start) : root.startTime)
                    readonly property real cellDelay: timedCell ? 0 : (root.waves[index] ? root.waves[index][0] : 0)
                    readonly property real cellLen: timedCell
                        ? Math.max(0.05, (modelData.end - modelData.start) / root.letterCrestAt)
                        : (root.waves[index] ? root.waves[index][1] : root.waveSecs)
                    readonly property var fl: root.wordLiftEnabled && !GameMode.enabled
                        ? root.letterFloat(cellE, cellDelay, cellLen, root.dur > 1.5)
                        : ({ lift: 0, scale: 1 })

                    x: modelData.x
                    y: -fl.lift * root.fontPx
                    width: Math.max(1, modelData.w)
                    height: lift.height
                    scale: fl.scale
                    transformOrigin: Item.Center
                    clip: true

                    StyledText {
                        x: -modelData.x
                        y: 0
                        text: root.wordStr
                        renderType: Text.QtRendering
                        font: wordText.font
                        leftPadding: wordText.leftPadding
                        rightPadding: wordText.rightPadding
                        topPadding: wordText.topPadding
                        bottomPadding: wordText.bottomPadding
                        color: root.sungColor
                        opacity: parent.fill
                    }
                }
            }
        }

        // A line-only lyric: the word fades in at its stamp and then rests there.
        StyledText {
            visible: root.lineSynced && root.lineFadeP > 0.001
            x: 0
            y: 0
            text: root.wordStr
            renderType: Text.QtRendering
            font: wordText.font
            leftPadding: wordText.leftPadding
            rightPadding: wordText.rightPadding
            topPadding: wordText.topPadding
            bottomPadding: wordText.bottomPadding
            color: root.sungColor
            opacity: root.lineFadeP
        }

        // A word that cannot be cut (one character, right-to-left, very long): one band
        // across the whole word, drawn through the sweep shader.
        StyledText {
            id: litWhole

            visible: !root.lineSynced && root.cells.length === 0 && !root.fullyLit && root.sweepP > 0.0 && root.isLineActive
            x: 0
            y: 0
            text: root.wordStr
            renderType: Text.QtRendering
            font: wordText.font
            leftPadding: wordText.leftPadding
            rightPadding: wordText.rightPadding
            topPadding: wordText.topPadding
            bottomPadding: wordText.bottomPadding
            color: root.sungColor

            layer.enabled: visible && implicitWidth > 0 && implicitHeight > 0
            layer.smooth: true
            layer.effect: ShaderEffect {
                property var source: null
                property real cuts: 1
                property real xs: root.sweepStartFrac
                property real xe: root.sweepEndFrac
                property real progress: root.sweepP
                property real feather: 0.1
                property real glowBoost: root.sweeping ? root.effectiveGlowBoost : 0
                property color activeColor: root.sungColor
                property color unsungColor: root.unsungColor
                property color glowColor: root.glowColor

                blending: true
                fragmentShader: Qt.resolvedUrl("../../../assets/shaders/karaokeword.frag.qsb")
            }
        }

        // Fully sung: the whole word at once.
        StyledText {
            visible: !root.lineSynced && root.fullyLit
            x: 0
            y: 0
            text: root.wordStr
            renderType: Text.QtRendering
            font: wordText.font
            leftPadding: wordText.leftPadding
            rightPadding: wordText.rightPadding
            topPadding: wordText.topPadding
            bottomPadding: wordText.bottomPadding
            color: root.sungColor
        }
    }
}
