// RenderIcon <out.png>: draws Halo's app icon from the app's own pieces: the sky, the
// city skyline, and an orange ring of light centred in the tile. 1024 x 1024.
import AppKit
import SwiftUI

/// Just after Maghrib: the open notch's own sky, its glow still warm on the horizon.
let palette = Palette.blend([(.maghrib, 0.75), (.isha, 0.25)])
/// The ring is lit the way the notch's progress line is: the Maghrib glow, a little more orange.
let orange = Palette.maghrib.glow.mix(RGB(0xFF8A3D), 0.35)

/// The skyline is the app's own Chicago, exactly as the open notch draws it: the same City,
/// the same Landscape (far haze city, skyline, near rooftops) at the notch's own size, 448 x 62 pt
/// of headroom like SceneGround, and only then enlarged to the tile. Nothing hand-built.
let chicago = City.named("chicago")!
/// The notch's streets change daily with a day seed; the icon keeps one chosen day.
/// `RenderIcon out.png <seed>` tries another.
let daySeed = UInt64(CommandLine.arguments.dropFirst(2).first ?? "") ?? 20_440
let notchWidth: CGFloat = 408
let tileScale: CGFloat = 824 / notchWidth

/// A night sky with depth rather than a scatter of identical dots: many faint pinpricks, fewer
/// mid stars, and a handful of bright ones with a soft halo; slightly warm or cool, thinning
/// towards the horizon glow, and kept off the ring itself.
struct IconStars: View {
    var body: some View {
        Canvas { ctx, size in
            var rng = SeededRandom(seed: 0x51A2)
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            var n = 0
            while n < 150 {
                let x = rng.next() * size.width, y = rng.next() * size.height * 0.72
                let d = hypot(x - c.x, y - c.y)
                if abs(d - 250) < 34 { continue }               // not on the ring
                n += 1
                let fade = 1 - min(1, max(0, (y / size.height - 0.35) / 0.4))   // thin out low
                let m = pow(rng.next(), 3.2)                   // most stars faint
                let r = 0.9 + m * 3.2
                let alpha = (0.18 + 0.82 * m) * fade
                let tint = rng.next()
                let colour = tint < 0.3 ? Color(red: 1, green: 0.9, blue: 0.78)
                    : tint < 0.6 ? Color(red: 0.84, green: 0.9, blue: 1) : Color.white
                if m > 0.45 {
                    let g = r * 5
                    ctx.fill(Path(ellipseIn: CGRect(x: x - g, y: y - g, width: g * 2, height: g * 2)),
                             with: .radialGradient(Gradient(colors: [colour.opacity(0.35 * alpha), colour.opacity(0)]),
                                                   center: CGPoint(x: x, y: y), startRadius: 0, endRadius: g))
                }
                ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                         with: .color(colour.opacity(alpha)))
            }
        }
    }
}

struct HaloIcon: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 185, style: .continuous)
        ZStack {
            ZStack {
                // The app's sky (SkyBackground) without its black notch fade and text scrim, which
                // belong to the notch, not to a tile: the palette gradient, the low glow, and the
                // same stars, drawn at notch scale and enlarged with the city.
                LinearGradient(colors: [palette.top, palette.bottom], startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [palette.glowColor.opacity(0.18), .clear],
                               center: UnitPoint(x: 0.5, y: 0.7), startRadius: 4, endRadius: 824 * 0.55)
                IconStars()
                // The ring, dead centre of the tile, drawn like the app's GlowBar: a gradient
                // line from 60% to full colour, a tight glow and a wide soft bloom.
                Circle()
                    .stroke(LinearGradient(colors: [orange.mix(RGB(0xFFE4C4), 0.45).color, orange.color,
                                                    orange.mix(RGB(0xE0552A), 0.3).color],
                                           startPoint: .top, endPoint: .bottom), lineWidth: 24)
                    .shadow(color: orange.color.opacity(0.8), radius: 16)
                    .shadow(color: orange.color.opacity(0.45), radius: 52)
                    .frame(width: 500, height: 500)
                // The city, exactly as the notch draws it, enlarged to the tile from the bottom.
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    Landscape(palette: palette, seed: daySeed, horizon: 62, city: chicago)
                        .frame(width: notchWidth + 40, height: 62 + 30)
                        .frame(width: notchWidth, height: 92)
                        .clipped()
                        .scaleEffect(tileScale, anchor: .bottom)
                        .frame(width: 824, height: 92 * tileScale, alignment: .bottom)
                }
            }
            .frame(width: 824, height: 824)
            .clipShape(shape)
            .shadow(color: .black.opacity(0.35), radius: 14, y: 10)
        }
        .frame(width: 1024, height: 1024)
    }
}

@MainActor
func render(to path: String) throws {
    let r = ImageRenderer(content: HaloIcon().environment(\.colorScheme, .dark))
    r.scale = 1
    guard let image = r.cgImage,
          let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
        throw NSError(domain: "RenderIcon", code: 1)
    }
    try png.write(to: URL(fileURLWithPath: path))
}

let out = CommandLine.arguments.dropFirst().first ?? "AppIcon-1024.png"
try MainActor.assumeIsolated { try render(to: out) }
print("Wrote", out)
