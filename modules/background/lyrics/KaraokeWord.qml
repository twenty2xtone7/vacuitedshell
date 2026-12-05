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
    readonly property var syllables: groupData?.syllables ?? []
    readonly property real feather: Math.max(0.06, Math.min(0.24, 14.0 / Math.max(24.0, wordText.implicitWidth)))

    readonly property real effectiveGlowBoost: {
        const base = root.isBackground ? root.glowBoost * 0.5 : root.glowBoost;
        if (!root.isLineActive || GameMode.enabled || base <= 0.001)
            return 0.0;
        let mult = 1.0;
        if (root.isFirstWord && root.progress < 0.15)
            mult = Math.max(0.0, Math.min(1.0, (root.progress + root.feather) / (0.15 + root.feather)));
        if (root.isLastWord && root.progress > 0.85)
            mult = Math.min(mult, Math.max(0.0, Math.min(1.0, (1.0 + root.feather - root.progress) / (0.15 + root.feather))));
        return base * mult;
    }

    readonly property real dur: Math.max(0.001, endTime - startTime)
    readonly property real featherDur: Math.min(0.25, feather * dur)

    readonly property real progress: {
        if (isLinePast)
            return 1.0;
        if (!isLineActive)
            return 0.0;

        const t = currentTime;

        // 1. Before word starts (t < startTime)
        if (t < startTime) {
            const gap = startTime - prevEnd;
            if (!isFirstWord && gap > 0.001 && t >= prevEnd) {
                const frac = (t - prevEnd) / gap;
                const approach = Math.max(feather * 1.2, 0.20);
                return -approach * (1.0 - frac);
            }
            if (t >= startTime - featherDur) {
                const frac = (startTime - t) / Math.max(0.001, featherDur);
                return -feather * 1.2 * frac;
            }
            return -1.0;
        }

        // 2. During word (startTime <= t <= endTime)
        if (t <= endTime) {
            if (syllables && syllables.length > 1) {
                let totalWeight = 0;
                let doneWeight = 0;
                for (let i = 0; i < syllables.length; i++) {
                    const syl = syllables[i];
                    const w = Math.max(1, String(syl?.text ?? "").length);
                    const sStart = Number(syl?.start ?? startTime);
                    const sEnd = Number(syl?.end ?? sStart);
                    totalWeight += w;
                    if (t >= sEnd) {
                        doneWeight += w;
                    } else if (t > sStart) {
                        const sDur = sEnd - sStart;
                        const frac = sDur > 0.001 ? Math.max(0.0, Math.min(1.0, (t - sStart) / sDur)) : 1.0;
                        doneWeight += w * frac;
                    }
                }
                return totalWeight > 0 ? Math.max(0.0, Math.min(1.0, doneWeight / totalWeight)) : 0.0;
            }
            return Math.max(0.0, Math.min(1.0, (t - startTime) / dur));
        }

        // 3. After word ends (t > endTime)
        const nextGap = nextStart - endTime;
        if (!isLastWord && nextGap > 0.001 && t < nextStart) {
            const frac = (t - endTime) / nextGap;
            const exit = Math.max(feather * 1.2, 0.20);
            return 1.0 + exit * frac;
        }
        if (t <= endTime + featherDur) {
            const frac = (t - endTime) / Math.max(0.001, featherDur);
            return 1.0 + feather * 1.2 * frac;
        }

        return 2.0;
    }

    readonly property bool isSweeping: isLineActive && !GameMode.enabled && progress >= -feather * 1.2 && progress <= 1.0 + feather * 1.2

    implicitWidth: wordText.implicitWidth + (trailingSpace ? Math.max(0, trailingGapPx - 1) : 0)
    implicitHeight: wordText.implicitHeight + Math.round(4 * lyricsScale)
    width: implicitWidth
    height: implicitHeight

    StyledText {
        id: wordText

        x: 0
        y: {
            if (!root.wordLiftEnabled || !root.isLineActive || GameMode.enabled)
                return 0;
            if (root.progress <= 0.0)
                return 0;
            if (root.progress < 1.0)
                return -2.8 * root.lyricsScale;
            return -1.0 * root.lyricsScale;
        }
        scale: (root.wordLiftEnabled && root.isSweeping && root.progress >= 0.0 && root.progress <= 1.0 && !GameMode.enabled) ? 1.032 : 1.0
        transformOrigin: Item.Center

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
        color: root.isSweeping ? "white" : (root.progress >= 1.0 ? root.sungColor : root.unsungColor)

        layer.enabled: root.isSweeping && wordText.implicitWidth > 0 && wordText.implicitHeight > 0
        layer.smooth: true
        layer.effect: ShaderEffect {
            property var source: null
            property real progress: root.progress
            property real feather: root.feather
            property real glowBoost: root.effectiveGlowBoost
            property color activeColor: root.sungColor
            property color unsungColor: root.unsungColor
            property color glowColor: root.glowColor

            blending: true
            fragmentShader: Qt.resolvedUrl("../../../assets/shaders/karaokeword.frag.qsb")
        }

        Behavior on color {
            enabled: false
        }

        Behavior on y {
            enabled: !GameMode.enabled

            NumberAnimation {
                duration: Tokens.anim.durations.expressiveFastSpatial
                easing: Tokens.anim.expressiveDefaultSpatial
            }
        }

        Behavior on scale {
            enabled: !GameMode.enabled

            NumberAnimation {
                duration: Tokens.anim.durations.expressiveFastSpatial
                easing: Tokens.anim.emphasizedDecel
            }
        }
    }
}
