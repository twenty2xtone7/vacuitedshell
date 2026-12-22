#version 450

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float progress;
    float feather;
    float glowBoost;
    // Explicit sweep cuts, as fractions of the painted box: alpha is 1 left of `xs`,
    // 0 right of `xe`, and ramps between them. Used for the word/letter sweep, whose
    // position and width come from the karaoke ramp rather than from a 0..1 progress.
    float xs;
    float xe;
    float cuts;
    vec4 activeColor;
    vec4 unsungColor;
    vec4 glowColor;
} ubuf;

layout(binding = 1) uniform sampler2D source;

void main() {
    vec4 tex = texture(source, qt_TexCoord0);
    float a = tex.a;
    if (a <= 0.001) {
        fragColor = vec4(0.0);
        return;
    }

    float fill;
    if (ubuf.cuts > 0.5) {
        // The viewer's lit gradient: linear ramp between the ramp edges, alpha 1
        // left of `xs` and 0 right of `xe` (band width 1/10 of the word).
        float lo = ubuf.xs;
        float hi = ubuf.xe;
        if (hi - lo < 1e-3)
            hi = lo + 1e-3;
        fill = clamp((hi - qt_TexCoord0.x) / (hi - lo), 0.0, 1.0);
    } else {
        float f = clamp(ubuf.feather, 0.02, 0.35);
        float edge = mix(-f, 1.0 + f, ubuf.progress);
        fill = clamp((edge + f - qt_TexCoord0.x) / (2.0 * f), 0.0, 1.0);
    }

    vec4 baseCol = mix(ubuf.unsungColor, ubuf.activeColor, fill);
    float outAlpha = clamp(a * baseCol.a * ubuf.qt_Opacity, 0.0, 1.0);

    fragColor = vec4(baseCol.rgb * a * ubuf.qt_Opacity, outAlpha);
}
