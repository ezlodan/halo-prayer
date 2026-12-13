import ActivityKit
import SwiftUI
import WidgetKit

@main
struct HaloPhoneWidgets: WidgetBundle {
    var body: some Widget {
        NextPrayerWidget()
        PhoneSunnahWidget()
        HaloLiveActivity()
    }
}

/// Shared settings, or nil until the app has a place.
private func loadSettings() -> HaloSettings? { HaloShared.defaults.flatMap(HaloSettings.load) }

// MARK: - Sunnah (the Mac widget's own design, at iPhone sizes)

struct PhoneSunnahWidget: Widget {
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
    let data: WidgetSnapshot?
}

struct SunnahProvider: TimelineProvider {
    func placeholder(in context: Context) -> SunnahEntry { entry(at: Date()) }
    func getSnapshot(in context: Context, completion: @escaping (SunnahEntry) -> Void) { completion(entry(at: Date())) }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SunnahEntry>) -> Void) {
        let now = Date()
        guard let settings = loadSettings() else {
            completion(Timeline(entries: [SunnahEntry(date: now, data: nil)], policy: .after(now.addingTimeInterval(3600))))
            return
        }
        let dates = WidgetSnapshot.changes(from: now, hours: 24, settings: settings)
        let shown = dates.prefix(2)
        completion(Timeline(entries: shown.map(entry), policy: .after(dates.dropFirst(2).first ?? now.addingTimeInterval(24 * 3600))))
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
                .containerBackground(for: .widget) { GeometryReader { g in widget(data, g.size).background } }
        } else {
            EmptyWidget()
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

struct EmptyWidget: View {
    var body: some View {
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

// MARK: - Next prayer

struct NextPrayerWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NextPrayerWidget", provider: NextPrayerProvider()) { NextPrayerView(entry: $0) }
            .configurationDisplayName("Next prayer")
            .description("The next prayer over the hour's sky, counting down.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
            .contentMarginsDisabled()
    }
}

struct NextPrayerEntry: TimelineEntry {
    let date: Date
    struct Info {
        let palette: Palette
        let next: PrayerKind
        let nextTime: Date
        let windowStart: Date
        let place: String
        let city: City?
        let waterfront: Bool
        let times: [Slot]
    }
    struct Slot: Identifiable {
        let kind: PrayerKind
        let time: Date
        var id: PrayerKind { kind }
    }
    let info: Info?
}

struct NextPrayerProvider: TimelineProvider {
    func placeholder(in context: Context) -> NextPrayerEntry { entry(at: Date()) }
    func getSnapshot(in context: Context, completion: @escaping (NextPrayerEntry) -> Void) { completion(entry(at: Date())) }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NextPrayerEntry>) -> Void) {
        let now = Date()
        guard let settings = loadSettings() else {
            completion(Timeline(entries: [entry(at: now)], policy: .after(now.addingTimeInterval(3600))))
            return
        }
        // Each prayer, and the palette's blends: the countdown text runs itself in between.
        let dates = WidgetSnapshot.changes(from: now, hours: 12, settings: settings)
        completion(Timeline(entries: dates.map(entry), policy: .atEnd))
    }

    func entry(at date: Date) -> NextPrayerEntry {
        guard let s = loadSettings(), let today = s.schedule(for: date),
              let tomorrow = s.schedule(for: date.addingTimeInterval(86_400)) else {
            return NextPrayerEntry(date: date, info: nil)
        }
        let next = PrayerKind.prayers.first { today[$0] > date }.map { ($0, today[$0]) } ?? (.fajr, tomorrow[.fajr])
        let window = today.window(at: date)
        return NextPrayerEntry(date: date, info: .init(
            palette: Palette.at(date, schedule: today), next: next.0, nextTime: next.1, windowStart: window.start,
            place: s.place, city: City.near(latitude: s.latitude, longitude: s.longitude), waterfront: s.waterfront,
            times: PrayerKind.prayers.map { NextPrayerEntry.Slot(kind: $0, time: today[$0]) }))
    }
}

struct NextPrayerView: View {
    @Environment(\.widgetFamily) private var family
    let entry: NextPrayerEntry

    private static let time: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = DateFormatter.dateFormat(fromTemplate: "jmm", options: 0, locale: .current)
        return f
    }()

    var body: some View {
        if let info = entry.info {
            switch family {
            case .accessoryCircular: circular(info)
            case .accessoryRectangular: rectangular(info)
            case .accessoryInline: Text("\(info.next.title) \(Self.time.string(from: info.nextTime))")
                    .containerBackground(for: .widget) { Color.clear }
            case .systemMedium: medium(info)
            default: small(info)
            }
        } else if family == .accessoryInline || family == .accessoryCircular || family == .accessoryRectangular {
            Text("Open Halo").containerBackground(for: .widget) { Color.clear }
        } else {
            EmptyWidget()
        }
    }

    // Lock screen

    private func circular(_ i: NextPrayerEntry.Info) -> some View {
        ProgressView(timerInterval: i.windowStart...i.nextTime, countsDown: false) {
            Image(systemName: i.next.symbol)
        } currentValueLabel: {
            Image(systemName: i.next.symbol).font(.system(size: 16))
        }
        .progressViewStyle(.circular)
        .containerBackground(for: .widget) { AccessoryWidgetBackground() }
    }

    private func rectangular(_ i: NextPrayerEntry.Info) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: i.next.symbol)
                Text(i.next.title).font(.system(size: 15, weight: .semibold, design: .rounded))
                Spacer(minLength: 0)
                Text(Self.time.string(from: i.nextTime)).font(.system(size: 13, weight: .medium, design: .rounded))
            }
            Text(timerInterval: entry.date...i.nextTime, countsDown: true)
                .font(.system(size: 20, weight: .light, design: .rounded))
                .monospacedDigit()
            ProgressView(timerInterval: i.windowStart...i.nextTime, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                .progressViewStyle(.linear)
        }
        .containerBackground(for: .widget) { Color.clear }
    }

    // Home screen

    private func small(_ i: NextPrayerEntry.Info) -> some View {
        let accent = i.palette.accentColor
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                Image(systemName: i.next.symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(accent)
                Text(i.next.title).font(.system(size: 15, weight: .semibold, design: .rounded))
            }
            Text(Self.time.string(from: i.nextTime))
                .font(.system(size: 30, weight: .light, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.7)
                .padding(.top, 2)
            Text(timerInterval: entry.date...i.nextTime, countsDown: true)
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.7))
            Spacer(minLength: 0)
            dots(i, accent: accent)
        }
        .foregroundStyle(.white)
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .containerBackground(for: .widget) { scene(i, horizon: 0.62) }
    }

    private func medium(_ i: NextPrayerEntry.Info) -> some View {
        let accent = i.palette.accentColor
        return HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                Text(i.place).font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(.white.opacity(0.65))
                HStack(spacing: 5) {
                    Image(systemName: i.next.symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(accent)
                    Text(i.next.title).font(.system(size: 17, weight: .semibold, design: .rounded))
                }
                .padding(.top, 6)
                Text(timerInterval: entry.date...i.nextTime, countsDown: true)
                    .font(.system(size: 30, weight: .light, design: .rounded))
                    .monospacedDigit()
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 5) {
                ForEach(i.times) { slot in
                    let k = slot.kind, t = slot.time
                    let isNext = k == i.next
                    HStack {
                        Circle().fill(isNext ? accent : .white.opacity(t < entry.date ? 0.25 : 0.5)).frame(width: 4, height: 4)
                        Text(k.title).font(.system(size: 12, weight: isNext ? .bold : .medium, design: .rounded))
                        Spacer()
                        Text(Self.time.string(from: t)).font(.system(size: 12, weight: isNext ? .bold : .medium, design: .rounded))
                            .monospacedDigit()
                    }
                    .opacity(t < entry.date && !isNext ? 0.6 : 1)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.black.opacity(0.22)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 0.75))
            .frame(width: 140)
        }
        .foregroundStyle(.white)
        .padding(14)
        .containerBackground(for: .widget) { scene(i, horizon: 0.72) }
    }

    /// Five dots for the day's prayers: lit once passed, the next one ringed.
    private func dots(_ i: NextPrayerEntry.Info, accent: Color) -> some View {
        HStack(spacing: 6) {
            ForEach(i.times) { slot in
                let k = slot.kind, t = slot.time
                Circle()
                    .fill(t <= entry.date ? accent : .white.opacity(0.2))
                    .overlay(Circle().strokeBorder(k == i.next ? .white : .clear, lineWidth: 1))
                    .frame(width: 6, height: 6)
            }
        }
    }

    /// The hour's sky with the city on its horizon, as a still picture.
    private func scene(_ i: NextPrayerEntry.Info, horizon: CGFloat) -> some View {
        GeometryReader { g in
            let y = g.size.height * horizon
            let rise: CGFloat = 60
            ZStack(alignment: .topLeading) {
                SkyBackground(palette: i.palette, notchHeight: 0, reduceTransparency: false, highContrast: false, still: true)
                Landscape(palette: i.palette, seed: 1, horizon: rise, city: i.city, waterfront: i.waterfront, still: true)
                    .frame(width: g.size.width + 40, height: g.size.height - y + rise)
                    .offset(x: -20, y: y - rise)
                LinearGradient(colors: [.clear, .black.opacity(0.25)], startPoint: .center, endPoint: .bottom)
            }
        }
    }
}

// MARK: - Live Activity

struct HaloLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: HaloActivityAttributes.self) { context in
            LockScreenCountdown(state: context.state, stale: context.isStale)
                .activityBackgroundTint(Color.black.opacity(0.35))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let s = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Image(systemName: s.symbol).foregroundStyle(s.accent)
                        Text(s.title).font(.system(size: 16, weight: .semibold, design: .rounded)).lineLimit(1)
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(timerInterval: min(Date(), s.end)...s.end, countsDown: true)
                        .font(.system(size: 22, weight: .light, design: .rounded))
                        .monospacedDigit()
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 90)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    IslandLine(start: s.start, end: s.end, accent: s.accent).padding(.horizontal, 6).padding(.top, 6)
                }
            } compactLeading: {
                Image(systemName: s.symbol).foregroundStyle(s.accent)
            } compactTrailing: {
                Text(timerInterval: min(Date(), s.end)...s.end, countsDown: true, showsHours: false)
                    .monospacedDigit()
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundStyle(s.accent)
                    .frame(maxWidth: 46)
            } minimal: {
                Image(systemName: s.symbol).foregroundStyle(s.accent)
            }
            .keylineTint(s.accent)
        }
    }
}

/// The notch's glowing line, filling as the time runs.
struct IslandLine: View {
    let start: Date
    let end: Date
    let accent: Color

    var body: some View {
        ProgressView(timerInterval: start...end, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
            .progressViewStyle(.linear)
            .tint(accent)
            .shadow(color: accent.opacity(0.8), radius: 4)
    }
}

struct LockScreenCountdown: View {
    let state: HaloActivityAttributes.ContentState
    let stale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: state.symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(state.accent)
                Text(state.kind == .niyyah ? state.title : stale ? "Time for \(state.title)" : state.title)
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                Spacer()
                if !stale {
                    Text(timerInterval: min(Date(), state.end)...state.end, countsDown: true)
                        .font(.system(size: 26, weight: .light, design: .rounded))
                        .monospacedDigit()
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 120)
                }
            }
            IslandLine(start: state.start, end: state.end, accent: state.accent)
            Text(state.kind == .niyyah ? "Niyyah · until \(state.end.formatted(date: .omitted, time: .shortened))"
                                       : "Halo · at \(state.end.formatted(date: .omitted, time: .shortened))")
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.65))
        }
        .foregroundStyle(.white)
        .padding(16)
    }
}
