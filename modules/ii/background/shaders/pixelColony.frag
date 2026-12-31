#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float progress;
    float time;
    vec2 aspectRatio;
};

layout(binding = 1) uniform sampler2D source1;
layout(binding = 2) uniform sampler2D source2;

float hash21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

vec2 hash22(vec2 p) {
    float n = sin(dot(p, vec2(127.1, 311.7)));
    return fract(vec2(262144.0, 32768.0) * n);
}

float valueNoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void main() {
    vec2 uv = qt_TexCoord0;
    vec4 c1 = texture(source1, uv);
    vec4 c2 = texture(source2, uv);

    // Crisp pixel-colony grid (proportional to screen aspect ratio)
    float gridY = 64.0;
    float gridX = floor(gridY * max(1.0, aspectRatio.x));
    vec2 cell = floor(uv * vec2(gridX, gridY));
    vec2 cellUv = (cell + 0.5) / vec2(gridX, gridY);
    vec2 p = vec2(cellUv.x * max(1.0, aspectRatio.x), cellUv.y);

    // Organic Voronoi colony distance across 5x3 seed tiles
    vec2 tileUv = p * 3.2;
    vec2 tileId = floor(tileUv);
    vec2 tileF = fract(tileUv);

    float minDist = 10.0;
    float seedDelay = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 nb = vec2(float(x), float(y));
            vec2 id = tileId + nb;
            vec2 rnd = hash22(id);
            vec2 seedPos = nb + 0.18 + 0.64 * rnd;
            float d = length(tileF - seedPos);
            if (d < minDist) {
                minDist = d;
                seedDelay = hash21(id + vec2(17.3, 9.1)) * 0.36;
            }
        }
    }

    // Perturb colony border with organic cellular noise + per-pixel jitter
    float n = valueNoise(cell * 0.22) * 0.24 + hash21(cell) * 0.14;
    float threshold = seedDelay + minDist * 0.55 + n;

    // Normalize progress so 0.0 is 100% source1 and 1.0 is 100% source2
    float pScaled = progress * 1.48 - 0.06;
    float revealed = step(threshold, pScaled);

    // Luminous pixel frontier rim on newly colonized cells
    float frontier = step(threshold, pScaled) * (1.0 - step(threshold, pScaled - 0.085));
    float endFade = smoothstep(0.0, 0.08, progress) * (1.0 - smoothstep(0.90, 1.0, progress));

    vec4 base = mix(c1, c2, revealed);
    vec3 glowColor = mix(c2.rgb, vec3(1.0), 0.45);
    base.rgb = mix(base.rgb, glowColor, frontier * endFade * 0.55);

    fragColor = base * qt_Opacity;
}
