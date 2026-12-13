#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

/// The Qibla drop's edge, as FerroShape draws it: radius (in units of R) at angle `th`,
/// where th = 0 points up the screen and grows clockwise.
static float dropRadius(float th, float angle, float s, float calm, float t) {
    float w = th - angle;
    w = atan2(sin(w), cos(w));
    float back = abs(w) - M_PI_F;
    float r = 1.0 + s * exp(-w * w / (2.0 * 0.64)) - 0.18 * s * exp(-back * back / (2.0 * 0.81));
    r += calm * (0.022 * sin(3.0 * th + t * 0.9) + 0.014 * sin(5.0 * th - t * 1.3));
    r *= 1.0 + 0.01 * sin(t * 2.1);
    return r;
}

/// The drop as a lens of clear glass over whatever is drawn beneath it: the middle magnifies,
/// light bends hard at the rim and splits a little into colour there, a thin bright edge catches
/// the light from the top left, one soft highlight. No tint: everything seen is the backdrop, bent.
[[ stitchable ]] half4 qiblaLens(float2 pos, SwiftUI::Layer layer, float2 centre, float R, float angle,
                                 float s, float calm, float t) {
    float2 d = pos - centre;
    float dist = length(d);
    float th = atan2(d.x, -d.y);
    float rr = dropRadius(th, angle, s, calm, t) * R;
    float e = dist / max(rr, 1.0);

    half4 outside = layer.sample(pos);
    if (e > 1.03) {
        // A faint contact shadow hugging the outside of the edge.
        float sh = (1.0 - smoothstep(1.0, 1.12, e)) * 0.16;
        return half4(outside.rgb * half(1.0 - sh), outside.a);
    }

    // Magnified in the middle, bent inward at the rim.
    float rim = smoothstep(0.72, 1.0, e);
    float mag = 0.62 + 0.38 * pow(e, 2.0) - 0.3 * rim * rim;
    float split = 0.035 * rim * rim;
    half r = layer.sample(centre + d * (mag - split)).r;
    half g = layer.sample(centre + d * mag).g;
    half b = layer.sample(centre + d * (mag + split)).b;
    half3 col = half3(r, g, b);

    // Thickness: the glass is a touch brighter in its body and darker just inside the edge.
    col = col * half(1.0 - 0.18 * smoothstep(0.82, 0.97, e)) + half(0.035 * (1.0 - e));

    // The edge: a fine line of light, strongest facing the light (top left), with a fainter
    // reflection on the opposite side.
    float2 n = d / max(dist, 1.0);
    float facing = dot(n, normalize(float2(-0.55, -0.83)));
    float line = smoothstep(0.955, 0.99, e) * (1.0 - smoothstep(0.99, 1.0, e) * 0.6);
    col += half(line * (0.28 + 0.6 * max(facing, 0.0) + 0.3 * max(-facing, 0.0)));

    // One soft highlight, as on Apple's glass.
    float2 sp = (pos - (centre + float2(-0.36, -0.46) * R)) / float2(R * 0.26, R * 0.14);
    col += half(0.22 * exp(-dot(sp, sp)));

    half4 inside = half4(min(col, half3(1.0)), 1.0);
    return mix(inside, outside, half(smoothstep(0.994, 1.006, e)));
}
