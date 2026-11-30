#version 440
// Wallpaper style "waves": a sky gradient with a soft sun and three layered
// sine ridges. Original work. No loops, no texture reads.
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

float ridge(float x, float base, float amp, float freq, float ph)
{
    return base + amp * sin(x * freq + ph) + amp * 0.45 * sin(x * freq * 2.3 + ph * 1.7 + 1.3);
}

void main()
{
    vec2 uv = qt_TexCoord0;
    float x = uv.x * aspect;
    float y = uv.y;

    vec3 col = mix(c0.rgb, mix(c1.rgb, c2.rgb, 0.5), smoothstep(0.0, 0.7, y));

    // Sun / moon glow
    vec2 sc = vec2(aspect * (0.62 + 0.1 * sin(seed)), 0.26);
    float d = length(vec2(x, y) - sc);
    col = mix(col, c3.rgb, smoothstep(0.34, 0.0, d) * 0.55);
    col = mix(col, c3.rgb, smoothstep(0.075, 0.068, d));

    float e = 0.004;
    float r1 = ridge(x, 0.52, 0.035, 5.0, seed + 0.3);
    float r2 = ridge(x, 0.67, 0.040, 4.0, seed * 1.4 + 2.0);
    float r3 = ridge(x, 0.83, 0.040, 3.2, seed * 0.7 + 4.1);
    col = mix(col, mix(c1.rgb, c2.rgb, 0.35), smoothstep(r1 - e, r1 + e, y));
    col = mix(col, mix(c1.rgb, c2.rgb, 0.75), smoothstep(r2 - e, r2 + e, y));
    col = mix(col, mix(c0.rgb, c1.rgb, 0.55), smoothstep(r3 - e, r3 + e, y));
    // light falloff at the bottom keeps the dock readable
    col *= 1.0 - 0.18 * smoothstep(0.85, 1.0, y);

    col += (hash(gl_FragCoord.xy) + hash(gl_FragCoord.yx + 7.3) - 1.0) / 255.0;
    fragColor = vec4(col, 1.0) * qt_Opacity;
}
