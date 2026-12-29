#version 300 es
precision highp float;

in vec2 v_texcoord;
uniform sampler2D tex;
out vec4 fragColor;

// Warm low-glare e-paper reading mode
void main() {
    vec4 pix = texture(tex, v_texcoord);
    vec3 c = pix.rgb;
    vec3 sepia = vec3(
        dot(c, vec3(0.393, 0.769, 0.189)),
        dot(c, vec3(0.349, 0.686, 0.168)),
        dot(c, vec3(0.272, 0.534, 0.131))
    );
    vec3 mixed = mix(c, sepia, 0.55);
    // Gentle paper brightness & contrast softening
    mixed = (mixed - 0.5) * 0.90 + 0.48;
    fragColor = vec4(clamp(mixed, 0.0, 1.0), pix.a);
}
