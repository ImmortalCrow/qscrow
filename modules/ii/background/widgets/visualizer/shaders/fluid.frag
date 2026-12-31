#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 resolution;
    vec4 color1;
    vec4 color2;
    vec4 color3;
    float time;
    float bass;
    float fade;
    float bandCount;
    vec4 b0; vec4 b1; vec4 b2; vec4 b3;
    vec4 b4; vec4 b5; vec4 b6; vec4 b7;
    vec4 b8; vec4 b9; vec4 b10; vec4 b11; vec4 b12;
    vec4 p0; vec4 p1; vec4 p2; vec4 p3;
    vec4 p4; vec4 p5; vec4 p6; vec4 p7;
    vec4 p8; vec4 p9; vec4 p10; vec4 p11; vec4 p12;
};

float getBand(int idx) {
    int clamped = clamp(idx, 0, 51);
    int v = clamped / 4;
    int c = clamped - v * 4;
    vec4 row = vec4(0.0);
    if (v == 0) row = b0; else if (v == 1) row = b1; else if (v == 2) row = b2;
    else if (v == 3) row = b3; else if (v == 4) row = b4; else if (v == 5) row = b5;
    else if (v == 6) row = b6; else if (v == 7) row = b7; else if (v == 8) row = b8;
    else if (v == 9) row = b9; else if (v == 10) row = b10; else if (v == 11) row = b11;
    else row = b12;
    if (c == 0) return row.x;
    if (c == 1) return row.y;
    if (c == 2) return row.z;
    return row.w;
}

float sampleSpec(float x) {
    float maxIdx = max(bandCount - 1.0, 1.0);
    float f = clamp(x, 0.0, 1.0) * maxIdx;
    int i0 = int(floor(f));
    int i1 = min(i0 + 1, int(maxIdx));
    float t = fract(f);
    // Smooth Catmull-like cubic blend
    t = t * t * (3.0 - 2.0 * t);
    return mix(getBand(i0), getBand(i1), t);
}

void main() {
    vec2 uv = qt_TexCoord0;
    float yFromBottom = 1.0 - uv.y;
    float x = uv.x;

    // Smooth fluid domain warp driven by time and bass
    float w1 = sin(x * 5.2 + time * 1.45) * 0.045 + cos(x * 9.6 - time * 1.9) * 0.025;
    float w2 = sin(x * 3.8 - time * 1.15 + 1.4) * 0.055 + cos(x * 7.4 + time * 2.1) * 0.022;
    float specA = sampleSpec(clamp(x + w1 * 0.35, 0.0, 1.0));
    float specB = sampleSpec(clamp(x - w2 * 0.35, 0.0, 1.0));

    float h1 = clamp(0.10 + specA * 0.72 + w1 * (0.6 + bass * 0.9), 0.02, 0.96);
    float h2 = clamp(0.07 + specB * 0.62 + w2 * (0.6 + bass * 0.9), 0.02, 0.94);

    // Liquid filled layers with soft specular crest
    float fill1 = 1.0 - smoothstep(h1 - 0.035, h1 + 0.012, yFromBottom);
    float fill2 = 1.0 - smoothstep(h2 - 0.030, h2 + 0.012, yFromBottom);
    float crest1 = exp(-pow((yFromBottom - h1) * 26.0, 2.0));
    float crest2 = exp(-pow((yFromBottom - h2) * 26.0, 2.0));

    // Iridescent fluid swirl blend across x & height
    float swirl = 0.5 + 0.5 * sin(x * 6.0 - time * 0.8 + yFromBottom * 4.5);
    vec3 colA = mix(color1.rgb, color2.rgb, swirl);
    vec3 colB = mix(color2.rgb, color3.rgb, 1.0 - swirl);

    float gradFade = smoothstep(0.0, 0.35, yFromBottom) * 0.65 + 0.35;
    vec3 rgb = colA * (fill1 * 0.52 * gradFade)
             + colB * (fill2 * 0.48 * gradFade)
             + mix(color1.rgb, vec3(1.0), 0.35) * (crest1 * 0.55)
             + mix(color3.rgb, vec3(1.0), 0.25) * (crest2 * 0.45);

    float alpha = clamp(max(fill1 * 0.58, fill2 * 0.52) + crest1 * 0.45 + crest2 * 0.38, 0.0, 1.0);
    // Soft edge vignette so left/right borders taper cleanly
    alpha *= smoothstep(0.0, 0.04, x) * smoothstep(1.0, 0.96, x);
    alpha *= fade * qt_Opacity;
    fragColor = vec4(rgb * alpha, alpha);
}
