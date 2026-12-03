#version 440

// Lava lamp (omarchy #20822): eight blobs as a metaball field; where the pulls add past one the pixel is lava, tinted by
// the blobs in proportion to their pull, so merging blobs blend. Lamp glass from paper, blobs from the palette.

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

bool lightTheme() { return dot(colPaper.rgb, vec3(0.299, 0.587, 0.114)) > 0.5; }
vec3 lift(vec3 c) { return lightTheme() ? min(c * 1.5, vec3(1.0)) : c; }

void main() {
    float aspect = iResolution.x / max(iResolution.y, 1.0);
    vec3 glass = lightTheme() ? vec3(0.07, 0.05, 0.06) : colPaper.rgb * 0.8;
    vec3 bright = lightTheme() ? colPaper.rgb : colInk.rgb;
    vec3 first = lift(colSeal.rgb);
    vec3 second = lift(colAccent.rgb);
    vec3 third = bright * 0.9;
    vec3 fourth = mix(first, bright, 0.5);

    vec2 p = vec2(qt_TexCoord0.x * aspect, qt_TexCoord0.y);
    // On a narrow screen the blobs are nearer each other, so they are smaller.
    float crowd = sqrt(min(aspect, 1.78) / 1.78);
    float field = 0.0;
    vec3 tint = vec3(0.0);
    for (int i = 0; i < 8; i++) {
        float n = float(i);
        vec2 center = vec2(aspect * (0.5 + 0.4 * sin(iTime * (0.09 + 0.017 * n) + n * 2.4)),
            0.5 + 0.44 * sin(iTime * (0.13 + 0.021 * n) + n * 1.7));
        float radius = (0.13 + 0.045 * sin(n * 3.1 + iTime * 0.2)) * crowd;
        vec2 away = p - center;
        float pull = radius * radius / (dot(away, away) + 0.0001);
        field += pull;
        float turn = mod(n, 4.0);
        tint += pull * (turn < 0.5 ? first : turn < 1.5 ? second : turn < 2.5 ? third : fourth);
    }
    tint /= field;
    // Lit from below, as a lamp is: warm at the bottom, dim at the top; thickest (brightest) mid-blob.
    vec3 color = glass * (0.6 + 0.6 * qt_TexCoord0.y);
    color += tint * 0.35 * smoothstep(0.25, 1.0, field);
    float inside = smoothstep(0.97, 1.03, field);
    float thickness = smoothstep(1.0, 3.5, field);
    vec3 lava = tint * (0.78 + 0.34 * thickness);
    fragColor = vec4(mix(color, lava, inside), 1.0) * qt_Opacity;
}
