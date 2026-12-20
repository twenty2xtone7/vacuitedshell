import QtQuick
import QtQuick.Effects

// One word of one line: the resting copy, the glow, then the lit copy cut by the sweep.
// Mirrors the three passes in ~/lyrics-viewer-cpp/src/ui/karaoke.cpp:721-792 — every glow
// first, then every resting copy, then every lit copy — by stacking them in that z order.
Item {
    id: word

    property string text: ""
    property real textWidth: 0          // the word's advance width, from the layout
    property real rowHeight: 0          // line height in px
    property real xs: -1                // sweep start, px inside the word box
    property real xe: -1                // sweep end
    property real lit: 0                // the line's lit-layer opacity
    property real dimAlpha: 0.3
    property real fontSize: 40
    property string fontFamily
    property int fontWeight: Font.Bold
    property real letterSpacing: 0
    property color sungColor: "white"
    property color unsungColor: "white"
    property color glowColor: "white"
    property real glowAlpha: 0
    property real glowRadius: 0         // px, sigma = radius / 2
    property real lineScale: 1
    property color shadowColor: "transparent"

    width: textWidth
    height: rowHeight

    // 2. the resting copy of every word, sung or not (dim_alpha on the sung colour).
    Text {
        id: resting

        width: parent.width
        height: parent.height
        text: word.text
        color: word.unsungColor
        opacity: word.dimAlpha
        font.family: word.fontFamily
        font.pixelSize: Math.round(word.fontSize)
        font.weight: word.fontWeight
        font.letterSpacing: word.letterSpacing
        renderType: Text.NativeRendering
        wrapMode: Text.NoWrap
        verticalAlignment: Text.AlignVCenter
    }

    // 1. the glow: the lit glyph mask, blurred (sigma = radius / 2) and tinted.
    MultiEffect {
        source: litText
        anchors.fill: litText
        visible: word.glowRadius > 0.5 && word.glowAlpha > 0.02 && word.lit > 0.001
        blurEnabled: true
        blur: Math.min(1.0, word.glowRadius / 32)
        blurMax: 32
        autoPaddingEnabled: true
        colorization: 1.0
        colorizationColor: word.glowColor
        opacity: word.lit * word.glowAlpha
    }

    // 3. the lit copy, cut where the sweep is.
    Text {
        id: litText

        width: parent.width
        height: parent.height
        text: word.text
        color: word.sungColor
        font: resting.font
        renderType: Text.NativeRendering
        wrapMode: Text.NoWrap
        verticalAlignment: Text.AlignVCenter
        visible: word.lit > 0.001

        layer.enabled: true
        layer.smooth: true
        layer.effect: ShaderEffect {
            property real xs: word.xs
            property real xe: word.xe
            property real wordWidth: word.textWidth
            property real lit: word.lit
            property color sungColor: word.sungColor
            fragmentShader: Qt.resolvedUrl("../../../../assets/shaders/lvword.frag.qsb")
        }
    }
}
