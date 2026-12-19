// RenderIcon <out.png>: draws Halo's app icon from the app's own pieces: the sky, the
// city skyline, and an orange ring of light centred in the tile. 1024 x 1024.
import AppKit
import SwiftUI

/// Dusk deepening into night: the sky of the open notch just after Maghrib.
let palette = Palette.blend([(.maghrib, 0.45), (.deepNight, 0.55)])
/// The ring: the Maghrib glow, warm orange, lighter at the top where the light catches it.
let orange = Palette.maghrib.glow.mix(RGB(0xFF8A3D), 0.35)
let ringGradient = LinearGradient(colors: [orange.mix(RGB(0xFFD9A8), 0.45).color, orange.color,
                                           orange.mix(RGB(0xE0552A), 0.4).color],
                                  startPoint: .top, endPoint: .bottom)

/// An ordinary city for the icon: towers of mixed heights, a mosque off to one side, nothing
/// mirrored. Built from the same pieces as every city skyline in the app.
let iconCity = City("halo-icon", "Halo", .northAmerica, 0, 0, dense: true, mosques: true, [
    .tower(0.6, 10, 40, spire: 7), .stepped(0.71, [(14, 26), (9, 33)]), .mosque(0.27, minarets: [-21, 17], 30),
    .bullet(0.84, 30, 8), .tower(0.47, 8, 27, slant: 4), .tower(0.12, 9, 22), .tower(0.93, 7, 19),
    .tower(0.39, 6, 21),
])

struct HaloIcon: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 185, style: .continuous)
        ZStack {
            ZStack {
                SkyBackground(palette: palette, notchHeight: 0, reduceTransparency: false, highContrast: false, still: true)
                // The ring, dead centre of the tile: one gradient stroke and its own soft bloom.
                ZStack {
                    Circle().stroke(ringGradient, lineWidth: 44).blur(radius: 34).opacity(0.6)
                    Circle().stroke(ringGradient, lineWidth: 30)
                }
                .frame(width: 500, height: 500)
                // The city, standing in front of the ring's lowest part.
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    Landscape(palette: palette, seed: 7, horizon: 185, city: iconCity)
                        .frame(width: 824 / 2.6, height: 210)
                        .scaleEffect(2.6, anchor: .bottom)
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
