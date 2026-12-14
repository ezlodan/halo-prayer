#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// Clear glass, drawn as what it does to the light behind it. The middle is all but invisible; a
// rounded bevel along the edge bends what's behind inward, harder the nearer the edge, and splits
// it a little into colour. A thin line of light runs round the edge, brightest where it faces the
// light and, fainter, opposite. No tint.

/// Folds of light behind the glass: a few broad sheets that share a curve and drift, each clean on
/// one side and soft on the other, like silk. Worked out per pixel rather than drawn, so they
/// never band and the lens bends them at full detail.
static float3 folds(float2 p, float2 focus, float t, float3 a, float3 b, float3 c) {
    const float2 along = normalize(float2(0.66, -0.75));
    float2 q = (p - focus) / 190.0;
    float x = dot(q, along), y = dot(q, float2(-along.y, along.x));
    y += 0.24 * sin(x * 1.7 + t * 0.12) + 0.06 * sin(x * 3.1 - t * 0.17);
    float3 sum = 0;
    for (int i = 0; i < 4; i++) {
        float k = float(i);
        float at = -0.62 + 0.36 * k + 0.1 * sin(x * (1.2 + 0.3 * k) + t * (0.1 + 0.02 * k) + k * 2.1);
        float w = 0.4 + 0.1 * sin(x * 1.4 + k * 1.7 + t * 0.09);
        float u = (y - at) / w;
        float body = smoothstep(-0.05, 0.03, u) * exp(-max(u, 0.0) * 2.4);
        float3 tone = k < 1.5 ? mix(a, b, k) : mix(b, c, k - 1.0 - 0.5 * (k - 1.0));
        sum += tone * body * (0.75 + 0.25 * sin(k * 2.4 + t * 0.2));
    }
    return sum * exp(-x * x * 0.5) * exp(-y * y * 0.6);
}

/// A grain finer than the eye sees, to keep dark gradients from stepping.
static float grain(float2 p) { return (fract(sin(dot(floor(p * 3.0), float2(12.9898, 78.233))) * 43758.5453) - 0.5) / 255.0; }

/// What lies behind the glass: the sky as drawn, and the folds of light on it.
struct Behind {
    SwiftUI::Layer layer;
    float2 focus;
    float t, strength;
    float3 a, b, c;
    half3 at(float2 p) const { return layer.sample(p).rgb + half3(folds(p, focus, t, a, b, c) * strength); }
};

/// Looks through the glass at `pos`. `seen` is where the flat middle looks (already magnified),
/// `out` the unit normal pointing out of the glass, `depth` how far inside the edge we are (pt).
static half3 throughGlass(Behind sky, float2 seen, float2 out, float depth,
                          float bevel, float bend) {
    float x = saturate(1.0 - depth / bevel);
    float k = 1.0 - sqrt(max(0.0, 1.0 - x * x));            // a quarter-round bevel
    float2 push = -out * bend * k;
    float2 fringe = -out * bend * 0.16 * k * x;
    half3 col = half3(sky.at(seen + push - fringe).r, sky.at(seen + push).g, sky.at(seen + push + fringe).b);

    const float2 light = normalize(float2(0.5, -0.86));     // over the top right
    float facing = dot(out, light);
    float lit = 0.16 + 0.84 * pow(max(facing, 0.0), 3.0) + 0.42 * pow(max(-facing, 0.0), 4.0);
    // The glass turns a shade darker before the edge, which is what gives it thickness.
    col *= half(1.0 - 0.22 * x * x * (1.0 - 0.6 * lit));
    // Light carried inside the bevel, then the crisp line at the edge, thicker where it's lit.
    col += half(0.16 * lit * x * x * x);
    float line = 1.0 - smoothstep(0.5 + 0.9 * lit, 1.3 + 1.5 * lit, depth);
    half3 edge = half3(1.0h) - half3(0.10h, 0.04h, 0.0h) * half(1.0 - facing);
    return col + edge * half(line * (0.12 + 0.88 * lit));
}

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

/// The Qibla drop: one lens of clear glass over the sky.
[[ stitchable ]] half4 qiblaLens(float2 pos, SwiftUI::Layer layer, float2 centre, float R, float angle,
                                 float s, float calm, float t, float2 focus, half4 a, half4 b, half4 c) {
    Behind sky { layer, focus, t, 0.44, float3(a.rgb), float3(b.rgb), float3(c.rgb) };
    float2 d = pos - centre;
    float dist = max(length(d), 0.001);
    float th = atan2(d.x, -d.y);
    float rr = dropRadius(th, angle, s, calm, t) * R;
    float depth = rr - dist;
    half4 behind = half4(sky.at(pos) + half(grain(pos)), 1.0h);
    if (depth < -26.0) return behind;
    // A soft shadow just outside, so it stands off the sky.
    behind.rgb *= half(1.0 - 0.3 * exp(min(depth, 0.0) / 9.0));
    if (depth < -1.0) return behind;

    // The outline's own normal: radial, turned by how the radius changes round the edge.
    float slope = (dropRadius(th + 0.02, angle, s, calm, t) - dropRadius(th - 0.02, angle, s, calm, t)) * R / 0.04;
    float2 radial = d / dist, round = float2(-radial.y, radial.x);
    float2 out = normalize(radial - round * slope / rr);
    depth *= dot(out, radial);

    half3 col = throughGlass(sky, centre + d * 0.84, out, max(depth, 0.0), R * 0.36, R * 0.27);
    return mix(behind, half4(min(col, half3(1.0h)), 1.0h), half(smoothstep(-0.6, 0.6, depth)));
}

/// The tasbih's liquid and its falling drops, as one body of clear glass over the night. `heights`
/// is the surface across the width; `drops` holds x, y, radius for each bead. Beads join the
/// surface through a smooth neck as they land.
[[ stitchable ]] half4 tasbihGlass(float2 pos, SwiftUI::Layer layer, float2 size, device const float *heights, int count,
                                   device const float *drops, int dropCount, float t,
                                   half4 a, half4 b, half4 c, half4 inner, float above, float within) {
    struct Field {
        static float at(float2 p, float2 size, device const float *h, int n, device const float *d, int m) {
            float f = clamp(p.x / size.x, 0.0, 1.0) * float(n - 1);
            int i = min(int(f), n - 2);
            float u = f - float(i);
            // Catmull-Rom through the samples, so the line has no corners.
            float a = h[max(i - 1, 0)], b = h[i], c = h[i + 1], e = h[min(i + 2, n - 1)];
            float y = b + 0.5 * u * (c - a + u * (2.0 * a - 5.0 * b + 4.0 * c - e + u * (3.0 * (b - c) + e - a)));
            float v = p.y - y;
            for (int k = 0; k + 2 < m; k += 3) {
                if (d[k + 2] <= 0.0) continue;
                float q = d[k + 2] - length(p - float2(d[k], d[k + 1]));
                float w = saturate(0.5 + 0.5 * (v - q) / 14.0);
                v = mix(q, v, w) + 14.0 * w * (1.0 - w);
            }
            return v;
        }
    };
    float depth = Field::at(pos, size, heights, count, drops, dropCount);
    // Folds of light, low in the night and strongest in the liquid itself.
    Behind sky { layer, float2(size.x * 0.5, size.y * 0.56), t, 0.0, float3(a.rgb), float3(b.rgb), float3(c.rgb) };
    sky.strength = mix(above, within, smoothstep(-120.0, 60.0, depth));
    half4 behind = half4(sky.at(pos) + half(grain(pos)), 1.0h);
    if (depth < -1.0) return behind;
    float2 g = float2(Field::at(pos + float2(1, 0), size, heights, count, drops, dropCount) - Field::at(pos - float2(1, 0), size, heights, count, drops, dropCount),
                      Field::at(pos + float2(0, 1), size, heights, count, drops, dropCount) - Field::at(pos - float2(0, 1), size, heights, count, drops, dropCount)) / 2.0;
    float steep = max(length(g), 0.05);
    float2 out = -g / steep;
    depth /= max(steep, 0.6);

    // A bead is small, so its bevel is its whole body.
    float bevel = 46.0, bend = 64.0;
    for (int k = 0; k + 2 < dropCount; k += 3) {
        float r = drops[k + 2];
        if (r > 0.0 && length(pos - float2(drops[k], drops[k + 1])) < r + 1.0) { bevel = r; bend = r * 1.7; }
    }
    float2 mid = float2(size.x * 0.5, pos.y + 18.0);
    half3 col = throughGlass(sky, mix(pos, mid, 0.1), out, max(depth, 0.0), bevel, bend);
    // Ember carries its own light, strongest at the surface.
    half near = half(exp(-max(depth, 0.0) / 210.0));
    col += mix(inner.rgb * half3(0.75h, 0.30h, 0.12h), inner.rgb, near) * inner.a * (0.6h + 0.4h * near);
    return mix(behind, half4(min(col, half3(1.0h)), 1.0h), half(smoothstep(-0.6, 0.6, depth)));
}

/// The moon: NASA's map of its near side on a sphere, lit by a sun that comes round as it waxes.
/// `lit` is the share of the face in light. The map spans longitude and latitude -90° to 90°.
[[ stitchable ]] half4 moon(float2 pos, half4 colour, float2 centre, float R, float lit, texture2d<half> map) {
    constexpr sampler smooth(filter::linear, address::clamp_to_edge);
    const float2 d = (pos - centre) / R;
    const float r = length(d), px = 1.0 / (3.0 * R);
    // The sun stands a little above the moon's equator, so the light leans as it does in the sky.
    const float c = 2.0 * lit - 1.0, s = sqrt(max(0.0, 1.0 - c * c));
    const float2 lean = float2(cos(0.22), -sin(0.22));
    const float3 sun = float3(lean * s, c);
    const float side = r > 0.001 ? dot(d / r, lean) : 0.0;
    const float near = mix(0.5 + 0.5 * side, 1.0, saturate(c));       // how much light this way

    // One soft white glow in the air, growing with the light.
    float out = max(r - 1.0, 0.0);
    float3 air = float3(0.80, 0.86, 1.0) * lit * near * (0.16 * exp(-out * 7.0) + 0.09 * exp(-out * 2.6));
    float3 rgb = air * smoothstep(1.0, 1.0 + 2.0 * px, r);
    float alpha = max(rgb.r, max(rgb.g, rgb.b));

    if (r < 1.0 + 2.0 * px) {
        float2 q = r > 0.999 ? d / r * 0.999 : d;
        float3 n = float3(q, sqrt(max(0.0, 1.0 - dot(q, q))));
        float2 uv = float2(atan2(n.x, n.z), asin(n.y)) / M_PI_F + 0.5;
        float ground = float(map.sample(smooth, uv).r);
        ground = mix(0.30, 1.0, smoothstep(0.30, 0.92, ground));
        float up = dot(n, sun);
        // Dust scatters light back evenly, so the full face stays bright almost to its edge.
        float shade = saturate(2.0 * up / max(up + n.z, 0.001)) * 0.55 + saturate(up) * 0.45;
        shade *= smoothstep(-0.01, 0.16, up);
        float3 face = ground * (float3(1.0, 0.985, 0.96) * shade + float3(0.020, 0.024, 0.034));
        // The fine lit edge the other glass has, all but gone on the dark side.
        float edge = exp(-pow((1.0 - r) * R / 1.1, 2.0));
        face += edge * float3(0.9, 0.95, 1.0) * mix(0.10, 0.5, lit * near);
        float cover = 1.0 - smoothstep(1.0 - px, 1.0 + px, r);
        rgb = mix(rgb, face, cover);
        alpha = mix(alpha, 1.0, cover);
    }
    rgb += grain(pos) * alpha;
    return half4(half3(saturate(rgb)), half(saturate(alpha)));
}
