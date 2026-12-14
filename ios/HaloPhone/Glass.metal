#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// Clear glass, drawn as what it does to the light behind it. The middle is all but invisible; a
// rounded bevel along the edge bends what's behind inward, harder the nearer the edge, and splits
// it a little into colour. A thin line of light runs round the edge, brightest where it faces the
// light and, fainter, opposite. No tint.

/// A grain finer than the eye sees, to keep dark gradients from stepping.
static float grain(float2 p) { return (fract(sin(dot(floor(p * 3.0), float2(12.9898, 78.233))) * 43758.5453) - 0.5) / 255.0; }

/// Looks through the glass at `pos`. `seen` is where the flat middle looks (already magnified),
/// `out` the unit normal pointing out of the glass, `depth` how far inside the edge we are (pt).
static half3 throughGlass(SwiftUI::Layer sky, float2 seen, float2 out, float depth,
                          float bevel, float bend, float glint = 1.0) {
    float x = saturate(1.0 - depth / bevel);
    float k = 1.0 - sqrt(max(0.0, 1.0 - x * x));            // a quarter-round bevel
    float2 push = -out * bend * k;
    float2 fringe = -out * bend * 0.08 * k * x;
    half3 col = half3(sky.sample(seen + push - fringe).r, sky.sample(seen + push).g, sky.sample(seen + push + fringe).b);

    const float2 light = normalize(float2(0.5, -0.86));     // over the top right
    float facing = dot(out, light);
    float lit = 0.16 + 0.84 * pow(max(facing, 0.0), 3.0) + 0.42 * pow(max(-facing, 0.0), 4.0);
    lit *= glint;
    // The glass turns a shade darker before the edge, which is what gives it thickness.
    col *= half(1.0 - 0.22 * x * x * (1.0 - 0.6 * lit));
    // Light carried inside the bevel, then the crisp line at the edge, thicker where it's lit.
    col += half(0.16 * lit * x * x * x);
    float line = 1.0 - smoothstep(0.5 + 0.9 * lit, 1.3 + 1.5 * lit, depth);
    half3 edge = half3(1.0h) - half3(0.10h, 0.04h, 0.0h) * half(1.0 - facing);
    return col + edge * half(line * (0.12 + 0.88 * lit));
}

/// The Qibla drop's edge: a circle at rest, which grows a soft rounded lobe along +y as `grow` goes
/// from 0 towards 0.6. One curve all the way round, so nothing joins or creases. It breathes a
/// little, and `sway` trails the lobe behind a turn. Distance in points, negative inside.
static float living(float2 p, float R, float grow, float sway, float t) {
    float along = saturate(p.y / R);
    p.x -= sway * grow * 2.0 * R * along * along;
    float turn = atan2(p.x, p.y), h = 0.5 + 0.5 * cos(turn);
    // Broad at first, then finer as it reaches.
    float n = mix(3.0, 12.0, saturate(grow / 0.6)), lobe = pow(max(h, 1e-4), n);
    float reach = grow * (1.0 + 0.05 * sin(t * 1.5));
    float still = 0.010 * sin(2.0 * turn + t * 0.7) + 0.007 * sin(3.0 * turn - t * 1.1);
    float r = R * (1.0 + reach * lobe + still);
    float slope = -0.5 * n * R * reach * sin(turn) * lobe / max(h, 1e-2) / r;
    return (length(p) - r) / sqrt(1.0 + slope * slope);
}

/// The Qibla drop: one lens of clear glass over the stars, growing towards `angle` (0 is up the
/// screen, clockwise). A soft light gathers on that side as you face the Kaaba.
[[ stitchable ]] half4 qiblaLens(float2 pos, SwiftUI::Layer layer, float2 centre, float R, float angle, float grow,
                                 float sway, float t, float close, half4 light) {
    const float2 to = float2(sin(angle), -cos(angle)), side = float2(-to.y, to.x);
    float2 d = pos - centre, p = float2(dot(d, side), dot(d, to));
    float depth = -living(p, R, grow, sway, t);
    half3 sky = layer.sample(pos).rgb + half(grain(pos));
    // The light it gives off once you're facing the right way.
    half warm = half(close * close * close);
    sky += light.rgb * warm * 0.30h * half(exp(min(depth, 0.0) / (R * 0.42)));
    if (depth < -1.0) return half4(sky, 1.0h);

    float2 g = float2(living(p + float2(0.5, 0), R, grow, sway, t) - living(p - float2(0.5, 0), R, grow, sway, t),
                      living(p + float2(0, 0.5), R, grow, sway, t) - living(p - float2(0, 0.5), R, grow, sway, t));
    float2 out = normalize(g + float2(0.0, 1e-5));
    half3 col = throughGlass(layer, centre + d * 0.84, side * out.x + to * out.y, max(depth, 0.0), R * 0.42, R * 0.38);
    float from = length(p - float2(sway * grow * 2.0 * R, R * (0.92 + grow))) / (R * 0.95);
    col += light.rgb * (0.24h + 0.5h * warm) * half(exp(-from * from)) + light.rgb * 0.035h;
    return half4(mix(sky, min(col, half3(1.0h)), half(smoothstep(-0.6, 0.6, depth))), 1.0h);
}

/// The tasbih's water and its falling drops: the Qibla drop's own glass, filling the screen from
/// below. The same light gathers under its surface, and glows over it as the count nears its end
/// (`close`). `heights`
/// is the surface across the width; `drops` holds x, y, radius for each bead. Beads join the
/// surface through a smooth neck as they land.
[[ stitchable ]] half4 tasbihGlass(float2 pos, SwiftUI::Layer layer, float2 size, device const float *heights, int count,
                                   device const float *drops, int dropCount, float close, half4 light) {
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
    half warm = half(close * close * close);
    half4 behind = half4(layer.sample(pos).rgb + half(grain(pos)), 1.0h);
    behind.rgb += light.rgb * warm * 0.22h * half(exp(min(depth, 0.0) / 34.0));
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
    // The light catches a surface this wide in one place, and lets go towards the sides.
    float at = (pos.x / size.x - 0.66) / 0.34, glint = 0.22 + 0.78 * exp(-at * at);
    half3 col = throughGlass(layer, mix(pos, mid, 0.1), out, max(depth, 0.0), bevel, bend, bevel < 40.0 ? 1.0 : glint);
    // And its own light pools there, as it does in the drop's near side.
    float wide = (pos.x / size.x - 0.6) / 0.42, from = depth / 84.0;
    half pool = half((0.3 + 0.7 * exp(-wide * wide)) * exp(-from * from));
    col += light.rgb * ((0.24h + 0.28h * warm) * pool + 0.035h) + half(grain(pos));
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
    const float side = r > 0.001 ? dot(d, lean) / max(r, 1.0) : 0.0;
    const float near = mix(pow(saturate(0.5 + 0.5 * side), 1.6), 1.0, pow(saturate(c), 8.0));       // how much light this way

    // One soft white glow in the air, growing with the light. It runs on behind the dark side, so
    // nothing but the light itself ever draws the moon's edge.
    float out = max(r - 1.0, 0.0);
    float3 rgb = float3(0.80, 0.86, 1.0) * lit * near * (0.15 * exp(-out * 7.0) + 0.09 * exp(-out * 2.6));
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
        // Where no sun falls there is only sky.
        float cover = (1.0 - smoothstep(1.0 - 2.0 * px, 1.0 + px, r)) * smoothstep(0.0, 0.22, shade);
        rgb = mix(rgb, ground * float3(1.0, 0.985, 0.96) * shade, cover);
        alpha = mix(alpha, 1.0, cover);
    }
    rgb += grain(pos) * alpha;
    return half4(half3(saturate(rgb)), half(saturate(alpha)));
}
