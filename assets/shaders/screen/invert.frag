#version 300 es
precision highp float;

in vec2 v_texcoord;
uniform sampler2D tex;
out vec4 fragColor;

// High-contrast color inversion
void main() {
    vec4 pix = texture(tex, v_texcoord);
    fragColor = vec4(1.0 - pix.rgb, pix.a);
}
