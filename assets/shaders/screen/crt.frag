#version 300 es
precision highp float;

in vec2 v_texcoord;
uniform sampler2D tex;
out vec4 fragColor;

// Retro CRT scanlines + subtle chromatic edge & vignette
void main() {
    vec2 uv = v_texcoord;
    float shift = 0.0008;
    float r = texture(tex, vec2(uv.x + shift, uv.y)).r;
    float g = texture(tex, uv).g;
    float b = texture(tex, vec2(uv.x - shift, uv.y)).b;
    vec3 color = vec3(r, g, b);

    // Subtle horizontal scanlines
    float scan = 0.90 + 0.10 * sin(uv.y * 1080.0 * 3.14159);
    color *= scan;

    // Gentle CRT vignette
    vec2 centered = uv - 0.5;
    float vig = 1.0 - dot(centered, centered) * 0.45;
    color *= clamp(vig, 0.65, 1.0);

    fragColor = vec4(clamp(color, 0.0, 1.0), 1.0);
}
