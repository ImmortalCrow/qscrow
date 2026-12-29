#version 300 es
precision highp float;

in vec2 v_texcoord;
uniform sampler2D tex;
out vec4 fragColor;

// Smooth extra night dimmer (for dark rooms below minimum backlight)
void main() {
    vec4 pix = texture(tex, v_texcoord);
    fragColor = vec4(pix.rgb * 0.68, pix.a);
}
