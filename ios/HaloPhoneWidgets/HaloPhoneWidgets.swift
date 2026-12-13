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
            .configurationDisplayName("Prayer")
            .description("The current prayer and the time left in it, over the hour's sky.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
            .contentMarginsDisabled()
    }
}

struct NextPrayerEntry: TimelineEntry {
    let date: Date
    struct Info {
        let palette: Palette
        let window: PrayerWindow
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
        // Each window's turn, and the palette's blends: the countdown text runs itself in between.
        let dates = WidgetSnapshot.changes(from: now, hours: 12, settings: settings)
        completion(Timeline(entries: dates.map(entry), policy: .atEnd))
    }

    func entry(at date: Date) -> NextPrayerEntry {
        guard let s = loadSettings(), let today = s.schedule(for: date) else { return NextPrayerEntry(date: date, info: nil) }
        return NextPrayerEntry(date: date, info: .init(
            palette: Palette.at(date, schedule: today), window: today.window(at: date),
            place: s.place, city: City.near(latitude: s.latitude, longitude: s.longitude), waterfront: s.waterfront,
            times: PrayerKind.allCases.map { NextPrayerEntry.Slot(kind: $0, time: today[$0]) }))
    }
}

/// "56m left" or "in 41m", running by itself.
struct TimeLeft: View {
    let from: Date
    let window: PrayerWindow
    var body: some View {
        let range = min(from, window.end)...window.end
        HStack(spacing: 3) {
            if window.isWaiting { Text("in") }
            Text(timerInterval: range, countsDown: true, showsHours: true)
                .monospacedDigit()
            if !window.isWaiting { Text("left") }
        }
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
            case .accessoryInline:
                Text("\(info.window.title) · until \(Self.time.string(from: info.window.end))")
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

    // Lock screen: a ring of light that fills as the prayer's time passes.

    private func circular(_ i: NextPrayerEntry.Info) -> some View {
        ProgressView(timerInterval: i.window.start...i.window.end, countsDown: false) {
            Image(systemName: i.window.kind.symbol)
        } currentValueLabel: {
            Image(systemName: i.window.kind.symbol).font(.system(size: 15, weight: .semibold))
        }
        .progressViewStyle(.circular)
        .containerBackground(for: .widget) { AccessoryWidgetBackground() }
    }

    private func rectangular(_ i: NextPrayerEntry.Info) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: i.window.kind.symbol).font(.system(size: 12, weight: .semibold))
                Text(i.window.title).font(.system(size: 16, weight: .bold, design: .rounded))
            }
            TimeLeft(from: entry.date, window: i.window)
                .font(.system(size: 13, weight: .medium, design: .rounded))
            ProgressView(timerInterval: i.window.start...i.window.end, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                .progressViewStyle(.linear)
        }
        .containerBackground(for: .widget) { Color.clear }
    }

    // Home screen: the open notch's hero over the hour's sky.

    private func small(_ i: NextPrayerEntry.Info) -> some View {
        let accent = i.palette.accentColor
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: i.window.kind.symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(accent)
                Text(i.window.title).font(.system(size: 23, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.8).lineLimit(1)
            }
            TimeLeft(from: entry.date, window: i.window)
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.7))
                .padding(.top, 2)
            WidgetGlowLine(window: i.window, color: i.palette.light(for: i.window))
                .padding(.top, 9)
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .containerBackground(for: .widget) { scene(i, horizon: 0.66) }
    }

    private func medium(_ i: NextPrayerEntry.Info) -> some View {
        let accent = i.palette.accentColor
        let current = i.window.isWaiting ? nil : i.window.kind
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: i.window.kind.symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(accent)
                Text(i.window.title).font(.system(size: 21, weight: .bold, design: .rounded))
                Spacer(minLength: 6)
                TimeLeft(from: entry.date, window: i.window)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.7))
            }
            WidgetGlowLine(window: i.window, color: i.palette.light(for: i.window))
                .padding(.top, 8)
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                ForEach(i.times) { slot in
                    let on = slot.kind == current
                    VStack(spacing: 2) {
                        Image(systemName: slot.kind.symbol)
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(on ? accent : .white.opacity(0.65))
                        Text(slot.kind.title).font(.system(size: 9, weight: .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(on ? 1 : 0.75))
                            .lineLimit(1).minimumScaleFactor(0.7)
                        Text(Self.short(slot.time)).font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background {
                        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
                        shape.fill(.black.opacity(0.3))
                        shape.fill(LinearGradient(colors: [.white.opacity(0.1), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom))
                        if on { shape.fill(accent.opacity(0.38)) }
                    }
                    .overlay {
                        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
                        shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.24), .white.opacity(0.07)],
                                                          startPoint: .top, endPoint: .bottom), lineWidth: 0.75)
                        if on { shape.strokeBorder(accent.opacity(0.65), lineWidth: 1) }
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .padding(14)
        .containerBackground(for: .widget) { scene(i, horizon: 0.5) }
    }

    private static func short(_ d: Date) -> String {
        let f = DateFormatter()
        let uses12h = (DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current) ?? "").contains("a")
        f.dateFormat = uses12h ? "h:mm" : "HH:mm"
        return f.string(from: d)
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
                LinearGradient(colors: [.clear, .black.opacity(0.3)], startPoint: .center, endPoint: .bottom)
            }
        }
    }
}

/// The notch's glowing line, filling by itself as the time runs.
struct WidgetGlowLine: View {
    let window: PrayerWindow
    let color: Color
    var body: some View {
        ProgressView(timerInterval: window.start...window.end, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
            .progressViewStyle(.linear)
            .tint(color)
            .shadow(color: color.opacity(0.7), radius: 4)
    }
}

// MARK: - Live Activity

/// The Dynamic Island in the app's island style. Detailed: the prayer's name on the left, the
/// time left on the right. Minimal: one ring of light, filling. Tiny: a single small capsule
/// of light beside the island. In every style the island's own edge takes the halo's colour.
struct HaloLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: HaloActivityAttributes.self) { context in
            LockScreenHalo(state: context.state, stale: context.isStale)
                .activityBackgroundTint(Color.black.opacity(0.55))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let s = context.state
            let stale = context.isStale
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: s.symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(s.accent)
                        Text(s.title).font(.system(size: 21, weight: .bold, design: .rounded)).lineLimit(1)
                    }
                    .padding(.leading, 6)
                    .padding(.top, 2)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Group {
                        if stale { Text("ended") } else { IslandTimeLeft(state: s) }
                    }
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.7))
                    .padding(.trailing, 6)
                    .padding(.top, 8)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        HaloLine(start: s.start, end: s.end, color: s.accent, glow: s.halo, height: 3)
                        if let text = s.niyyahText, let a = s.niyyahStart, let b = s.niyyahEnd {
                            HStack(spacing: 8) {
                                Text(text.isEmpty ? "Niyyah" : text).lineLimit(1)
                                Spacer(minLength: 6)
                                Text(timerInterval: min(Date(), b)...b, countsDown: true).monospacedDigit()
                                    .frame(maxWidth: 70, alignment: .trailing)
                            }
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.85))
                            HaloLine(start: a, end: b, color: Color(red: 1, green: 0.5, blue: 0.14), glow: Color(red: 1, green: 0.7, blue: 0.28),
                                     height: 2.4)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.top, 4)
                }
            } compactLeading: {
                switch s.style {
                case "detailed":
                    Text(s.title).font(.system(size: 13, weight: .semibold, design: .rounded)).lineLimit(1)
                        .foregroundStyle(.white.opacity(0.92))
                        .padding(.leading, 2)
                case "tiny":
                    EmptyView()
                default:
                    HaloRing(state: s, size: 16)
                }
            } compactTrailing: {
                switch s.style {
                case "detailed":
                    Text(timerInterval: min(Date(), s.end)...s.end, countsDown: true, showsHours: false)
                        .monospacedDigit()
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.92))
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 46)
                case "tiny":
                    HaloCapsule(state: s)
                default:
                    if s.hasNiyyah {
                        Circle().fill(Color(red: 1, green: 0.5, blue: 0.14)).frame(width: 6, height: 6)
                            .shadow(color: Color(red: 1, green: 0.7, blue: 0.28), radius: 3)
                    } else {
                        Circle().fill(s.accent).frame(width: 5, height: 5).shadow(color: s.halo, radius: 3)
                    }
                }
            } minimal: {
                HaloRing(state: s, size: 16)
            }
            .keylineTint(s.halo)
        }
    }
}

/// "56m left" / "in 41m", for the island.
struct IslandTimeLeft: View {
    let state: HaloActivityAttributes.ContentState
    var body: some View {
        HStack(spacing: 3) {
            if state.waiting { Text("in") }
            Text(timerInterval: min(Date(), state.end)...state.end, countsDown: true)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 58, alignment: .trailing)
            if !state.waiting { Text("left") }
        }
    }
}

/// A ring of light that fills as the prayer's time passes: Minimal's halo, at island size.
struct HaloRing: View {
    let state: HaloActivityAttributes.ContentState
    let size: CGFloat
    var body: some View {
        ProgressView(timerInterval: state.start...state.end, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
            .progressViewStyle(.circular)
            .tint(state.accent)
            .frame(width: size, height: size)
            .shadow(color: state.halo.opacity(0.9), radius: 3)
    }
}

/// Tiny's single capsule of light. The island can't draw a live vertical fill, so it glows
/// in the accent with a small ring for the time.
struct HaloCapsule: View {
    let state: HaloActivityAttributes.ContentState
    var body: some View {
        HStack(spacing: 4) {
            Capsule().fill(state.accent).frame(width: 3, height: 14)
                .shadow(color: state.halo.opacity(0.9), radius: 3)
                .shadow(color: state.halo.opacity(0.6), radius: 7)
            if state.hasNiyyah {
                Capsule().fill(Color(red: 1, green: 0.5, blue: 0.14)).frame(width: 2.4, height: 14)
                    .shadow(color: Color(red: 1, green: 0.7, blue: 0.28), radius: 3)
            }
        }
    }
}

/// The notch's glowing line, filling as the time runs.
struct HaloLine: View {
    let start: Date
    let end: Date
    let color: Color
    let glow: Color
    var height: CGFloat = 3

    var body: some View {
        ProgressView(timerInterval: start...end, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
            .progressViewStyle(.linear)
            .tint(color)
            .scaleEffect(y: height / 4, anchor: .center)
            .shadow(color: glow.opacity(0.8), radius: 4)
    }
}

/// The Lock Screen: the open notch's hero on black glass.
struct LockScreenHalo: View {
    let state: HaloActivityAttributes.ContentState
    let stale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: state.symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(state.accent)
                Text(state.title)
                    .font(.system(size: 23, weight: .bold, design: .rounded))
                    .lineLimit(1)
                Spacer(minLength: 8)
                Group {
                    if stale { Text("\(state.title) has ended") } else { IslandTimeLeft(state: state) }
                }
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.7))
            }
            HaloLine(start: state.start, end: state.end, color: state.accent, glow: state.halo)
            if let text = state.niyyahText, let a = state.niyyahStart, let b = state.niyyahEnd {
                HStack(spacing: 8) {
                    Text(text.isEmpty ? "Niyyah" : text).lineLimit(1)
                    Spacer(minLength: 6)
                    Text("until \(b.formatted(date: .omitted, time: .shortened))")
                }
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.85))
                .padding(.top, 2)
                HaloLine(start: a, end: b, color: Color(red: 1, green: 0.5, blue: 0.14), glow: Color(red: 1, green: 0.7, blue: 0.28),
                         height: 2.4)
            } else {
                Text(state.waiting ? "Fajr at \(state.end.formatted(date: .omitted, time: .shortened))"
                                   : "Until \(state.end.formatted(date: .omitted, time: .shortened))")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
        .foregroundStyle(.white)
        .padding(16)
    }
}
