// RenderIcon <out.png>: draws Halo's app icon from the app's own pieces: the sky, the
// city skyline, and an orange ring of light centred in the tile. 1024 x 1024.
import AppKit
import SwiftUI

/// Just after Maghrib: the open notch's own sky, its glow still warm on the horizon.
let palette = Palette.blend([(.maghrib, 0.75), (.isha, 0.25)])
/// The ring is lit the way the notch's progress line is: the Maghrib glow, a little more orange.
let orange = Palette.maghrib.glow.mix(RGB(0xFF8A3D), 0.35)

/// Chicago, the way the app draws it: Willis rising into the ring, Trump and the Hancock to its
/// right, Aon to its left, in a dense downtown of ordinary towers.
let iconCity = City("chicago-icon", "Chicago", .northAmerica, 41.88, -87.63, dense: true, mosques: true, [
    .willis(0.56), .trump(0.7), .hancock(0.84), .aon(0.36),
    .tower(0.45, 8, 34), .stepped(0.22, [(11, 24), (7, 32)]), .tower(0.93, 9, 30, spire: 5), .tower(0.12, 8, 27),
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
