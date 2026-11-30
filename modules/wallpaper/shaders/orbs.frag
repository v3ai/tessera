#version 440
// Wallpaper style "orbs": a deep gradient with large soft glowing discs.
// Original work. Five fixed discs, no loops, no texture reads.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float seed;
    float aspect;
    vec4 c0;
    vec4 c1;
    vec4 c2;
    vec4 c3;
};

float hash(vec2 p)
{
    return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

vec3 orb(vec3 col, vec2 p, vec2 c, float r, vec3 oc, float a)
{
    float d = length(p - c) / r;
    float m = 1.0 - smoothstep(0.0, 1.0, d);
    return mix(col, oc, m * m * a);
}

void main()
{
    vec2 uv = qt_TexCoord0;
    vec2 p = vec2(uv.x * aspect, uv.y);
    vec2 s = vec2(sin(seed * 1.9), cos(seed * 1.1)) * 0.08;

    vec3 col = mix(c0.rgb, mix(c0.rgb, c1.rgb, 0.35), uv.y);
    col = orb(col, p, vec2(0.20 * aspect, 0.20) + s,            0.55, c1.rgb, 0.95);
    col = orb(col, p, vec2(0.90 * aspect, 0.45) - s,            0.60, c3.rgb, 0.85);
    col = orb(col, p, vec2(0.30 * aspect, 0.72) + s.yx,         0.65, c2.rgb, 0.90);
    col = orb(col, p, vec2(0.95 * aspect, 0.95) - s.yx,         0.50, c1.rgb, 0.80);
    col = orb(col, p, vec2(0.55 * aspect, 0.50) + s * 0.5,      0.30, c2.rgb, 0.50);

    col += (hash(gl_FragCoord.xy) + hash(gl_FragCoord.yx + 7.3) - 1.0) / 255.0;
    fragColor = vec4(col, 1.0) * qt_Opacity;
}
