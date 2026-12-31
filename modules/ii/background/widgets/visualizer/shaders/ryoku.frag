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
    return mix(getBand(i0), getBand(i1), t * t * (3.0 - 2.0 * t));
}

void main() {
    vec2 uv = qt_TexCoord0;
    float y = 1.0 - uv.y;
    float x = uv.x;

    // Symmetrical mirrored spectrum so waves bloom gracefully from center
    float symX = abs(x * 2.0 - 1.0);
    float amp = sampleSpec(symX);
    float env = pow(1.0 - symX * 0.65, 1.35);

    // Three harmonic Ryoku wave ribbons
    float r1 = 0.24 + (sin(x * 9.0 + time * 2.4) * 0.14 + 0.36) * amp * env + bass * 0.06;
    float r2 = 0.18 + (sin(x * 13.0 - time * 1.9 + 1.2) * 0.12 + 0.30) * sampleSpec(clamp(symX * 0.85 + 0.08, 0.0, 1.0)) * env;
    float r3 = 0.13 + (cos(x * 6.5 + time * 1.5 + 2.3) * 0.10 + 0.24) * sampleSpec(clamp(symX * 0.7 + 0.15, 0.0, 1.0)) * env;

    // Crisp luminous ribbon lines + soft under-glow
    float line1 = exp(-abs(y - r1) * 42.0);
    float line2 = exp(-abs(y - r2) * 46.0);
    float line3 = exp(-abs(y - r3) * 52.0);

    float glow1 = exp(-abs(y - r1) * 8.5) * 0.34;
    float glow2 = exp(-abs(y - r2) * 9.5) * 0.28;
    float underFill = (1.0 - smoothstep(0.0, r1, y)) * 0.18;

    vec3 rgb = color1.rgb * (line1 * 0.95 + glow1 + underFill)
             + color2.rgb * (line2 * 0.85 + glow2)
             + color3.rgb * (line3 * 0.80);
    // White-hot core on the main ribbon peak
    rgb += vec3(0.35) * pow(line1, 3.0);

    float alpha = clamp(line1 + line2 * 0.85 + line3 * 0.75 + glow1 + glow2 + underFill, 0.0, 1.0);
    alpha *= smoothstep(0.0, 0.03, x) * smoothstep(1.0, 0.97, x);
    alpha *= fade * qt_Opacity;
    fragColor = vec4(rgb * alpha, alpha);
}
