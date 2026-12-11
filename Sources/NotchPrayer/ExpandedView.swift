import SwiftUI

/// Open state: where you are and the madhab beside the notch, the current prayer with the
/// time left in it, the sun's path over today's landscape, and a row of prayer cards.
struct ExpandedView: View {
    @EnvironmentObject var store: PrayerStore
    @EnvironmentObject var state: NotchState
    @EnvironmentObject var scrub: ScrubModel
    @Environment(\.colorSchemeContrast) private var contrast
    let palette: Palette
    var glassFade = false
    @ViewState private var locationHover = false

    var body: some View {
        let high = contrast == .increased
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                locationButton(high: high)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(width: state.notchSize.width)
                MadhabFlip(accent: palette.accentColor)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .frame(height: state.notchSize.height)
            .padding(.horizontal, 14)

            if let today = store.today {
                hero(high: high)
                    .padding(.horizontal, 22)
                    .padding(.top, 8)
                SkyScene(schedule: today, palette: palette, glassFade: glassFade)
                    .frame(height: 108)
                    .padding(.horizontal, 12)
                    .padding(.top, 4)
                PrayerCards(schedule: today, accent: palette.accentColor, glassFade: glassFade)
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
            } else {
                EmptyLocationView().frame(maxHeight: .infinity)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func locationButton(high: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "location.fill").font(.system(size: 8.5, weight: .semibold))
            Text(store.placeName).lineLimit(1).truncationMode(.tail)
            Image(systemName: "chevron.down").font(.system(size: 7.5, weight: .bold))
                .opacity(locationHover ? 0.9 : 0.4)
        }
        .font(.system(size: 11, weight: .medium, design: .rounded))
        .foregroundStyle(.white.opacity(high || locationHover ? 0.95 : 0.65))
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background { if locationHover { GlassCapsule().transition(.opacity) } }
        .animation(Motion.snappy, value: locationHover)
        .contentShape(Capsule())
        .pointerHover { locationHover = $0 }
        .onTapGesture { state.showLocationMenu?() }
        .help("Change location")
    }

    private func hero(high: Bool) -> some View {
        let t = scrub.time ?? store.now
        let window = store.window(at: t)
        let accent = palette.accentColor
        let title: String = {
            switch scrub.snapped {
            case .lastThird: return "Last third"
            case .midnight: return "Midnight"
            default: return window?.kind.windowTitle ?? ""
            }
        }()
        let symbol = scrub.snapped == .lastThird ? "moon.stars" : (window?.kind.symbol ?? "sun.max")
        return VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(accent)
                    .contentTransition(.symbolEffect(.replace))
                Text(title)
                    .font(.system(size: 23, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .contentTransition(.opacity)
                Spacer(minLength: 8)
                Text(trailing(t, window: window))
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(high ? 0.95 : 0.7))
                    .contentTransition(.numericText())
            }
            .animation(Motion.snappy, value: title)

            GlowBar(progress: 1 - (window?.progress ?? 0), color: accent, height: 3, trackOpacity: 0.16,
                    animated: !scrub.isActive && scrub.time == nil)
        }
    }

    private func trailing(_ t: Date, window: (kind: PrayerKind, start: Date, end: Date, progress: Double)?) -> String {
        if scrub.isActive {
            let s = Int(t.timeIntervalSince(store.now)), a = abs(s)
            if a < 60 { return "now" }
            let h = a / 3600, m = (a % 3600) / 60
            let body = h > 0 ? "\(h) hr \(m) min" : "\(m) min"
            return s > 0 ? "in \(body)" : "\(body) ago"
        }
        if let a = store.arrival { return "\(a.title) has begun" }
        guard let window else { return "" }
        return "\(store.countdown(to: window.end, compact: false)) left"
    }
}

/// Every time of the day in two slim rows: last third, the five prayers and sunrise.
struct PrayerCards: View {
    @EnvironmentObject var store: PrayerStore
    @EnvironmentObject var scrub: ScrubModel
    let schedule: DaySchedule
    let accent: Color
    var glassFade = false
    @ViewState private var hovered: Marker?

    var body: some View {
        let current = currentMarker
        let cards = Marker.cards
        // Two rows: the night and morning on top, the afternoon and evening below.
        VStack(spacing: 4) {
            row(Array(cards.prefix(4)), current: current)
            row(Array(cards.dropFirst(4)), current: current)
        }
    }

    private func row(_ markers: [Marker], current: Marker?) -> some View {
        HStack(spacing: 4) {
            ForEach(markers, id: \.self) { m in
                card(m, isCurrent: m == current)
                    .pointerHover { inside in
                        withAnimation(Motion.snappy) {
                            if inside { hovered = m } else if hovered == m { hovered = nil }
                        }
                        // Hovering a card sends the sun to that moment.
                        if inside { scrub.pin(m) } else if hovered == nil { scrub.pin(nil) }
                    }
            }
        }
    }

    /// The last third shown is the next one to come.
    private func time(_ m: Marker) -> Date? {
        if m == .lastThird, store.now >= schedule[.isha] { return schedule.lastThird }
        return schedule.time(m)
    }

    private var currentMarker: Marker? {
        let now = store.now
        if let lt = schedule.time(.lastThird), now >= lt, now < schedule[.fajr] { return .lastThird }
        return store.window(at: now).map { .prayer($0.kind) }
    }

    private func card(_ m: Marker, isCurrent: Bool) -> some View {
        let isHovered = hovered == m
        let short: String
        let symbol: String
        switch m {
        case .lastThird: short = "Last ⅓"; symbol = "moon.stars.fill"
        case .midnight: short = "Midnight"; symbol = "moon.fill"
        case .prayer(let k): short = k.title; symbol = k.symbol
        }
        return HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(isCurrent ? accent : .white.opacity(0.7))
                .frame(width: 11)
            Text(short)
                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(isCurrent ? 1 : 0.8))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 2)
            Text(time(m).map { store.shortTimeString($0) } ?? "–")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1)
                .fixedSize()
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .shadow(color: .black.opacity(0.35), radius: 2)
        .background(GlassSurface(shape: RoundedRectangle(cornerRadius: 10, style: .continuous),
                                 tint: isCurrent ? accent : nil, clear: glassFade))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(accent.opacity(isCurrent ? 0.6 : 0), lineWidth: 1)
        )
        .offset(y: isHovered ? -2 : 0)
        .scaleEffect(isHovered ? 1.04 : 1)
    }
}

struct EmptyLocationView: View {
    @EnvironmentObject var store: PrayerStore

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: store.locationDenied ? "location.slash" : "location.circle")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(.white.opacity(0.7))
                .symbolEffect(.pulse, isActive: !store.locationDenied)
            Text(store.locationDenied ? "Location is off" : "Finding your location…")
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
            Text("Click the location in the top left to pick a city.")
                .font(.system(size: 11.5, design: .rounded))
                .foregroundStyle(.white.opacity(0.6))
        }
    }
}
