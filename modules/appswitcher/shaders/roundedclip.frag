// roundedclip.frag - draws a card's layer clipped to a rounded rectangle computed
// analytically (signed distance), instead of sampling a second offscreen mask layer.
// Original work.
//
// The visible shape is the full card width and `visH` tall, centred vertically, with
// corner radius `radius` (all in card points). A pixel is kept when the shape covers
// any of it (distance below half a screen pixel), which matches the hard-threshold
// mask the card used before (MultiEffect mask over an antialiased Rectangle).
#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;      // card size in points
    float visH;     // visible height in points
    float radius;   // corner radius in points
    float pixel;    // one screen pixel in points
};
layout(binding = 1) uniform sampler2D source;

void main() {
    vec2 p = qt_TexCoord0 * size;
    vec2 halfSize = vec2(size.x, visH) * 0.5;
    float r = min(radius, min(halfSize.x, halfSize.y));
    vec2 q = abs(p - size * 0.5) - (halfSize - vec2(r));
    float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
    float m = d < 0.5 * pixel ? 1.0 : 0.0;
    fragColor = texture(source, qt_TexCoord0) * (m * qt_Opacity);
}
