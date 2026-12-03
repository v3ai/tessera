#version 440
// Material over a MaterialBackdrop or a shared wallpaper blur: the part of the shared, already
// blurred backdrop that lies behind this item, with the material's saturation and shape mask.
// Same arithmetic as the final pass of a Material that blurs on its own (MultiEffect blur +
// saturation + hard mask), so both ways draw the same pixels.
// `dim` is a uniform black veil over the backdrop (the wallpaper's dim): darkening commutes with
// the blur and the saturation, so it is applied here and a dim ramp never re-blurs anything.
// Original work.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 area;          // this item in the backdrop texture: x, y, width, height (0..1)
    float saturation;
    float dim;
};

layout(binding = 1) uniform sampler2D source;
layout(binding = 2) uniform sampler2D maskSource;

void main()
{
    vec4 color = texture(source, area.xy + qt_TexCoord0 * area.zw);
    float gray = dot(color.rgb, vec3(0.299, 0.587, 0.114));
    color.rgb = mix(vec3(gray), color.rgb, 1.0 + saturation) * (1.0 - dim);
    // MultiEffect's default mask thresholds keep every pixel the shape touches at all.
    float m = texture(maskSource, qt_TexCoord0).a > 0.0 ? 1.0 : 0.0;
    fragColor = color * (m * qt_Opacity);
}
