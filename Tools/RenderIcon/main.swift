// RenderIcon <out.png>: draws Halo's app icon from the app's own pieces: the sky, the
// city skyline, and an orange ring of light centred in the tile. 1024 x 1024.
import AppKit
import SwiftUI

/// Just after Maghrib: the open notch's own sky, its glow still warm on the horizon.
let palette = Palette.blend([(.maghrib, 0.6), (.isha, 0.4)])
/// The ring is lit the way the notch's progress line is: the Maghrib glow, a little more orange.
let orange = Palette.maghrib.glow.mix(RGB(0xFF8A3D), 0.35)

/// Chicago, the way the app draws it (Willis, Trump, Aon, the Hancock), set right of centre so
/// nothing is mirrored around the ring. Without its own mosques, the app adds one as everywhere.
let iconCity = City("chicago-icon", "Chicago", .northAmerica, 41.88, -87.63, dense: true, [
    .willis(0.64), .hancock(0.84), .trump(0.74), .aon(0.53),
])

struct HaloIcon: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 185, style: .continuous)
        ZStack {
            ZStack {
                SkyBackground(palette: palette, notchHeight: 0, reduceTransparency: false, highContrast: false, still: true)
                // The ring, dead centre of the tile, drawn like the app's GlowBar: a gradient
                // line from 60% to full colour, a tight glow and a wide soft bloom.
                Circle()
                    .stroke(LinearGradient(colors: [orange.color, orange.color.opacity(0.6)],
                                           startPoint: .top, endPoint: .bottom), lineWidth: 22)
                    .shadow(color: orange.color.opacity(0.6), radius: 18)
                    .shadow(color: orange.color.opacity(0.35), radius: 48)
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
