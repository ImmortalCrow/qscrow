#version 300 es
precision highp float;

in vec2 v_texcoord;
uniform sampler2D tex;
out vec4 fragColor;

// Warm blue-light reduction filter
void main() {
    vec4 pix = texture(tex, v_texcoord);
    vec3 color = pix.rgb;
    color.r = min(1.0, color.r * 1.03);
    color.g *= 0.90;
    color.b *= 0.68;
    fragColor = vec4(color, pix.a);
}
