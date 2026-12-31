#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float curlRadius;
    vec2 dragOrigin;
    vec2 dragPos;
    vec2 resolution;
};

layout(binding = 1) uniform sampler2D source;

void main() {
    vec2 uv = qt_TexCoord0;
    float aspect = max(0.5, resolution.x / max(1.0, resolution.y));
    vec2 scale = vec2(aspect, 1.0);

    vec2 originA = dragOrigin * scale;
    vec2 posA = dragPos * scale;
    vec2 v = posA - originA;
    float dragLen = length(v);

    // Idle state: show untouched screen snapshot
    if (dragLen < 0.0025) {
        vec4 s = texture(source, uv);
        fragColor = vec4(s.rgb, s.a) * qt_Opacity;
        return;
    }

    vec2 n = v / dragLen;
    // Crease line sits halfway between the dragged corner and the finger
    vec2 creaseCenter = originA + 0.5 * v;
    vec2 p = uv * scale;
    float d = dot(p - creaseCenter, n);
    float R = max(0.035, curlRadius);

    // Peeled-away area behind the crease: reveal underneath with a soft cast shadow
    if (d < 0.0) {
        float shadowAlpha = exp(d * 14.0) * 0.42;
        fragColor = vec4(0.0, 0.0, 0.0, shadowAlpha) * qt_Opacity;
        return;
    }

    // Reflect across the crease to test if the curled-over vinyl flap covers this pixel
    float bend = 0.0;
    if (d < R) {
        float t = clamp(d / R, 0.0, 1.0);
        // Subtle cylindrical foreshortening near the fold lip
        bend = R * 0.22 * (1.0 - sin(t * 1.5707963));
    }
    vec2 pRefl = p - (2.0 * d + bend) * n;
    vec2 uvRefl = pRefl / scale;

    bool insideBack = (uvRefl.x >= 0.0 && uvRefl.x <= 1.0 && uvRefl.y >= 0.0 && uvRefl.y <= 1.0);

    if (insideBack) {
        vec4 backTex = texture(source, uvRefl);
        // Vinyl-sticker paper backing with soft translucent bleed-through of the image
        vec3 paperTint = mix(backTex.rgb * 0.78, vec3(0.95, 0.94, 0.92), 0.62);

        // Soft 3D cylindrical lighting along the curl lip
        float foldShade = smoothstep(0.0, R * 0.22, d);
        float ridgeGlow = exp(-pow((d - R * 0.36) / max(0.01, R * 0.32), 2.0)) * 0.24;
        float flapEdge = min(min(uvRefl.x, 1.0 - uvRefl.x), min(uvRefl.y, 1.0 - uvRefl.y));
        float rimLine = 1.0 - smoothstep(0.0, 0.004, flapEdge);

        vec3 col = paperTint * (0.76 + 0.24 * foldShade) + vec3(ridgeGlow);
        col = mix(col, vec3(1.0), rimLine * 0.35);
        fragColor = vec4(col, 1.0) * qt_Opacity;
        return;
    }

    // Flat unpeeled desktop with a subtle drop shadow next to the folded lip
    vec4 frontTex = texture(source, uv);
    float underShadow = 1.0 - exp(-d / (R * 0.65)) * 0.26;
    fragColor = vec4(frontTex.rgb * underShadow, frontTex.a) * qt_Opacity;
}
