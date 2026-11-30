#version 440
// Wallpaper style "mesh": four soft colour blobs blended by inverse distance.
// Original work. Cheap: 4 iterations, no texture reads, no branches.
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

void main()
{
    vec2 uv = qt_TexCoord0;
    vec2 p = vec2(uv.x * aspect, uv.y);
    vec2 s = vec2(sin(seed * 1.7), cos(seed * 1.3)) * 0.12;
    // Anchors (portrait composition): top-left, right-middle, bottom-left, bottom-right.
    vec2 a0 = vec2(0.10 * aspect, 0.05) + s;
    vec2 a1 = vec2(0.95 * aspect, 0.40) - s.yx;
    vec2 a2 = vec2(0.05 * aspect, 0.78) + s.yx;
    vec2 a3 = vec2(0.85 * aspect, 1.02) - s;
    float w0 = 1.0 / (pow(dot(p - a0, p - a0), 1.2) + 0.02);
    float w1 = 1.0 / (pow(dot(p - a1, p - a1), 1.2) + 0.02);
    float w2 = 1.0 / (pow(dot(p - a2, p - a2), 1.2) + 0.02);
    float w3 = 1.0 / (pow(dot(p - a3, p - a3), 1.2) + 0.02);
    vec3 col = (c0.rgb * w0 + c1.rgb * w1 + c2.rgb * w2 + c3.rgb * w3) / (w0 + w1 + w2 + w3);
    col += (hash(gl_FragCoord.xy) + hash(gl_FragCoord.yx + 7.3) - 1.0) / 255.0; // dither, hides banding
    fragColor = vec4(col, 1.0) * qt_Opacity;
}
