#version 450

// The lit copy of one word, cut by the viewer's sweep.
//
// Mirrors push_gradient_quad in ~/lyrics-viewer-cpp/src/ui/karaoke.cpp:197-240: the draw
// list stamps each glyph quad with a gradient whose alpha is 1 left of `xs`, 0 right of
// `xe`, and linear between — the cuts are absolute pixels inside the word box, which is
// why the edge crosses a letter instead of snapping per word. The resting copy is a
// separate, dimmer Text under this one, so nothing is mixed here.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float xs;       // sweep start, px from the word's left edge
    float xe;       // sweep end
    float wordWidth;  // the word box width, px
    float lit;      // the line's lit-layer opacity
    vec4 sungColor;
} ubuf;

layout(binding = 1) uniform sampler2D source;

void main() {
    vec4 tex = texture(source, qt_TexCoord0);
    if (tex.a <= 0.001) {
        fragColor = vec4(0.0);
        return;
    }

    float px = qt_TexCoord0.x * ubuf.wordWidth;
    float fill = 1.0 - clamp((px - ubuf.xs) / max(0.001, ubuf.xe - ubuf.xs), 0.0, 1.0);
    float a = clamp(tex.a * ubuf.lit * fill * ubuf.qt_Opacity, 0.0, 1.0);
    fragColor = vec4(ubuf.sungColor.rgb * a, a);
}
