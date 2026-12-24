#version 440

// Colors a stroke map of menus/SkyPaint.js, which documents the channels.
// Colors arrive in OKLab: blends match lc() in menus/SkyScene.js.
//
// Quickshell loads the compiled paint.frag.qsb. Rebuild after every edit, in this folder:
//   nix shell nixpkgs#qt6.qtshadertools --command qsb --qt6 -o paint.frag.qsb paint.frag

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float relief;    // strength of the light on the ridges of the paint
    vec2 texel;      // one step across the map, 1 / size
    vec4 deep;       // color at tone 0
    vec4 mid;        // color at tone 0.5
    vec4 lit;        // color at tone 1
    vec4 glow;       // color of the light source, strength in w
    vec2 glowAt;     // light source, in (across, tone)
    vec2 glowReach;  // 1 / reach of the light, in (across, tone)
};

layout(binding = 1) uniform sampler2D source;

vec3 toSrgb(vec3 lab) {
    float l = lab.x + 0.3963377774 * lab.y + 0.2158037573 * lab.z;
    float m = lab.x - 0.1055613458 * lab.y - 0.0638541728 * lab.z;
    float s = lab.x - 0.0894841775 * lab.y - 1.2914855480 * lab.z;
    vec3 c = vec3(l * l * l, m * m * m, s * s * s);
    c = clamp(mat3(4.0767416621, -1.2684380046, -0.0041960863,
                   -3.3077115913, 2.6097574011, -0.7034186147,
                   0.2309699292, -0.3413193965, 1.7076147010) * c, 0.0, 1.0);
    return mix(12.92 * c, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

void main() {
    vec4 map = texture(source, qt_TexCoord0);
    if (map.a < 0.004) {
        fragColor = vec4(0.0);
        return;
    }
    vec3 paint = map.rgb / map.a;   // the Canvas premultiplies

    float tone = paint.r * 2.0;
    vec3 lab = tone < 1.0 ? mix(deep.xyz, mid.xyz, tone) : mix(mid.xyz, lit.xyz, tone - 1.0);

    // All pixels of a stroke carry one place, so light spreads stroke by stroke.
    float near = max(0.0, 1.0 - length((vec2(paint.g, paint.r) - glowAt) * glowReach));
    lab = mix(lab, glow.xyz, glow.w * near * near);

    // Light from the upper left on the thickness of the paint.
    float rise = texture(source, qt_TexCoord0 + texel).b - texture(source, qt_TexCoord0 - texel).b;
    lab.x += relief * (0.35 * rise * map.a + 0.12 * (paint.b - 0.5));

    fragColor = vec4(toSrgb(lab), 1.0) * map.a * qt_Opacity;
}
