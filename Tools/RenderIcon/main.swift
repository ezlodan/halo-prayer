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
let daySeed = UInt64(CommandLine.arguments.dropFirst(2).first ?? "") ?? 20_807
let notchWidth: CGFloat = 408
/// The part of the notch's city the tile shows: the downtown, from Aon past the Hancock.
let cropWidth: CGFloat = 260, cropCentre: CGFloat = 238

/// A night sky with depth rather than an even sprinkle: many faint pinpricks, a few clear
/// stars, and four hero stars with wide, soft glows of different sizes, all thinning out
/// towards the warm horizon and kept off the ring itself.
struct IconStars: View {
    var body: some View {
        Canvas { ctx, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            func clear(_ p: CGPoint) -> Bool { abs(hypot(p.x - c.x, p.y - c.y) - 250) > 36 }
            func fade(_ y: CGFloat) -> Double { 1 - min(1, max(0, Double(y / size.height - 0.3) / 0.32)) }
            func star(_ p: CGPoint, r: CGFloat, alpha: Double, colour: Color, glow: CGFloat = 0, glowAlpha: Double = 0) {
                let a = alpha * fade(p.y)
                guard a > 0.02 else { return }
                if glow > 0 {
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - glow, y: p.y - glow, width: glow * 2, height: glow * 2)),
                             with: .radialGradient(Gradient(stops: [.init(color: colour.opacity(glowAlpha * a), location: 0),
                                                                    .init(color: colour.opacity(glowAlpha * a * 0.3), location: 0.25),
                                                                    .init(color: colour.opacity(0), location: 1)]),
                                                   center: p, startRadius: 0, endRadius: glow))
                }
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(colour.opacity(a)))
            }
            let warm = Color(red: 1, green: 0.88, blue: 0.74), cool = Color(red: 0.82, green: 0.88, blue: 1)
            var rng = SeededRandom(seed: 0x51A2)
            // Pinpricks: many, tiny and faint, so the sky has texture without noise.
            var n = 0
            while n < 90 {
                let p = CGPoint(x: rng.next() * size.width, y: rng.next() * size.height * 0.62)
                let r = 0.7 + CGFloat(rng.next()) * 0.7, a = 0.16 + rng.next() * 0.3
                if clear(p) { star(p, r: r, alpha: a, colour: rng.chance(0.5) ? .white : cool); n += 1 }
            }
            // A few clear stars.
            n = 0
            while n < 9 {
                let p = CGPoint(x: rng.next() * size.width, y: rng.next() * size.height * 0.55)
                if clear(p) { star(p, r: 1.7, alpha: 0.75, colour: rng.chance(0.4) ? warm : .white, glow: 7, glowAlpha: 0.35); n += 1 }
            }
            // Four hero stars, each with its own size and glow.
            for (x, y, r, g, col) in [(0.2, 0.18, 2.6, 26.0, cool), (0.78, 0.12, 2.2, 20.0, Color.white),
                                      (0.33, 0.37, 1.9, 16.0, warm), (0.87, 0.41, 2.0, 18.0, Color.white)] as [(CGFloat, CGFloat, CGFloat, CGFloat, Color)] {
                star(CGPoint(x: x * size.width, y: y * size.height), r: r, alpha: 1, colour: col, glow: g, glowAlpha: 0.45)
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
                // The city, exactly as the notch draws it (448 pt wide with 62 pt of headroom),
                // cropped to the downtown around Willis and the Hancock so it reads at Dock size.
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    Landscape(palette: palette, seed: daySeed, horizon: 62, city: chicago, inDepth: true)
                        .frame(width: notchWidth + 40, height: 62 + 22)
                        .offset(x: (notchWidth + 40) / 2 - cropCentre)
                        .frame(width: cropWidth, height: 84)
                        .clipped()
                        .scaleEffect(824 / cropWidth, anchor: .bottom)
                        .frame(width: 824, height: 84 * 824 / cropWidth, alignment: .bottom)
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
