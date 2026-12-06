#version 440
// AppSurfaceView's edge fill: one colour for the strip below a client buffer that ends early.
// `source` is the buffer's bottom row captured N texels wide; the result is the most common
// colour among them (the texel with the most others within EPS on every channel), so the
// app's background wins over text, icons or dividers that cross the row. Stretching the row
// itself drew each of those as a line down the strip. The item is rendered into a 1x1 layer,
// so the N x N comparisons run for one pixel per update, not for the whole strip.
// Original work.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
};

layout(binding = 1) uniform sampler2D source;

const int N = 32;           // texels across the row (AppSurfaceView's edgeRow.textureSize)
const float EPS = 0.02;     // channels closer than this count as the same colour (about 5/255)

vec4 texel(int i)
{
    return texture(source, vec2((float(i) + 0.5) / float(N), 0.5));
}

void main()
{
    vec4 best = texel(0);
    int bestCount = 0;
    for (int i = 0; i < N; ++i) {
        vec4 c = texel(i);
        int count = 0;
        for (int j = 0; j < N; ++j) {
            vec4 d = abs(texel(j) - c);
            if (max(max(d.r, d.g), max(d.b, d.a)) < EPS)
                ++count;
        }
        if (count > bestCount) {
            bestCount = count;
            best = c;
        }
    }
    fragColor = best * qt_Opacity;
}
