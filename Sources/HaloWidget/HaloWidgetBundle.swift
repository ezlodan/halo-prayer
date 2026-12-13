import SwiftUI
import WidgetKit

@main
struct HaloWidgetBundle: WidgetBundle {
    var body: some Widget { SunnahWidget() }
}

struct SunnahWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SunnahWidget", provider: SunnahProvider()) { SunnahEntryView(entry: $0) }
            .configurationDisplayName("Sunnah")
            .description("Tick off the sunnah prayers through the day.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
            .contentMarginsDisabled()
    }
}

struct SunnahEntry: TimelineEntry {
    let date: Date
    /// Nil until the app has a location.
    let data: WidgetSnapshot?
}

struct SunnahProvider: TimelineProvider {
    func placeholder(in context: Context) -> SunnahEntry { entry(at: Date()) }

    func getSnapshot(in context: Context, completion: @escaping (SunnahEntry) -> Void) {
        completion(entry(at: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SunnahEntry>) -> Void) {
        let now = Date()
        guard let settings = HaloShared.defaults.flatMap(HaloSettings.load) else {
            // The app reloads the widget as soon as it has a location.
            completion(Timeline(entries: [SunnahEntry(date: now, data: nil)], policy: .after(now.addingTimeInterval(3600))))
            return
        }
        let dates = WidgetSnapshot.changes(from: now, hours: 24, settings: settings)
        // Every size is redrawn for every entry after each tick, so keep few: a long timeline made
        // ticks take seconds to show.
        let shown = dates.prefix(4)
        completion(Timeline(entries: shown.map(entry), policy: .after(dates.dropFirst(4).first ?? now.addingTimeInterval(24 * 3600))))
    }

    private func entry(at date: Date) -> SunnahEntry {
        guard let defaults = HaloShared.defaults, let settings = HaloSettings.load(from: defaults) else {
            return SunnahEntry(date: date, data: nil)
        }
        return SunnahEntry(date: date, data: WidgetSnapshot(at: date, settings: settings, log: SunnahLog(from: defaults)))
    }
}

struct SunnahEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SunnahEntry

    var body: some View {
        if let data = entry.data {
            GeometryReader { g in widget(data, g.size) }
                .containerBackground(for: .widget) {
                    GeometryReader { g in widget(data, g.size).background }
                }
        } else {
            VStack(spacing: 8) {
                Image(systemName: "moon.stars.fill").foregroundStyle(Palette.isha.accentColor)
                Text("Open Halo to set your city")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.7))
                    .multilineTextAlignment(.center)
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .containerBackground(for: .widget) {
                SkyBackground(palette: .isha, notchHeight: 14, reduceTransparency: false, highContrast: false, still: true)
            }
        }
    }

    private func widget(_ data: WidgetSnapshot, _ points: CGSize) -> HaloWidget {
        let size: HaloWidget.Size = switch family {
        case .systemSmall: .small
        case .systemMedium: .medium
        default: .large
        }
        return HaloWidget(size: size, data: data, points: points)
    }
}
