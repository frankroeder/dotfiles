#version 440

// Tray icons in the bar's ink when they are mono: grey / white panel icons (made for a dark panel: Telegram, Nextcloud,
// Grok Bot) vanished on a light bar. A 12×12 sample grid decides per icon: up to half of its opaque samples may be
// coloured (a status badge), and those pixels keep their colour; a colourful icon keeps all of its own.
// Compile: /usr/lib64/qt6/bin/qsb --glsl 300es,330 --hlsl 50 --msl 12 -o tray_mono.frag.qsb tray_mono.frag

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 ink;
};
layout(binding = 1) uniform sampler2D source;

// max - min of the straight (not premultiplied) colour: 0 for grey, white and black.
float chroma(vec4 c) {
    vec3 rgb = c.rgb / max(c.a, 1e-4);
    return max(rgb.r, max(rgb.g, rgb.b)) - min(rgb.r, min(rgb.g, rgb.b));
}

void main() {
    float seen = 0.0, coloured = 0.0;
    for (int y = 0; y < 12; y++)
        for (int x = 0; x < 12; x++) {
            vec4 s = texture(source, (vec2(x, y) + 0.5) / 12.0);
            if (s.a > 0.5) { seen += 1.0; if (chroma(s) > 0.2) coloured += 1.0; }
        }
    vec4 c = texture(source, qt_TexCoord0);
    bool inked = coloured <= 0.5 * seen && chroma(c) <= 0.2;
    fragColor = (inked ? vec4(ink.rgb, 1.0) * c.a : c) * qt_Opacity;
}
