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

void main() {
    vec2 uv = qt_TexCoord0;
    // Diagonal flowing Ryoku wave front sweeping smoothly across the monitor
    float diag = uv.x * 0.72 + uv.y * 0.28;
    float wave = sin(uv.y * 10.5 + time * 4.0) * 0.045
               + cos(uv.y * 19.0 - time * 3.1) * 0.020;

    float front = progress * 1.30 - 0.15;
    float d = (diag + wave) - front;

    // Gentle liquid refraction near the wave crest
    float band = exp(-pow(d * 14.0, 2.0));
    vec2 disp = vec2(sin(uv.y * 22.0 + time * 5.0), cos(uv.x * 18.0 - time * 4.0)) * (0.018 * band);

    vec4 c1 = texture(source1, clamp(uv + disp, 0.0, 1.0));
    vec4 c2 = texture(source2, clamp(uv - disp * 0.6, 0.0, 1.0));

    float mask = 1.0 - smoothstep(-0.04, 0.04, d);
    vec4 mixed = mix(c1, c2, mask);
    // Subtle luminous pearl shimmer along the sweeping edge
    mixed.rgb += vec3(0.14, 0.18, 0.22) * band * sin(progress * 3.14159265);
    fragColor = mixed * qt_Opacity;
}
