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

// MARK: - Sunnah (the Sunnah tab, at widget size)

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

/// The same words, rings and rows as the Sunnah tab, under the same stars. A row ticks in place.
struct SunnahEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SunnahEntry

    var body: some View {
        if let data = entry.data {
            let accent = data.palette.accentColor
            Group {
                switch family {
                case .systemSmall: small(data, accent)
                case .systemMedium: medium(data, accent)
                default: large(data, accent)
                }
            }
            .foregroundStyle(.white)
            .containerBackground(for: .widget) {
                StarSky(palette: data.palette, count: family == .systemLarge ? 150 : 70)
            }
        } else {
            EmptyWidget()
        }
    }

    private func title(_ data: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(SunnahWords.progress(data.done, of: data.total))
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.7))
            Text("Today").font(.system(size: 22, weight: .bold, design: .rounded))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.85)
    }

    /// The next ones to pray, in the day's order; when they run out, the last ones prayed.
    private func next(_ data: WidgetSnapshot, _ n: Int) -> [WidgetSnapshot.Card] {
        let open = data.cards.indices.filter { !data.cards[$0].done }.prefix(n)
        let rest = data.cards.indices.filter { data.cards[$0].done }.suffix(n - open.count)
        return (open + rest).sorted().map { data.cards[$0] }
    }

    private func rows(_ cards: [WidgetSnapshot.Card], _ data: WidgetSnapshot, _ accent: Color, size: CGFloat, symbols: Bool = true) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(cards.enumerated()), id: \.element.id) { i, c in
                Toggle(isOn: c.done, intent: ToggleSunnah(item: c.id, day: data.day)) {
                    Text(SunnahItem(rawValue: c.id)?.title ?? c.detail)
                }
                .toggleStyle(SunnahRow(symbol: symbols ? SunnahItem(rawValue: c.id)?.prayerSymbol ?? c.symbol : nil, accent: accent, size: size))
                if i < cards.count - 1 { Rectangle().fill(.white.opacity(0.08)).frame(height: 0.5) }
            }
        }
    }

    private func small(_ data: WidgetSnapshot, _ accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            title(data)
            // Too narrow for the symbols and the whole of "2 after Maghrib".
            rows(next(data, 3), data, accent, size: 13, symbols: false)
        }
        .padding(16)
    }

    private func medium(_ data: WidgetSnapshot, _ accent: Color) -> some View {
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 0) {
                title(data)
                Spacer(minLength: 4)
                DayRing(part: Double(data.done) / Double(max(1, data.total)), accent: accent, size: 62, width: 7)
                    .accessibilityHidden(true)
            }
            .frame(width: 112, alignment: .leading)
            rows(next(data, 4), data, accent, size: 14)
        }
        .padding(16)
    }

    private func large(_ data: WidgetSnapshot, _ accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 14) {
                title(data).fixedSize()
                WeekRings(days: data.week, accent: accent, font: .system(size: 11, weight: .semibold, design: .rounded), size: 22)
            }
            rows(data.cards, data, accent, size: 15)
        }
        .padding(16)
    }
}

private struct SunnahRow: ToggleStyle {
    let symbol: String?
    let accent: Color
    let size: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        let done = configuration.isOn
        HStack(spacing: size * 0.6) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: max(11, size - 2), weight: .semibold))
                    .foregroundStyle(done ? accent : .white.opacity(0.7))
                    .frame(width: size + 6)
            }
            configuration.label
                .font(.system(size: size, weight: .semibold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 2)
            Tick(done: done, accent: accent, font: .system(size: size + 5, weight: .regular))
        }
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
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
        let zone: TimeZone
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
            place: s.place, city: SkylineChoice.city(s.skyline, here: City.near(latitude: s.latitude, longitude: s.longitude)), waterfront: s.waterfront,
            times: PrayerKind.allCases.map { NextPrayerEntry.Slot(kind: $0, time: today[$0]) }, zone: s.zone))
    }
}

/// "56m left" or "in 41m", running by itself.
struct TimeLeft: View {
    let window: PrayerWindow
    let zone: TimeZone
    var body: some View {
        TimeLeftText(end: window.end, before: window.isWaiting ? "in" : "", after: window.isWaiting ? "" : "left")
    }
}

struct NextPrayerView: View {
    @Environment(\.widgetFamily) private var family
    let entry: NextPrayerEntry

    var body: some View {
        if let info = entry.info {
            switch family {
            case .accessoryCircular: circular(info)
            case .accessoryRectangular: rectangular(info)
            case .accessoryInline:
                Text("\(info.window.title) · \(info.window.isWaiting ? "at" : "until") \(ClockText.string(info.window.end, info.zone))")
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
            TimeLeft(window: i.window, zone: i.zone)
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
            TimeLeft(window: i.window, zone: i.zone)
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.8))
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
        let current = i.window.kind
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: i.window.kind.symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(accent)
                Text(i.window.title).font(.system(size: 21, weight: .bold, design: .rounded))
                Spacer(minLength: 6)
                TimeLeft(window: i.window, zone: i.zone)
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.8))
            }
            WidgetGlowLine(window: i.window, color: i.palette.light(for: i.window))
                .padding(.top, 8)
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                ForEach(i.times) { slot in
                    let on = slot.kind == current
                    VStack(spacing: 2) {
                        Image(systemName: slot.kind.symbol)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(on ? accent : .white.opacity(0.8))
                        Text(slot.kind.title).font(.system(size: 11, weight: .medium, design: .rounded))
                            .lineLimit(1).minimumScaleFactor(0.9)
                        Text(ClockText.string(slot.time, i.zone, short: true)).font(.system(size: 12, weight: .semibold, design: .rounded))
                            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.9)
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

private let candle = Color(red: 1, green: 0.5, blue: 0.14), candleGlow = Color(red: 1, green: 0.7, blue: 0.28)

/// The Dynamic Island in the app's island style. Detailed: the prayer's name on the left, the
/// time left on the right; while an intention runs, its own words and its time. Minimal: one line
/// of light running from the left of the island to its right, or with an intention a line each.
/// Rings: the prayer's ring with the intention's inside. The island's edge takes the halo's colour.
struct HaloLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: HaloActivityAttributes.self) { context in
            LockScreenHalo(state: context.state, stale: context.isStale, settings: loadSettings())
                .activityBackgroundTint(.black)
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
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.8))
                    .padding(.trailing, 6)
                    .padding(.top, 7)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        HaloLine(start: s.start, end: s.end, color: s.accent, glow: s.halo, height: 3)
                        IntentionLine(state: s)
                    }
                    .padding(.horizontal, 8)
                    .padding(.top, 4)
                }
            } compactLeading: {
                switch s.style {
                case "detailed":
                    Text(s.intention ?? s.title)
                        .font(.system(size: s.hasNiyyah ? 12 : 13, weight: .semibold, design: .rounded))
                        .lineLimit(1)
                        .foregroundStyle(.white)
                        // Any wider and the system hides the whole island.
                        .frame(maxWidth: 64, alignment: .leading)
                        .padding(.leading, 2)
                case "rings":
                    ActivityRings(state: s)
                default:
                    IslandLine(start: s.start, end: s.hasNiyyah ? s.end : s.middle, color: s.accent, glow: s.halo)
                }
            } compactTrailing: {
                switch s.style {
                case "detailed":
                    TimeLeftText(end: s.niyyahEnd ?? s.end, before: s.waiting && !s.hasNiyyah ? "in" : "")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(s.hasNiyyah ? candleGlow : .white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 64, alignment: .trailing)
                case "rings":
                    EmptyView()
                default:
                    if let a = s.niyyahStart, let b = s.niyyahEnd {
                        IslandLine(start: a, end: b, color: candle, glow: candleGlow)
                    } else {
                        IslandLine(start: s.middle, end: s.end, color: s.accent, glow: s.halo)
                    }
                }
            } minimal: {
                ActivityRings(state: s)
            }
            .keylineTint(s.halo)
        }
    }
}

private extension HaloActivityAttributes.ContentState {
    /// Where Minimal's line passes under the island.
    var middle: Date { start.addingTimeInterval(end.timeIntervalSince(start) / 2) }
    /// What was written for the time that's running; a plain word where nothing was.
    var intention: String? { hasNiyyah ? (niyyahText.flatMap { $0.isEmpty ? nil : $0 } ?? "Intention") : nil }
}

/// "56m left" / "in 41m", for the island.
struct IslandTimeLeft: View {
    let state: HaloActivityAttributes.ContentState
    var zone: TimeZone = .current
    var body: some View {
        TimeLeftText(end: state.end, before: state.waiting ? "in" : "", after: state.waiting ? "" : "left")
            .multilineTextAlignment(.trailing)
            .lineLimit(1)
    }
}

/// The intention in its own words, its time, and its candle burning.
struct IntentionLine: View {
    let state: HaloActivityAttributes.ContentState
    var body: some View {
        if let text = state.intention, let a = state.niyyahStart, let b = state.niyyahEnd {
            VStack(spacing: 6) {
                HStack(spacing: 8) {
                    Text(text).lineLimit(1)
                    Spacer(minLength: 6)
                    // A fixed width: a running time has no size of its own, and asking for it ends the island.
                    TimeLeftText(end: b, after: "left").foregroundStyle(.white.opacity(0.8)).lineLimit(1)
                        .multilineTextAlignment(.trailing).frame(width: 96, alignment: .trailing)
                }
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                HaloLine(start: a, end: b, color: candle, glow: candleGlow, height: 3)
            }
        }
    }
}

/// Rings at island size: the prayer's, and a running intention's inside it. They keep room for
/// their glow, which the island would otherwise cut off square.
struct ActivityRings: View {
    let state: HaloActivityAttributes.ContentState
    var body: some View {
        ZStack {
            ring(state.start, state.end, state.accent, state.halo, size: 20)
            if let a = state.niyyahStart, let b = state.niyyahEnd { ring(a, b, candle, candleGlow, size: 11) }
        }
        .padding(3)
    }

    private func ring(_ start: Date, _ end: Date, _ color: Color, _ glow: Color, size: CGFloat) -> some View {
        ProgressView(timerInterval: start...end, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
            .progressViewStyle(.circular)
            .tint(color)
            .frame(width: size, height: size)
            .shadow(color: glow.opacity(0.6), radius: 1.5)
    }
}

/// Minimal's line beside the island.
struct IslandLine: View {
    let start: Date
    let end: Date
    let color: Color
    let glow: Color
    var body: some View {
        HaloLine(start: start, end: end, color: color, glow: glow, height: 2.5)
            .frame(width: 34)
            .padding(.horizontal, 5)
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

/// The Lock Screen: Today's title and line, under the current prayer's own sky.
struct LockScreenHalo: View {
    let state: HaloActivityAttributes.ContentState
    let stale: Bool
    let settings: HaloSettings?

    var body: some View {
        let zone = settings?.zone ?? .current
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: state.symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(state.accent)
                Text(state.title)
                    .font(.system(size: 23, weight: .bold, design: .rounded))
                    .lineLimit(1)
                Spacer(minLength: 8)
                Group {
                    if stale { Text("ended") } else { IslandTimeLeft(state: state, zone: zone) }
                }
                .font(.system(size: 17, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.9))
            }
            HaloLine(start: state.start, end: state.end, color: state.accent, glow: state.halo)
            if state.hasNiyyah {
                IntentionLine(state: state).padding(.top, 2)
            } else {
                Text("\(state.waiting ? "Begins" : "Ends") at \(ClockText.string(state.end, zone))")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.75))
            }
        }
        .foregroundStyle(.white)
        .padding(16)
        .background {
            let now = max(Date(), state.start)
            let palette = settings?.schedule(for: now).map { Palette.at(now, schedule: $0) } ?? .isha
            SkyBackground(palette: palette, notchHeight: 0, reduceTransparency: false, highContrast: false, still: true)
                .overlay(Color.black.opacity(0.28))
        }
    }
}
