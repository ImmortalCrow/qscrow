#version 300 es
precision highp float;

in vec2 v_texcoord;
uniform sampler2D tex;
out vec4 fragColor;

// Smart digital vibrance shader (inspired by HyDE / Hyprshade)
const float VIBRANCE = 0.28;
const vec3 LUMA_COEFF = vec3(0.212656, 0.715158, 0.072186);

void main() {
    vec4 pix = texture(tex, v_texcoord);
    vec3 color = pix.rgb;
    float luma = dot(LUMA_COEFF, color);
    float maxC = max(color.r, max(color.g, color.b));
    float minC = min(color.r, min(color.g, color.b));
    float sat = maxC - minC;
    float boost = VIBRANCE * (1.0 - sat);
    color = mix(vec3(luma), color, 1.0 + boost);
    fragColor = vec4(clamp(color, 0.0, 1.0), pix.a);
}
