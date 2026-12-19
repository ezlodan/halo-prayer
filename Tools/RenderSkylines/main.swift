// RenderSkylines <folder> [scale]: contact sheets of every city's skyline, exactly as the open
// notch draws it, for reviewing them side by side. One PNG per region; each row is a city at
// midday, at Maghrib and at night, then at night on the water. Touches no settings.
import AppKit
import SwiftUI

/// The open notch's scene: Landscape is the scene's width plus 40, with 62 pt of headroom.
let width: CGFloat = 448, headroom: CGFloat = 62, below: CGFloat = 40
let seed: UInt64 = 20_436
let looks: [(String, Palette, Bool)] = [
    ("Midday", .dhuhr, false), ("Maghrib", .maghrib, false),
    ("Night", .deepNight, false), ("Night, water", .deepNight, true),
]

struct Cell: View {
    let city: City?, palette: Palette, water: Bool
    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(colors: [palette.top, palette.bottom], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [palette.glowColor.opacity(0.18), .clear],
                           center: UnitPoint(x: 0.5, y: 0.7), startRadius: 4, endRadius: width * 0.55)
            Stars(amount: palette.stars, still: true)
            Landscape(palette: palette, seed: seed, horizon: headroom, city: city,
                      orbX: width * 0.3, orbAbove: palette.stars < 0.5, waterfront: water, still: true)
                .frame(width: width, height: headroom + below)
        }
        .frame(width: width, height: headroom + below)
        .clipped()
    }
}

struct Sheet: View {
    let title: String, cities: [City?]
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 14, weight: .bold, design: .rounded)).foregroundStyle(.white)
            HStack(spacing: 4) {
                Text("").frame(width: 110)
                ForEach(looks.indices, id: \.self) { i in
                    Text(looks[i].0).font(.system(size: 10, design: .rounded)).foregroundStyle(.white.opacity(0.6))
                        .frame(width: width, alignment: .leading)
                }
            }
            ForEach(cities.indices, id: \.self) { i in
                HStack(spacing: 4) {
                    Text(cities[i]?.name ?? "Elsewhere").font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(.white).frame(width: 110, alignment: .leading)
                    ForEach(looks.indices, id: \.self) { j in
                        Cell(city: cities[i], palette: looks[j].1, water: looks[j].2)
                    }
                }
            }
        }
        .padding(12)
        .background(Color(white: 0.08))
    }
}

let folder = CommandLine.arguments.dropFirst().first ?? "skyline-sheets"
let scale = CGFloat(Double(CommandLine.arguments.dropFirst(2).first ?? "") ?? 2)
try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)

@MainActor
func write(_ view: some View, _ name: String) throws {
    let r = ImageRenderer(content: view.environment(\.colorScheme, .dark))
    r.scale = scale
    guard let image = r.cgImage,
          let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
        throw NSError(domain: "RenderSkylines", code: 1)
    }
    try png.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name))
}

try MainActor.assumeIsolated {
    for region in City.Region.allCases {
        let name = region.rawValue.lowercased().replacingOccurrences(of: " ", with: "-")
        try write(Sheet(title: region.rawValue, cities: City.inRegion(region)), "\(name).png")
    }
    try write(Sheet(title: "Elsewhere", cities: [nil]), "elsewhere.png")
}
print("Wrote sheets to", folder)
