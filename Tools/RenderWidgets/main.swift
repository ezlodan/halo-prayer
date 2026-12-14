// RenderWidgets <folder>: draws every widget size at a few times of day, with sample ticks, as
// PNGs. For checking the design; touches no real settings or ticks.
import AppKit
import SwiftUI

@MainActor
func render(to folder: String) throws {
    var settings = HaloSettings(latitude: 40.7128, longitude: -74.006, place: "New York", country: "US",
                                method: "auto", madhab: 2, waterfront: true)
    // `--city paris`: with that skyline picked.
    if let i = CommandLine.arguments.firstIndex(of: "--city") { settings.skyline = CommandLine.arguments[i + 1] }
    let scratch = UserDefaults(suiteName: "halo.render.scratch")!
    func at(_ date: String, _ ticks: Int) -> WidgetSnapshot {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        let t = f.date(from: date)!
        let today = SunnahDay(now: t, schedule: settings.schedule(for: t)!).day
        var log = SunnahLog(from: scratch)
        for (back, n) in [ticks, 7, 5, 6, 3, 7, 4].enumerated() {
            let day = Calendar.current.date(byAdding: .day, value: -back, to: today)!
            for item in SunnahItem.dayOrder.filter(\.counts).prefix(n) { log.toggle(item, day: SunnahLog.key(day)) }
        }
        return WidgetSnapshot(at: t, settings: settings, log: log)!
    }
    let looks = [("night", at("2026-12-12 20:30", 5)), ("maghrib", at("2026-12-12 16:45", 4)),
                 ("asr", at("2026-12-12 15:00", 3)), ("midday", at("2026-12-12 12:30", 2)),
                 ("ramadan", at("2027-02-20 20:30", 6))]
    for (name, data) in looks {
        for scale in [1.0, 0.9] {
            func framed(_ size: HaloWidget.Size) -> some View {
                let points = CGSize(width: size.designed.width * scale, height: size.designed.height * scale)
                let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
                let widget = HaloWidget(size: size, data: data, points: points)
                return widget.background { widget.background }.clipShape(shape)
                    .overlay(shape.strokeBorder(.white.opacity(0.12), lineWidth: 0.75))
            }
            let desk = VStack(alignment: .trailing, spacing: 22) {
                HStack(spacing: 22) { framed(.small); framed(.medium) }
                framed(.large)
            }
            .padding(32)
            .background(Color(white: 0.13))
            let r = ImageRenderer(content: desk)
            r.scale = 2
            guard let image = r.cgImage,
                  let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { continue }
            let file = "widgets-\(name)\(scale == 1 ? "" : "-compact").png"
            try png.write(to: URL(fileURLWithPath: folder).appendingPathComponent(file))
        }
    }
}

/// `--time`: how long each city takes to draw the first time it's needed.
func timeCities() {
    let t = City.all.map { c in
        let a = Date()
        _ = SkylineCache.layers(seed: 5, city: c, width: 452, ground: 64)
        return (Date().timeIntervalSince(a) * 1000, c.name)
    }.sorted { $0.0 > $1.0 }
    print(City.all.count, "cities, average", t.map(\.0).reduce(0, +) / Double(t.count), "ms, slowest", t.prefix(3))
    print("repeated ids:", City.all.count - Set(City.all.map(\.id)).count)
    for (lat, lon, place) in [(40.69, -73.98, "Brooklyn"), (42.32, -83.18, "Dearborn"), (51.75, -1.25, "Oxford"), (42.98, -81.25, "London, Ontario"),
                              (38.99, -77.03, "Silver Spring"), (39.29, -76.61, "Baltimore"), (48.80, 2.13, "Versailles"), (-6.60, 106.80, "Bogor"), (40.0, -83.0, "Columbus")] {
        print(place, "->", City.near(latitude: lat, longitude: lon)?.name ?? "default")
    }
}

/// `RenderWidgets <folder> --cities`: every city's skyline at the open notch's size, on sheets.
@MainActor
func renderCities(to folder: String) throws {
    var scenes: [(String, City?)] = [("Everywhere else", nil)]
    for r in City.Region.allCases { scenes += City.inRegion(r).map { ($0.name, $0) } }
    for start in stride(from: 0, to: scenes.count, by: 12) {
        let page = Array(scenes[start..<min(start + 12, scenes.count)])
        let sheet = VStack(spacing: 8) {
            ForEach(Array(stride(from: 0, to: page.count, by: 2)), id: \.self) { i in
                HStack(spacing: 8) {
                    ForEach(i..<min(i + 2, page.count), id: \.self) { j in
                        Landscape(palette: CommandLine.arguments.contains("--night") ? .isha : .asr, seed: 20261213, horizon: 74, city: page[j].1, still: true)
                            .frame(width: 472, height: 100)
                            .background(CommandLine.arguments.contains("--night") ? Color(red: 0.06, green: 0.07, blue: 0.2) : Color(red: 0.55, green: 0.66, blue: 0.75))
                            .overlay(alignment: .topLeading) { Text(page[j].0).font(.system(size: 10, weight: .bold)).foregroundStyle(.white).padding(5) }
                            .clipped()
                    }
                }
            }
        }
        let r = ImageRenderer(content: sheet)
        r.scale = 2
        guard let image = r.cgImage,
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { continue }
        try png.write(to: URL(fileURLWithPath: folder).appendingPathComponent("cities-\(start / 12 + 1).png"))
    }
}

guard CommandLine.arguments.count > 1 else { print("usage: RenderWidgets <folder>"); exit(1) }
try MainActor.assumeIsolated {
    if CommandLine.arguments.contains("--time") { timeCities(); return }
    if CommandLine.arguments.contains("--cities") { try renderCities(to: CommandLine.arguments[1]) } else { try render(to: CommandLine.arguments[1]) }
}
