#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 resolution;
    float angleStart;
    float angleEnd;
    float hubRadius;
    float dimAmount;
    vec4 dividerColor;
    vec4 focusColor;
    float isFocused;
};

layout(binding = 1) uniform sampler2D source;

void main() {
    vec2 px = qt_TexCoord0 * resolution;
    // Pivot sits at bottom-center (resolution.x * 0.5, resolution.y)
    vec2 pivot = vec2(resolution.x * 0.5, resolution.y);
    vec2 v = px - pivot;

    // Distance from bottom-center hub
    float dist = length(v);
    if (dist < hubRadius - 1.5) {
        fragColor = vec4(0.0);
        return;
    }

    // Angle from straight-up (-Y axis in QML screen coords):
    // 0 = straight up, -PI/2 = left horizontal, +PI/2 = right horizontal
    float theta = atan(v.x, -v.y);

    // Anti-alias edge in angular space based on pixel arc width (~1.2px / dist)
    float aa = max(1.3 / max(dist, 20.0), 0.0012);
    float leftEdge  = smoothstep(angleStart - aa, angleStart + aa, theta);
    float rightEdge = 1.0 - smoothstep(angleEnd - aa, angleEnd + aa, theta);
    float hubMask   = smoothstep(hubRadius - 1.2, hubRadius + 1.2, dist);
    float wedgeMask = leftEdge * rightEdge * hubMask;

    if (wedgeMask <= 0.001) {
        fragColor = vec4(0.0);
        return;
    }

    vec4 tex = texture(source, qt_TexCoord0);
    // Slightly dim non-focused side blades so the wide center hero wedge pops
    vec3 col = mix(tex.rgb, tex.rgb * (1.0 - dimAmount), 1.0 - isFocused);

    // Crisp luminous radial divider lines along wedge seams
    float borderPx = isFocused > 0.5 ? 2.4 : 1.4;
    float borderAng = borderPx / max(dist, 20.0);
    float nearLeft  = 1.0 - smoothstep(0.0, borderAng, abs(theta - angleStart));
    float nearRight = 1.0 - smoothstep(0.0, borderAng, abs(theta - angleEnd));
    float rim = max(nearLeft, nearRight);
    vec4 bCol = isFocused > 0.5 ? focusColor : dividerColor;
    col = mix(col, bCol.rgb, rim * bCol.a);

    float alpha = wedgeMask * tex.a * qt_Opacity;
    fragColor = vec4(col * alpha, alpha);
}
