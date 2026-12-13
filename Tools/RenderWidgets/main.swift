// RenderWidgets <folder>: draws every widget size at a few times of day, with sample ticks, as
// PNGs. For checking the design; touches no real settings or ticks.
import AppKit
import SwiftUI

@MainActor
func render(to folder: String) throws {
    let settings = HaloSettings(latitude: 40.7128, longitude: -74.006, place: "New York", country: "US",
                                method: "auto", madhab: 2, waterfront: true)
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

guard CommandLine.arguments.count > 1 else { print("usage: RenderWidgets <folder>"); exit(1) }
try MainActor.assumeIsolated { try render(to: CommandLine.arguments[1]) }
