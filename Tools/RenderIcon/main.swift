// RenderIcon <out.png>: draws Halo's app icon from the app's own pieces: the sky, the
// "everywhere else" skyline, and an orange ring of light centred in the sky. 1024 x 1024.
import AppKit
import SwiftUI

/// Dusk deepening into night: the sky of the open notch just after Maghrib.
let palette = Palette.blend([(.maghrib, 0.45), (.deepNight, 0.55)])
/// The ring: the Maghrib glow, warm orange.
let orange = Palette.maghrib.glow.mix(RGB(0xFF8A3D), 0.35)

struct HaloIcon: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 185, style: .continuous)
        ZStack {
            ZStack(alignment: .bottom) {
                SkyBackground(palette: palette, notchHeight: 0, reduceTransparency: false, highContrast: false, still: true)
                // The ring, centred, with the soft bloom the notch's lights have.
                ZStack {
                    Circle().stroke(orange.color.opacity(0.35), lineWidth: 60).blur(radius: 60)
                    Circle().stroke(orange.color.opacity(0.55), lineWidth: 34).blur(radius: 18)
                    Circle().stroke(orange.color, lineWidth: 30)
                    Circle().stroke(orange.mix(RGB(0xFFF1DC), 0.55).color, lineWidth: 9).blur(radius: 2)
                }
                .frame(width: 520, height: 520)
                .offset(y: 40)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // The app's skyline (the one for anywhere without a city), drawn at notch scale and
                // enlarged, standing in front of the ring's lower part.
                // Enlarged 2.6x, its ground kept to a slim strip so the city fills the bottom and
                // covers the ring's lowest part on purpose.
                Landscape(palette: palette, seed: 7, horizon: 185, city: nil)
                    .frame(width: 824 / 2.6, height: 210)
                    .scaleEffect(2.6, anchor: .bottom)
                    .frame(width: 824, height: 546, alignment: .bottom)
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
