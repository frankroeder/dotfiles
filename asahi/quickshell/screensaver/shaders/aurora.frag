#version 440

// Aurora (omarchy #20822): three light curtains over black hills, mirrored in a lake. Night sky whatever the theme;
// the curtains run accent → bright → seal from the saver palette.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float iTime;
    vec2 iResolution;
    vec4 colPaper;
    vec4 colInk;
    vec4 colAccent;
    vec4 colSeal;
};

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
bool lightTheme() { return dot(colPaper.rgb, vec3(0.299, 0.587, 0.114)) > 0.5; }
vec3 lift(vec3 c) { return lightTheme() ? min(c * 1.5, vec3(1.0)) : c; }

// Smooth noise along a line, for rays that never repeat like a comb.
float noise(float x) {
    float i = floor(x);
    float f = fract(x);
    f = f * f * (3.0 - 2.0 * f);
    return mix(hash(vec2(i, 7.0)), hash(vec2(i + 1.0, 7.0)), f);
}

// One curtain: a wavy lower edge, brightest just above it, fading upward through three colours, in drifting rays.
vec3 curtain(vec2 p, float offset, float speed, vec3 low, vec3 mid, vec3 high) {
    float t = iTime * speed + offset * 3.0;
    float edge = 0.3 + offset * 0.05 + 0.1 * sin(p.x * 1.1 + t) + 0.06 * sin(p.x * 2.3 - t * 1.4 + offset)
        + 0.025 * sin(p.x * 5.7 + t * 2.1);
    float above = p.y - edge;
    float rays = 0.35 + 0.65 * noise(p.x * 9.0 + sin(p.x * 1.7 + t) * 2.5 + offset * 11.0);
    rays *= 0.75 + 0.25 * noise(p.x * 31.0 - t * 2.0);
    float glow = smoothstep(-0.05, 0.03, above) * exp(-max(above, 0.0) * (2.6 + offset * 0.3));
    vec3 tint = mix(low, mid, smoothstep(0.02, 0.2, above));
    tint = mix(tint, high, smoothstep(0.15, 0.45, above));
    return tint * glow * rays;
}

void main() {
    float aspect = iResolution.x / max(iResolution.y, 1.0);
    vec3 sky = lightTheme() ? vec3(0.03, 0.04, 0.07) : colPaper.rgb * 0.6;
    vec3 bright = lightTheme() ? colPaper.rgb : colInk.rgb;
    vec3 low = lift(colAccent.rgb);
    vec3 mid = mix(low, bright, 0.45);
    vec3 high = lift(colSeal.rgb);

    vec2 p = vec2(qt_TexCoord0.x * aspect, 1.0 - qt_TexCoord0.y);   // p.y counts up from the bottom
    float horizon = 0.16;
    vec3 color;
    if (p.y >= horizon) {
        color = sky * (0.5 + 0.5 * p.y);
        vec2 cell = floor(p * 55.0);
        vec2 spot = vec2(hash(cell + 1.0), hash(cell + 2.0)) * 0.6 + 0.2;
        float star = step(0.93, hash(cell)) * smoothstep(0.1, 0.0, length(fract(p * 55.0) - spot));
        color += star * (0.5 + 0.4 * sin(iTime * 1.7 + hash(cell + 9.0) * 6.28));
        color += curtain(p, 0.0, 0.2, low, mid, high) * 1.5;
        color += curtain(p + vec2(2.7, 0.0), 1.7, 0.15, low, mid, high) * 1.1;
        color += curtain(p + vec2(5.1, 0.0), 3.1, 0.1, low, mid, high) * 0.9;
    } else {
        // The lake: a blurred, dimmer, upside-down copy of the two nearest curtains.
        vec2 mirror = vec2(p.x + 0.01 * sin(p.y * 90.0 + iTime * 1.5), 2.0 * horizon - p.y);
        vec3 reflected = curtain(mirror, 0.0, 0.2, low, mid, high) * 1.5 + curtain(mirror + vec2(2.7, 0.0), 1.7, 0.15, low, mid, high) * 1.1;
        color = sky * 0.35 + reflected * 0.38;
    }
    // Hills stand black between the two.
    float hills = horizon + 0.03 + 0.03 * sin(p.x * 2.1 + 1.0) + 0.018 * sin(p.x * 5.3) + 0.007 * sin(p.x * 17.0);
    color *= 1.0 - smoothstep(horizon - 0.004, horizon, p.y) * smoothstep(hills + 0.003, hills - 0.003, p.y);
    fragColor = vec4(color, 1.0) * qt_Opacity;
}
