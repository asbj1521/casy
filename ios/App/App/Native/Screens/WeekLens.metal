#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// The drop over the week's numbers while the day changes (#288). Apple's own glass only blurs
// what is straight behind it: over a number on white paper, a milky disc. This one is a lens:
// what lies under it is magnified in the middle and bent along the rim, where the numbers
// beside it are drawn in, split a little into colours as glass does.
//
// The drop is a circle drawn out from `tail` to `head`, `radius` wide; `lift` is how much of
// it is glass, 0 (nothing) to 1. `paper` is what the numbers are written on, `ink` what with.
// Lengths in the view's points.
[[ stitchable ]]
half4 casyLens(float2 position, SwiftUI::Layer layer, float2 tail, float2 head, float radius,
               float lift, half4 paper, half4 ink) {
    float2 along = head - tail;
    float reach = max(dot(along, along), 0.0001);
    float2 middle = tail + along * clamp(dot(position - tail, along) / reach, 0.0, 1.0);
    float2 off = position - middle;
    float dist = length(off);

    half4 under = layer.sample(position);
    // Its shadow on the paper, a little below it.
    float below = max(0.0, length(off - float2(0.0, 2.5)) - radius);
    half shadow = half(0.15 * lift * exp(-below * below / 22.0));
    half4 beside = half4(under.rgb * (1.0h - shadow), under.a + shadow * (1.0h - under.a));
    if (dist > radius + 1.0) { return beside; }

    float2 out = dist > 0.001 ? off / dist : float2(0.0);
    float rho = min(dist / radius, 1.0);
    // The middle larger, the rim pulling in what is beside it.
    float rim = smoothstep(0.5, 1.0, rho);
    float2 seen = middle + off * (1.0 - 0.17 * lift * (1.0 - rho * rho)) + out * (radius * 0.34 * lift * rim * rim);
    float2 split = out * (1.2 * lift * rim * rim);
    half4 r = layer.sample(seen + split);
    half4 g = layer.sample(seen);
    half4 b = layer.sample(seen - split);
    half3 colour = half3(r.r + (1.0h - r.a) * paper.r, g.g + (1.0h - g.a) * paper.g, b.b + (1.0h - b.a) * paper.b);

    // A breath of body, darker towards the rim, and light caught from above and thrown out below.
    half body = half(0.012 + 0.05 * smoothstep(0.62, 1.0, rho));
    colour = mix(colour, ink.rgb, body);
    float edge = smoothstep(radius - 2.0, radius - 0.6, dist);
    float facing = dot(out, normalize(float2(-0.45, -0.9)));
    half light = half(edge * (0.95 * pow(max(facing, 0.0), 1.6) + 0.7 * pow(max(-facing, 0.0), 2.4)));
    half line = half(edge * 0.2) * (1.0h - light);
    colour = mix(colour, ink.rgb, line);
    colour = mix(colour, half3(1.0h), light);

    half inside = half(1.0 - smoothstep(radius - 0.5, radius + 0.5, dist)) * half(smoothstep(0.0, 0.3, lift));
    return mix(beside, half4(colour, 1.0h), inside);
}
