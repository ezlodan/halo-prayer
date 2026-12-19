// RenderIcon <out.png>: draws Halo's app icon from the app's own pieces: the sky, the
// city skyline, and an orange ring of light centred in the tile. 1024 x 1024.
import AppKit
import SwiftUI

/// Just after Maghrib: the open notch's own sky, its glow still warm on the horizon.
let palette = Palette.blend([(.maghrib, 0.75), (.isha, 0.25)])
/// The ring is lit the way the notch's progress line is: the Maghrib glow, a little more orange.
let orange = Palette.maghrib.glow.mix(RGB(0xFF8A3D), 0.35)

/// Chicago, the way the app draws it: Willis rising into the ring, Trump and the Hancock to its
/// right, Aon to its left, in a downtown of towers set shoulder to shoulder, rising towards Willis
/// and falling away to low streets at the edges, so the city reads as one mass.
///
/// It is drawn as ONE sight: the skyline builder drops sights that overlap their neighbours,
/// which is what left the gaps ("teeth") between separately placed towers.
let iconWidth: CGFloat = 824 / 3
enum Part { case tower(CGFloat, CGFloat, CGFloat), stepped(CGFloat, [(CGFloat, CGFloat)]),
            willis(CGFloat), trump(CGFloat), hancock(CGFloat), aon(CGFloat) }
let downtown: [Part] = [
    // Left of Willis, climbing towards it. The ordinary towers stay well under the landmarks
    // (Willis 46 + antennas, Hancock 38, Trump 36, Aon 34), so those stand proud of the mass.
    .tower(0.17, 12, 10), .tower(0.205, 13, 12), .stepped(0.24, [(14, 13), (9, 16)]), .tower(0.28, 13, 17),
    .stepped(0.32, [(14, 18), (9, 21)]), .aon(0.36), .tower(0.395, 12, 20), .stepped(0.43, [(14, 20), (9, 24)]),
    .tower(0.47, 12, 22), .stepped(0.505, [(14, 22), (10, 26)]),
    // Right of Willis, stepping down past Trump and the Hancock, which keep shoulders either side.
    .tower(0.6, 12, 25), .stepped(0.635, [(14, 21), (9, 25)]), .tower(0.67, 11, 20), .tower(0.735, 13, 22),
    .stepped(0.77, [(13, 19), (9, 22)]), .tower(0.805, 12, 20), .tower(0.875, 12, 18),
    .stepped(0.91, [(13, 14), (9, 17)]), .tower(0.95, 13, 13), .tower(0.985, 12, 10),
    // The landmarks last, so they draw over their neighbours.
    .trump(0.7), .hancock(0.84), .willis(0.56),
]
let iconCity = City("chicago-icon", "Chicago", .northAmerica, 41.88, -87.63, dense: false, mosques: true, [
    Sight(0.5, iconWidth * 0.42) { s in
        func dx(_ at: CGFloat) -> CGFloat { (at - 0.5) * iconWidth }
        for part in downtown {
            switch part {
            case let .tower(at, w, h): s.box(dx(at), w, h, lit: true)
            case let .stepped(at, steps): for (w, h) in steps { s.box(dx(at), w, h, lit: true) }
            case let .willis(at): CitySkyline.willis(&s.d, s.x + dx(at), s.g)
            case let .trump(at): CitySkyline.trump(&s.d, s.x + dx(at), s.g)
            case let .hancock(at): CitySkyline.hancock(&s.d, s.x + dx(at), s.g)
            case let .aon(at): CitySkyline.aon(&s.d, s.x + dx(at), s.g)
            }
        }
    },
])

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
                Stars(amount: 1, still: true)
                    .frame(width: 824 / 3, height: 824 / 3)
                    .scaleEffect(3)
                    .frame(width: 824, height: 824)
                // The ring, dead centre of the tile, drawn like the app's GlowBar: a gradient
                // line from 60% to full colour, a tight glow and a wide soft bloom.
                Circle()
                    .stroke(LinearGradient(colors: [orange.mix(RGB(0xFFE4C4), 0.45).color, orange.color,
                                                    orange.mix(RGB(0xE0552A), 0.3).color],
                                           startPoint: .top, endPoint: .bottom), lineWidth: 24)
                    .shadow(color: orange.color.opacity(0.8), radius: 16)
                    .shadow(color: orange.color.opacity(0.45), radius: 52)
                    .frame(width: 500, height: 500)
                // The city, standing in front of the ring's lowest part.
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    Landscape(palette: palette, seed: 7, horizon: 185, city: iconCity)
                        .frame(width: 824 / 3, height: 210)
                        .scaleEffect(3, anchor: .bottom)
                        .frame(width: 824, height: 546, alignment: .bottom)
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
