import SwiftUI

/// What the tasbih fills: clear water, or the moon.
enum TasbihStyle: String, CaseIterable, Identifiable {
    case water, moon
    var id: String { rawValue }

    var title: String { self == .water ? "Water" : "Moon" }
    var symbol: String { self == .water ? "drop.fill" : "moon.fill" }

    /// A line of why, and where it's from, shown quietly under the count.
    var note: (text: String, source: String) {
        switch self {
        case .water: ("Sins forgiven, though they be like the foam of the sea.", "Muslim 597")
        case .moon: ("And the moon, We have determined for it phases.", "Quran 36:39")
        }
    }
}

private func lerp(_ a: CGFloat, _ b: CGFloat, _ t: Double) -> CGFloat { a + (b - a) * CGFloat(t) }

/// The moon waxing across the hundred: the real one, NASA's map of its near side on a sphere
/// (Glass.metal), among the stars. Each count brings the sun round a little, the same share of
/// the face every time, until the hundredth lights it whole.
struct MoonLayer: View {
    let model: TasbihModel
    let t: Double
    let palette: Palette

    var body: some View {
        let lit = lerp(0.03, 1, model.growth(at: t))
        GeometryReader { geo in
            let r = min(geo.size.width * 0.39, geo.size.height * 0.2)
            let c = CGPoint(x: geo.size.width / 2, y: geo.size.height * 0.385)
            ZStack {
                StarSky(palette: palette, t: t)
                Rectangle()
                    .fill(.black)
                    .colorEffect(ShaderLibrary.moon(.float2(c.x, c.y), .float(r), .float(lit), .image(Image("MoonMap"))))
            }
        }
        .allowsHitTesting(false)
    }
}
