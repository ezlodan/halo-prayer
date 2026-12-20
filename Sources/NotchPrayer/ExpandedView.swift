import SwiftUI

/// Open state: where you are and the Prayer | Niyyah switch beside the notch, the current prayer with the
/// time left in it, the sun's path over today's landscape, and a row of prayer cards.
struct ExpandedView: View {
    @EnvironmentObject var store: PrayerStore
    @EnvironmentObject var state: NotchState
    @EnvironmentObject var scrub: ScrubModel
    @EnvironmentObject var niyyah: NiyyahModel
    @Environment(\.colorSchemeContrast) private var contrast
    let palette: Palette
    /// The prayers' own colours, whichever side is up.
    let prayerPalette: Palette
    var glassFade = false
    /// The Niyyah side is up.
    var showsNiyyah = false
    @ViewState private var locationHover = false

    var body: some View {
        let high = contrast == .increased
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                locationButton(high: high)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(width: state.notchSize.width)
                SideToggle(showsNiyyah: showsNiyyah) { niyyah in
                    withAnimation(Motion.standard) { self.niyyah.isShowing = niyyah; state.isArrival = false }
                }
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .frame(height: state.notchSize.height)
            // Prayer | Niyyah is wider than its side of the notch at the usual inset, so that
            // side runs closer to the edge and the pill stays clear of the hardware notch.
            .padding(.leading, 14)
            .padding(.trailing, 4)

            if let today = store.today {
              ZStack(alignment: .top) {
               ground(today)
               if showsNiyyah {
                NiyyahView(schedule: today)
                    .transition(.opacity)
               } else {
               VStack(spacing: 0) {
                hero(high: high)
                    .frame(height: Self.header, alignment: .top)
                    .padding(.horizontal, 22)
                    .padding(.top, 8)
                SkyScene(schedule: today, palette: palette)
                    .frame(height: Self.scene)
                    .padding(.horizontal, 12)
                    .padding(.top, 4)
                PrayerCards(schedule: today, accent: palette.accentColor)
                    .frame(height: Self.cards)
                    .padding(.horizontal, NotchState.openInset)
                    .padding(.top, 8)
               }
               .transition(.opacity)
               }
              }
            } else {
                EmptyLocationView().frame(maxHeight: .infinity)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .overlay(Motes())
    }

    /// Both sides share these heights, so the city stands in the same place on each.
    static let header: CGFloat = 38, scene: CGFloat = 94
    /// The row of cards along the bottom. With the open height, this leaves `openInset` below
    /// them, the same as at the sides, so their corners sit concentric with the notch's.
    static let cards: CGFloat = 57

    /// The city and the light over it, behind either side.
    private func ground(_ today: DaySchedule) -> some View {
        let size = CGSize(width: state.expandedSize.width - 24, height: Self.scene)
        let path = SunPath(size: size, schedule: today)
        let sun = path.point(scrub.time ?? store.now)
        let warmth = niyyah.warmth
        let heat = showsNiyyah ? niyyah.heat : 0
        return ZStack(alignment: .top) {
            // Light spreading up the sky from behind the city.
            RadialGradient(colors: [Color(hex: 0xFFC068), Color(hex: 0xFF7A22).opacity(0.55), Color(hex: 0xD04A14).opacity(0.22), .clear],
                           center: .center, startRadius: 0, endRadius: 210)
                .frame(width: 440, height: 440)
                .scaleEffect(x: 1.15, y: 0.5 + 0.25 * heat)
                .offset(y: size.height * SunPath.horizonRatio - 220)
                .opacity(heat)
                .blendMode(.plusLighter)
                .frame(width: size.width, height: size.height, alignment: .top)
                .allowsHitTesting(false)
            SceneGround(palette: prayerPalette, schedule: today, size: size,
                        orbX: showsNiyyah ? NiyyahArc.point(niyyah.sun(at: store.now), size).x : sun.x,
                        orbAbove: showsNiyyah || sun.y < path.horizonY,
                        candle: showsNiyyah ? 1 : 0, warmth: warmth, glassFade: glassFade)
        }
        .padding(.top, 8 + Self.header + 4)
    }

    private func locationButton(high: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "location.fill").font(.system(size: 8.5, weight: .semibold))
            Text(store.placeName).lineLimit(1).minimumScaleFactor(0.8).truncationMode(.tail)
                .contentTransition(.opacity)
                .animation(Motion.standard, value: store.placeName)
            Image(systemName: "chevron.down").font(.system(size: 7.5, weight: .bold))
                .opacity(locationHover ? 0.9 : 0.4)
        }
        .font(.system(size: 11, weight: .medium, design: .rounded))
        .foregroundStyle(.white.opacity(high || locationHover ? 0.95 : 0.65))
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background { if locationHover { GlassCapsule().transition(.opacity) } }
        .animation(Motion.quick, value: locationHover)
        .contentShape(Capsule())
        .pointerHover { locationHover = $0 }
        .onTapGesture { state.showLocationMenu?() }
        .help("Change location")
    }

    private func hero(high: Bool) -> some View {
        let t = scrub.goal ?? scrub.time ?? store.now
        let window = store.window(at: t)
        let accent = palette.accentColor
        let title: String = {
            switch scrub.snapped {
            case .lastThird: return "Last third"
            case .midnight: return "Midnight"
            default: return window?.title ?? ""
            }
        }()
        let symbol = scrub.snapped == .lastThird ? "moon.stars" : (window?.kind.symbol ?? "sun.max")
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(accent)
                    .contentTransition(.opacity)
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
            .animation(Motion.standard, value: title)
            // The minutes and "has begun" ease over, also when a card is hovered; only while the
            // sun is dragged by hand do they just keep up.
            .animation(Motion.standard, value: scrub.isDragging ? "" : trailing(t, window: window))

            // Always the prayer's progress, as before. While a prayer card is hovered it shows the
            // way to that prayer (or since it) instead.
            let span = journey(to: scrub.pinned)
            GlowBar(progress: span?.fill ?? window?.progress(at: t) ?? 0, color: palette.light(for: window), height: 3,
                    trackOpacity: 0.16, animated: !scrub.isDragging)
                .opacity(span?.past == true ? 0.45 : 1)
                .animation(Motion.quick, value: span?.past == true)
        }
    }

    /// The hovered card against now. The current prayer: how far through it. One still to come:
    /// how much of the wait for it, counted from the start of the current prayer, is behind you.
    /// One already gone: a dim full line, read with "3h ago".
    private func journey(to m: Marker?) -> (fill: Double, past: Bool)? {
        guard let m, let d = store.today else { return nil }
        let now = store.now
        // As on the card: after Isha, the last third is tonight's.
        guard let target = m == .lastThird && now >= d[.isha] ? d.lastThird : d.time(m) else { return nil }
        guard let current = store.window(at: now) else { return nil }
        if case .prayer(let k) = m, k == current.kind, !current.isWaiting { return (current.progress(at: now), false) }
        guard target > now else { return (1, true) }
        let from = min(current.start, now)
        return (min(1, max(0, now.timeIntervalSince(from) / max(1, target.timeIntervalSince(from)))), false)
    }

    private func trailing(_ t: Date, window: PrayerWindow?) -> String {
        if scrub.isActive {
            let s = Int(t.timeIntervalSince(store.now)), a = abs(s)
            if a < 60 { return "now" }
            let span = TimeSpan.text(Double(a))
            return s > 0 ? "in \(span)" : "\(span) ago"
        }
        if let a = store.arrival { return "\(a.title) has begun" }
        guard let window else { return "" }
        let left = store.countdown(to: window.end)
        return window.isWaiting ? "in \(left)" : "\(left) left"
    }
}

/// Every time of the day in one slim row: last third, the five prayers and sunrise.
struct PrayerCards: View {
    @EnvironmentObject var store: PrayerStore
    @EnvironmentObject var scrub: ScrubModel
    let schedule: DaySchedule
    let accent: Color
    @ViewState private var hovered: Marker?

    var body: some View {
        let current = currentMarker
        HStack(spacing: 4) {
            ForEach(Marker.cards, id: \.self) { m in
                card(m, isCurrent: m == current)
                    .pointerHover { inside in
                        withAnimation(Motion.quick) {
                            if inside { hovered = m } else if hovered == m { hovered = nil }
                        }
                        // Hovering a card sends the sun to that moment.
                        if inside { scrub.pin(m) } else if hovered == nil { scrub.pin(nil) }
                    }
            }
        }
        .animation(Motion.slow, value: current)
    }

    /// The last third shown is the next one to come.
    private func time(_ m: Marker) -> Date? {
        if m == .lastThird, store.now >= schedule[.isha] { return schedule.lastThird }
        return schedule.time(m)
    }

    private var currentMarker: Marker? {
        let now = store.now
        if let lt = schedule.time(.lastThird), now >= lt, now < schedule[.fajr] { return .lastThird }
        // Between midnight and the last third no prayer is open, so no card is lit.
        return store.window(at: now).flatMap { $0.isWaiting ? nil : .prayer($0.kind) }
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
        return VStack(spacing: 3) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(isCurrent ? accent : .white.opacity(0.65))
            Text(short)
                .font(.system(size: 9.5, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(isCurrent ? 1 : 0.75))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(time(m).map { store.shortTimeString($0) } ?? "–")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.vertical, 7)
        .background(GlassSurface(shape: RoundedRectangle(cornerRadius: NotchState.cardRadius, style: .continuous),
                                 tint: isCurrent ? accent : nil))
        // Denser than the clear glass around it: a dark body under the cards' own glass.
        .background(RoundedRectangle(cornerRadius: NotchState.cardRadius, style: .continuous).fill(.black.opacity(0.22)))
        .overlay(
            RoundedRectangle(cornerRadius: NotchState.cardRadius, style: .continuous)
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
