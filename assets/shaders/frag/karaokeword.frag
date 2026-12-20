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
    float edge;
    float f;
    if (ubuf.cuts > 0.5) {
        // The band is the sweep's own width (1/10 of a word), so a short and a long
        // word keep the same soft edge and only the travel differs.
        float lo = ubuf.xs;
        float hi = ubuf.xe;
        if (hi - lo < 1e-3)
            hi = lo + 1e-3;
        f = clamp((hi - lo) * 0.5, 0.004, 0.5);
        edge = lo;
        fill = 1.0 - smoothstep(lo, hi, qt_TexCoord0.x);
    } else {
        f = clamp(ubuf.feather, 0.02, 0.35);
        edge = mix(-f, 1.0 + f, ubuf.progress);
        fill = 1.0 - smoothstep(edge - f, edge + f, qt_TexCoord0.x);
    }

    // Subtle leading-edge shimmer right across the active sweep frontier
    float distToEdge = abs(qt_TexCoord0.x - edge);
    float leadGlow = exp(-pow(distToEdge / max(f * 1.15, 0.04), 2.0)) * ubuf.glowBoost;

    vec4 baseCol = mix(ubuf.unsungColor, ubuf.activeColor, fill);
    vec3 rgb = clamp(baseCol.rgb + ubuf.glowColor.rgb * leadGlow * 0.45, 0.0, 1.0);
    float outAlpha = clamp(a * baseCol.a * ubuf.qt_Opacity, 0.0, 1.0);

    fragColor = vec4(rgb * outAlpha, outAlpha);
}
