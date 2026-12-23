pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Caelestia.Config
import qs.components
import qs.services
import Caelestia.Scheme

Item {
    id: root

    property var lineData: ({})
    property real currentTime: 0
    property int distance: 0
    property bool lineExiting: false
    property real lineExitAt: -1
    // Linear 0..1 over the reference FADE_OUT (0.5 s); each exit component
    // applies the viewer's EASE curve and its own duration below.
    property real lineExitProgress: 0
    property string stylePreset: "apple"
    property int alignment: 1
    property bool duetOppositeAlign: true
    property string fontFamily: "Sans Serif"
    property real activePointSize: 18
    property real inactivePointSize: 13
    property int fontWeight: Font.Bold
    property color activeColor: Colours.palette.primary
    property color unsungColor: Qt.alpha(Colours.palette.onSurface, 0.45)
    property color inactiveColor: Qt.alpha(Colours.palette.secondary, 0.7)
    property color glowColor: activeColor
    property real glowStrength: 0.4
    property bool wordLift: true
    property bool depthBlur: true
    property bool showBackingVocals: true
    property string secondaryTextMode: "auto"
    property bool lineSyncedSweep: false
    property bool weActive: false
    property real lyricsScale: 1.0
    property real maxWidth: 440
    property bool textShadowEnabled: false
    property real textShadowOpacity: 0.45
    property real textShadowBlur: 0.5
    property bool inRenderWindow: true

    readonly property bool isActive: distance === 0
    readonly property bool isPast: distance < 0

    readonly property real lineTime: Number(lineData?.time ?? 0)
    readonly property real lineEndTime: Number(lineData?.endTime ?? (lineTime + 3.0))
    readonly property string lineText: String(lineData?.text ?? "").replace(/\u00A0/g, " ")
    readonly property var groups: lineData?.groups ?? []
    readonly property bool isWordSynced: Boolean(lineData?.isWordSynced ?? false) && groups.length > 0

    readonly property string bgText: String(lineData?.bgText ?? "").replace(/\u00A0/g, " ")
    readonly property var bgGroups: lineData?.bgGroups ?? []
    readonly property bool hasBg: showBackingVocals && bgText.trim() !== ""
    readonly property bool bgIsWordSynced: hasBg && bgGroups && bgGroups.length > 0

    readonly property string translationText: String(lineData?.translation ?? "").trim()
    readonly property string romanizationText: String(lineData?.romanization ?? "").trim()
    readonly property string secondaryText: {
        if (secondaryTextMode === "off")
            return "";
        if (secondaryTextMode === "translation")
            return translationText;
        if (secondaryTextMode === "romanization")
            return romanizationText;
        return translationText !== "" ? translationText : romanizationText;
    }

    readonly property bool oppositeTurn: Boolean(lineData?.oppositeTurn ?? false)
    readonly property int effectiveAlignment: {
        if (duetOppositeAlign && oppositeTurn) {
            if (alignment === 2)
                return 0;
            return 2;
        }
        return alignment;
    }
    readonly property int qtHorizontalAlignment: {
        switch (effectiveAlignment) {
        case 0:
            return Text.AlignLeft;
        case 2:
            return Text.AlignRight;
        default:
            return Text.AlignHCenter;
        }
    }

    readonly property real bgPointSize: Math.max(8, activePointSize * 0.68)
    readonly property real subPointSize: Math.max(8, activePointSize * 0.66)

    readonly property real mainGapPx: Math.max(3, wordMetrics.advanceWidth(" "))
    readonly property real bgGapPx: Math.max(2, bgMetrics.advanceWidth(" "))

    // Reference viewer line exit (LineState.exit): lit words fade over
    // exit_fade 0.5 s with EASE, line scale returns 1 → 0.95 over 166 ms,
    // and the line's own opacity transitions over opacity_transition 0.2 s.
    readonly property real lineExitElapsedSec: lineExitProgress * 0.5
    readonly property real lineExitFade: ease(Math.min(1.0, lineExitProgress))
    readonly property real lineExitLit: Math.max(0.0, 1.0 - lineExitFade)
    readonly property real lineExitScale: ease(Math.min(1.0, lineExitElapsedSec / 0.166))
    readonly property real lineExitOpacity: ease(Math.min(1.0, lineExitElapsedSec / 0.2))

    readonly property real restLineOpacity: {
        if (isActive)
            return 1.0;
        const absDist = Math.abs(distance);
        if (stylePreset === "editorial")
            return absDist === 1 ? 0.56 : Math.max(0.22, 0.46 - 0.12 * (absDist - 1));
        if (stylePreset === "minimal")
            return absDist === 1 ? 0.50 : 0.25;
        return absDist === 1 ? 0.68 : Math.max(0.24, 0.54 - 0.14 * (absDist - 1));
    }
    readonly property real lineOpacity: {
        if (isActive)
            return 1.0;
        if (lineExiting)
            return 1.0 + (restLineOpacity - 1.0) * lineExitOpacity;
        return restLineOpacity;
    }

    readonly property real lineSweepProgress: {
        if (isPast)
            return 1.0;
        if (!isActive)
            return 0.0;
        const dur = Math.max(0.2, lineEndTime - lineTime);
        return Math.max(0.0, Math.min(1.0, (currentTime - lineTime) / dur));
    }
    readonly property bool lineShaderActive: !isWordSynced && isActive && lineSyncedSweep && !GameMode.enabled && lineSweepProgress > 0.002 && lineSweepProgress < 0.998

    readonly property var wrappedMainRows: isWordSynced
        ? computeWrappedRows(groups, wordMetrics, mainGapPx, maxWidth, fontFamily, activePointSize, fontWeight)
        : []

    readonly property var wrappedBgRows: bgIsWordSynced
        ? computeWrappedRows(bgGroups, bgMetrics, bgGapPx, maxWidth, fontFamily, bgPointSize, fontWeight)
        : []

    function mixColor(c1: color, c2: color, t: real): color {
        const k = Math.max(0.0, Math.min(1.0, t));
        return Qt.rgba(
            c1.r + (c2.r - c1.r) * k,
            c1.g + (c2.g - c1.g) * k,
            c1.b + (c2.b - c1.b) * k,
            c1.a + (c2.a - c1.a) * k
        );
    }

    // Reference glow: `drop-shadow(0 0 0.8rem)` on each lit word, radius decaying
    // from 12.8 to 0 over max(1.2× word duration, 1.2 s) through cubic-bezier(0.25,0.1,0.25,1).
    // The line's MultiEffect uses the strongest live word glow.
    function easeBezier(x: real, x1: real, y1: real, x2: real, y2: real): real {
        if (x <= 0.0)
            return 0.0;
        if (x >= 1.0)
            return 1.0;
        function curve(t: real, a: real, b: real): real {
            const u = 1.0 - t;
            return 3.0 * u * u * t * a + 3.0 * u * t * t * b + t * t * t;
        }
        let t = x;
        for (let i = 0; i < 8; i++) {
            const e = curve(t, x1, x2) - x;
            if (Math.abs(e) < 1e-6)
                return curve(t, y1, y2);
            const u = 1.0 - t;
            const d = 3.0 * u * u * x1 + 6.0 * u * t * (x2 - x1) + 3.0 * t * t * (1.0 - x2);
            if (Math.abs(d) < 1e-6)
                break;
            t = Math.max(0.0, Math.min(1.0, t - e / d));
        }
        let lo = 0.0;
        let hi = 1.0;
        t = x;
        for (let i = 0; i < 40; i++) {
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
    function ease(x: real): real { return easeBezier(x, 0.25, 0.1, 0.25, 1.0) }
    readonly property real activeGlowRadius: {
        if ((!isActive && !lineExiting) || GameMode.enabled)
            return 0.0;
        let best = 0.0;
        for (let i = 0; i < groups.length; i++) {
            const g = groups[i];
            const s = Number(g?.start ?? 0);
            const d = Math.max(0.0, Number(g?.end ?? s) - s);
            const dur = Math.max(1.2, d * 1.2);
            const e = currentTime - s;
            if (e < 0.0 || e >= dur)
                continue;
            best = Math.max(best, 12.8 * (1.0 - ease(e / dur)));
        }
        return best;
    }

    function computeWrappedRows(groupList: var, metrics: FontMetrics, gapPx: real, availWidth: real, fam: string, pt: real, wt: int): var {
        // Reference font parameters explicitly so QML re-evaluates wrapping on font changes.
        if (!groupList || groupList.length === 0 || !fam || pt <= 0 || wt < 0 || availWidth <= 0)
            return [];

        const avail = Math.max(60, availWidth - Math.round(10 * root.lyricsScale));
        const rows = [];
        let curRow = [];
        let curWidth = 0;

        for (let i = 0; i < groupList.length; i++) {
            const g = groupList[i];
            const txt = String(g?.text ?? "");
            if (txt === "")
                continue;
            const advW = metrics.advanceWidth(txt);
            const rectW = metrics.boundingRect(txt).width;
            const w = Math.ceil(Math.max(advW, rectW) * 1.05) + 4;
            const gap = Boolean(g?.trailingSpace) ? gapPx : 0;

            if (curRow.length > 0 && curWidth + w > avail) {
                rows.push(curRow);
                curRow = [g];
                curWidth = w + gap;
            } else {
                curRow.push(g);
                curWidth += w + gap;
            }
        }
        if (curRow.length > 0)
            rows.push(curRow);

        return rows;
    }

    implicitWidth: Math.max(1, maxWidth)
    implicitHeight: contentLayer.implicitHeight
    width: implicitWidth
    height: implicitHeight

    FontMetrics {
        id: wordMetrics

        font.family: root.fontFamily
        font.pointSize: root.activePointSize
        font.weight: root.fontWeight
        font.variableAxes: ({})
    }

    FontMetrics {
        id: bgMetrics

        font.family: root.fontFamily
        font.pointSize: root.bgPointSize
        font.weight: root.fontWeight
        font.italic: true
        font.variableAxes: ({})
    }

    Text {
        id: lineMeasure

        visible: false
        renderType: Text.QtRendering
        text: root.lineText
        font.family: root.fontFamily
        font.pointSize: root.activePointSize
        font.weight: root.fontWeight
        font.variableAxes: ({})
    }

    Item {
        id: contentLayer

        property real focusProgress: (root.isActive || root.lineExiting) ? 1.0 : 0.0
        property real animatedDepthBlur: (root.depthBlur && root.stylePreset === "apple" && !root.isActive && !root.lineExiting && !root.weActive && !GameMode.enabled)
            ? Math.min(0.42, 0.14 * Math.abs(root.distance))
            : 0.0

        readonly property real inactiveScale1: 0.95
        readonly property real targetScale: root.isActive ? 1.0 : 0.95
        readonly property bool hasGlowMode: root.glowStrength > 0.05
        readonly property real targetGlowOpacity: hasGlowMode ? Math.min(0.95, root.glowStrength * (root.stylePreset === "neon" ? 0.90 : 0.65)) : 0.0
        readonly property real targetGlowBlur: hasGlowMode ? Math.min(0.92, 0.34 + root.glowStrength * 0.50) : 0.0
        readonly property real glowDecay: root.activeGlowRadius > 0.0 ? Math.min(1.0, root.activeGlowRadius / 12.8) : 0.0
        readonly property real idleShadowOpacity: root.textShadowEnabled ? Math.min(0.65, root.textShadowOpacity * (root.weActive ? 0.25 : 0.65)) : 0.0
        readonly property real idleShadowBlur: root.textShadowEnabled ? Math.max(0.15, Math.min(0.75, root.textShadowBlur * 0.65)) : 0.0
        // While exiting, fade the glow-shadow blend with the lit-word fade
        // (0.5 s EASE) instead of holding it at 1 and snapping to the idle
        // shadow when the exit state clears.
        readonly property real glowBlend: hasGlowMode ? (root.isActive ? focusProgress : (root.lineExiting ? root.lineExitLit : 0.0)) : 0.0
        readonly property real effShadowOpacity: idleShadowOpacity * (1.0 - glowBlend) + targetGlowOpacity * glowBlend * Math.min(1.0, glowDecay * 8.0)
        readonly property real effShadowBlur: idleShadowBlur * (1.0 - glowBlend) + targetGlowBlur * glowBlend * glowDecay
        readonly property color effShadowColor: root.mixColor(Colours.palette.shadow, root.glowColor, glowBlend)
        readonly property real effShadowOffsetY: Math.round(2 * root.lyricsScale) * (1.0 - glowBlend)
        readonly property color blendedActiveColor: root.mixColor(root.inactiveColor, root.activeColor, focusProgress)
        readonly property color blendedUnsungColor: root.mixColor(root.inactiveColor, root.unsungColor, focusProgress)

        // Reference viewer: no per-line vertical shift, rest scale 0.95 → 1 over
        // 166 ms through cubic-bezier(0.25, 0.1, 0.25, 1).
        y: 0
        width: parent.width
        implicitHeight: lineCol.implicitHeight
        height: implicitHeight
        scale: root.lineExiting ? 1.0 - 0.05 * root.lineExitScale : targetScale
        transformOrigin: root.effectiveAlignment === 0 ? Item.Left : (root.effectiveAlignment === 2 ? Item.Right : Item.Center)
        opacity: root.lineOpacity

        layer.enabled: root.inRenderWindow && !GameMode.enabled && width > 0 && height > 0 && (animatedDepthBlur > 0.005 || effShadowOpacity > 0.005)
        layer.smooth: true
        layer.effect: MultiEffect {
            blurEnabled: contentLayer.animatedDepthBlur > 0.005
            blur: contentLayer.animatedDepthBlur
            blurMax: 20

            shadowEnabled: contentLayer.effShadowOpacity > 0.005
            shadowColor: contentLayer.effShadowColor
            shadowOpacity: contentLayer.effShadowOpacity
            shadowBlur: contentLayer.effShadowBlur
            shadowHorizontalOffset: 0
            shadowVerticalOffset: contentLayer.effShadowOffsetY
            autoPaddingEnabled: true
        }

        Behavior on focusProgress {
            enabled: !GameMode.enabled

            NumberAnimation {
                duration: 200
                easing.type: Easing.Bezier
                easing.bezierCurve: [0.25, 0.1, 0.25, 1.0]
            }
        }

        Behavior on animatedDepthBlur {
            enabled: !GameMode.enabled

            NumberAnimation {
                duration: Tokens.anim.durations.expressiveDefaultSpatial
                easing: Tokens.anim.emphasizedDecel
            }
        }

        Behavior on scale {
            enabled: !GameMode.enabled && !root.lineExiting

            NumberAnimation {
                duration: 166
                easing.type: Easing.Bezier
                easing.bezierCurve: [0.25, 0.1, 0.25, 1.0]
            }
        }

        Behavior on y {
            enabled: !GameMode.enabled

            NumberAnimation {
                duration: Tokens.anim.durations.expressiveDefaultSpatial
                easing: Tokens.anim.emphasizedDecel
            }
        }

        Behavior on opacity {
            enabled: !GameMode.enabled && !root.lineExiting

            NumberAnimation {
                duration: 200
                easing.type: Easing.Bezier
                easing.bezierCurve: [0.25, 0.1, 0.25, 1.0]
            }
        }

        Column {
            id: lineCol

            width: parent.width
            spacing: Math.round(3 * root.lyricsScale)

            // 1a. Word-synced main lyric rows
            Column {
                id: mainWordCol

                width: parent.width
                spacing: Math.round(2 * root.lyricsScale)
                visible: root.isWordSynced

                Repeater {
                    model: root.wrappedMainRows

                    delegate: Item {
                        id: mainRowSlot

                        required property var modelData

                        width: mainWordCol.width
                        height: mainWordRow.implicitHeight

                        Row {
                            id: mainWordRow

                            readonly property real fitScale: (width > 0 && mainRowSlot.width > 0) ? Math.min(1.0, mainRowSlot.width / width) : 1.0

                            x: {
                                if (root.effectiveAlignment === 0)
                                    return 0;
                                if (root.effectiveAlignment === 2)
                                    return mainRowSlot.width - width;
                                return (mainRowSlot.width - width) / 2;
                            }
                            scale: fitScale
                            transformOrigin: root.effectiveAlignment === 0 ? Item.Left : (root.effectiveAlignment === 2 ? Item.Right : Item.Center)
                            spacing: 0

                            Repeater {
                                model: mainRowSlot.modelData

                                delegate: KaraokeWord {
                                    required property var modelData
                                    required property int index

                                    groupData: modelData
                                    currentTime: root.currentTime
                                    isLineActive: root.isActive
                                    isLinePast: root.isPast
                                    lineExiting: root.lineExiting
                                    lineExitAt: root.lineExitAt
                                    lineExitLit: root.lineExitLit
                                    fontFamily: root.fontFamily
                                    fontPointSize: root.activePointSize
                                    fontWeight: root.fontWeight
                                    activeColor: contentLayer.blendedActiveColor
                                    unsungColor: contentLayer.blendedUnsungColor
                                    glowColor: root.glowColor
                                    glowBoost: root.glowStrength
                                    wordLiftEnabled: root.wordLift
                                    lyricsScale: root.lyricsScale
                                    trailingGapPx: index < mainRowSlot.modelData.length - 1 ? root.mainGapPx : 0
                                    isBackground: false
                                }
                            }
                        }
                    }
                }
            }

            // 1b. Line-synced fallback
            Item {
                id: lineFallbackSlot

                width: lineCol.width
                height: lineFallbackText.implicitHeight
                visible: !root.isWordSynced && root.lineText.trim() !== ""

                StyledText {
                    id: lineFallbackText

                    width: Math.min(lineFallbackSlot.width, Math.max(1, Math.ceil(lineMeasure.implicitWidth) + 6))
                    x: {
                        if (root.effectiveAlignment === 0)
                            return 0;
                        if (root.effectiveAlignment === 2)
                            return Math.max(0, lineFallbackSlot.width - width);
                        return (lineFallbackSlot.width - width) / 2;
                    }

                    text: root.lineText
                    renderType: Text.QtRendering
                    wrapMode: Text.WordWrap
                    horizontalAlignment: root.qtHorizontalAlignment
                    font.family: root.fontFamily
                    font.pointSize: root.activePointSize
                    font.weight: root.fontWeight
                    font.variableAxes: ({})
                    color: {
                        if (root.lineShaderActive)
                            return "white";
                        if (root.lineExiting)
                            return root.mixColor(contentLayer.blendedUnsungColor, contentLayer.blendedActiveColor, root.lineExitLit);
                        if (root.isPast)
                            return contentLayer.blendedUnsungColor;
                        if (root.lineSyncedSweep && !GameMode.enabled && root.isActive && root.lineSweepProgress < 0.998)
                            return contentLayer.blendedUnsungColor;
                        return contentLayer.blendedActiveColor;
                    }

                    layer.enabled: root.lineShaderActive && lineFallbackText.width > 0 && lineFallbackText.height > 0
                    layer.smooth: true
                    layer.effect: ShaderEffect {
                        property var source: null
                        property real progress: root.lineSweepProgress
                        property real feather: Math.max(0.03, Math.min(0.18, 18.0 / Math.max(40.0, lineFallbackText.width)))
                        property real xs: 0.0
                        property real xe: 1.0
                        property real cuts: 0.0
                        property real glowBoost: root.glowStrength * 0.75
                        property color activeColor: contentLayer.blendedActiveColor
                        property color unsungColor: contentLayer.blendedUnsungColor
                        property color glowColor: root.glowColor

                        blending: true
                        fragmentShader: Qt.resolvedUrl("../../../assets/shaders/karaokeword.frag.qsb")
                    }

                    Behavior on color {
                        enabled: false
                    }
                }
            }

            // 2. Backing vocals (word-synced or plain fallback)
            Column {
                id: bgWordCol

                width: lineCol.width
                spacing: Math.round(2 * root.lyricsScale)
                visible: root.bgIsWordSynced

                Repeater {
                    model: root.wrappedBgRows

                    delegate: Item {
                        id: bgRowSlot

                        required property var modelData

                        width: bgWordCol.width
                        height: bgWordRow.implicitHeight

                        Row {
                            id: bgWordRow

                            readonly property real fitScale: (width > 0 && bgRowSlot.width > 0) ? Math.min(1.0, bgRowSlot.width / width) : 1.0

                            x: {
                                if (root.effectiveAlignment === 0)
                                    return 0;
                                if (root.effectiveAlignment === 2)
                                    return bgRowSlot.width - width;
                                return (bgRowSlot.width - width) / 2;
                            }
                            scale: fitScale
                            transformOrigin: root.effectiveAlignment === 0 ? Item.Left : (root.effectiveAlignment === 2 ? Item.Right : Item.Center)
                            spacing: 0

                            Repeater {
                                model: bgRowSlot.modelData

                                delegate: KaraokeWord {
                                    required property var modelData
                                    required property int index

                                    groupData: modelData
                                    currentTime: root.currentTime
                                    isLineActive: root.isActive
                                    isLinePast: root.isPast
                                    lineExiting: root.lineExiting
                                    lineExitAt: root.lineExitAt
                                    lineExitLit: root.lineExitLit
                                    fontFamily: root.fontFamily
                                    fontPointSize: root.bgPointSize
                                    fontWeight: root.fontWeight
                                    // Secondary words (the ones in parentheses) sweep with the
                                    // same tone as the main words; only the smaller size and
                                    // italic mark them as backing vocals.
                                    activeColor: contentLayer.blendedActiveColor
                                    unsungColor: contentLayer.blendedUnsungColor
                                    glowColor: root.glowColor
                                    glowBoost: root.glowStrength * 0.5
                                    wordLiftEnabled: false
                                    lyricsScale: root.lyricsScale
                                    trailingGapPx: index < bgRowSlot.modelData.length - 1 ? root.bgGapPx : 0
                                    isBackground: true
                                }
                            }
                        }
                    }
                }
            }

            StyledText {
                id: bgFallbackText

                width: lineCol.width
                visible: root.hasBg && !root.bgIsWordSynced
                text: "(" + root.bgText + ")"
                renderType: Text.QtRendering
                wrapMode: Text.WordWrap
                horizontalAlignment: root.qtHorizontalAlignment
                font.family: root.fontFamily
                font.pointSize: root.bgPointSize
                font.weight: root.fontWeight
                font.italic: true
                font.variableAxes: ({})
                color: root.lineExiting
                    ? root.mixColor(contentLayer.blendedUnsungColor, contentLayer.blendedActiveColor, root.lineExitLit)
                    : (root.isPast ? contentLayer.blendedUnsungColor : contentLayer.blendedActiveColor)

                Behavior on color {
                    enabled: false
                }
            }

            // 3. Secondary subtitle (translation or romanization)
            StyledText {
                id: secondarySubText

                width: lineCol.width
                visible: root.secondaryText !== ""
                text: root.secondaryText
                renderType: Text.QtRendering
                wrapMode: Text.WordWrap
                horizontalAlignment: root.qtHorizontalAlignment
                font.family: root.fontFamily
                font.pointSize: root.subPointSize
                font.weight: Font.Normal
                font.variableAxes: ({})
                color: Qt.alpha(root.inactiveColor, 0.68 + 0.24 * contentLayer.focusProgress)

                Behavior on color {
                    enabled: false
                }
            }
        }
    }
}
