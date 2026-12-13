import SwiftUI

/// The open notch on iPhone, as on the Mac: where you are and the Prayer | Niyyah switch beside
/// the island, the current prayer with the time left in it, the sun's path over today's city,
/// and a row of prayer cards.
struct OpenPanel: View {
    @EnvironmentObject var store: PhoneStore
    @EnvironmentObject var scrub: ScrubModel
    @EnvironmentObject var niyyah: NiyyahModel
    @Environment(\.colorSchemeContrast) private var contrast
    let palette: Palette
    /// The prayers' own colours, whichever side is up.
    let prayerPalette: Palette
    let showsNiyyah: Bool
    let island: CGRect
    let size: CGSize
    @Binding var showPlace: Bool

    var body: some View {
        let high = contrast == .increased
        // The island, in the panel's own coordinates.
        let islandX = island.minX - (UIScreenWidth.value - size.width) / 2
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                LocationButton(high: high) { showPlace = true }
                    .frame(width: max(0, islandX - 10), alignment: .leading)
                    .padding(.leading, 10)
                Color.clear.frame(width: island.width)
                SideToggle(showsNiyyah: showsNiyyah) { n in
                    withAnimation(Motion.standard) { niyyah.isShowing = n }
                    if !n { niyyah.isEditing = false }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.trailing, 10)
            }
            .frame(height: island.height)
            .padding(.top, island.minY)
            .padding(.bottom, 6)

            if let today = store.today {
                ZStack(alignment: .top) {
                    ground(today)
                    if showsNiyyah {
                        NiyyahSide(schedule: today)
                            .transition(.opacity)
                    } else {
                        VStack(spacing: 0) {
                            Hero(palette: palette, high: high)
                                .frame(height: PanelMetrics.header, alignment: .top)
                                .padding(.horizontal, 22)
                                .padding(.top, 8)
                            PhoneSkyScene(schedule: today, palette: palette)
                                .frame(height: PanelMetrics.scene)
                                .padding(.horizontal, 12)
                                .padding(.top, 4)
                            PrayerCards(schedule: today, accent: palette.accentColor)
                                .frame(height: PanelMetrics.cards)
                                .padding(.horizontal, 12)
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
        .overlay(Embers())
        .coordinateSpace(name: "panel")
    }

    /// The city and the light over it, behind either side.
    private func ground(_ today: DaySchedule) -> some View {
        let scene = CGSize(width: size.width - 24, height: PanelMetrics.scene)
        let path = SunPath(size: scene, schedule: today)
        let sun = path.point(scrub.time ?? store.now)
        let heat = showsNiyyah ? niyyah.heat : 0
        return ZStack(alignment: .top) {
            // Light spreading up the sky from behind the city as the intention catches.
            RadialGradient(colors: [Color(hex: 0xFFC068), Color(hex: 0xFF7A22).opacity(0.55),
                                    Color(hex: 0xD04A14).opacity(0.22), .clear],
                           center: .center, startRadius: 0, endRadius: 220)
                .frame(width: 460, height: 460)
                .scaleEffect(x: 1.15, y: 0.5 + 0.25 * heat)
                .offset(y: scene.height * SunPath.horizonRatio - 230)
                .opacity(heat)
                .blendMode(.plusLighter)
                .frame(width: scene.width, height: scene.height, alignment: .top)
                .allowsHitTesting(false)
            SceneGround(palette: prayerPalette, schedule: today, size: scene,
                        orbX: showsNiyyah ? NiyyahArc.point(niyyah.sun(at: store.now), scene).x : sun.x,
                        orbAbove: showsNiyyah || sun.y < path.horizonY,
                        candle: showsNiyyah ? 1 : 0, warmth: niyyah.warmth)
        }
        .padding(.top, 8 + PanelMetrics.header + 4)
    }
}

/// The screen's width, read once: the panel needs it to find the island in its own space.
enum UIScreenWidth {
    static var value: CGFloat {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen.bounds.width }.first ?? 402
    }
}

/// The place, top left, as on the Mac. A tap opens the place sheet.
struct LocationButton: View {
    @EnvironmentObject var store: PhoneStore
    let high: Bool
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.flip()
            action()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: store.locationDenied && !store.hasLocation ? "location.slash.fill" : "location.fill")
                    .font(.system(size: 8.5, weight: .semibold))
                Text(store.placeName).lineLimit(1).truncationMode(.tail)
                    .contentTransition(.opacity)
                    .animation(Motion.standard, value: store.placeName)
                Image(systemName: "chevron.down").font(.system(size: 7.5, weight: .bold)).opacity(0.45)
            }
            .font(HaloType.location)
            .foregroundStyle(.white.opacity(high ? 0.95 : 0.7))
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .contentShape(Capsule())
        }
        .buttonStyle(PressDim())
        .accessibilityLabel("Location, \(store.placeName)")
        .accessibilityHint("Change location")
    }
}

/// Pressed, a control dims a little: the touch version of the Mac's hover.
struct PressDim: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(Motion.quick, value: configuration.isPressed)
    }
}

/// Prayer | Niyyah, beside the island.
struct SideToggle: View {
    let showsNiyyah: Bool
    let choose: (Bool) -> Void

    var body: some View {
        HStack(spacing: 0) {
            half("Prayer", on: !showsNiyyah) { choose(false) }
            half("Niyyah", on: showsNiyyah) { choose(true) }
        }
        .padding(2)
        .background(GlassCapsule())
        .fixedSize()
    }

    private func half(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Text(title)
            .font(HaloType.segment)
            .foregroundStyle(.white.opacity(on ? 1 : 0.6))
            .padding(.horizontal, 8)
            .padding(.vertical, 4.5)
            .background { if on { Capsule().fill(.white.opacity(0.2)).transition(.opacity) } }
            .contentShape(Capsule())
            .onTapGesture {
                guard !on else { return }
                Haptics.flip()
                action()
            }
            .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

/// The current prayer's symbol and name, the time left, and its glowing line. While the sun is
/// held it names the moment under it instead.
struct Hero: View {
    @EnvironmentObject var store: PhoneStore
    @EnvironmentObject var scrub: ScrubModel
    let palette: Palette
    let high: Bool

    var body: some View {
        let t = scrub.time ?? store.now
        let window = store.window(at: t)
        let title: String = {
            switch scrub.snapped {
            case .lastThird: return "Last third"
            case .midnight: return "Midnight"
            default: return window?.title ?? ""
            }
        }()
        let symbol = scrub.snapped == .lastThird ? "moon.stars.fill" : (window?.kind.symbol ?? "sun.max.fill")
        let right = trailing(t, window: window)
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(palette.accentColor)
                    .contentTransition(.opacity)
                Text(title)
                    .font(HaloType.display)
                    .foregroundStyle(.white)
                    .contentTransition(.opacity)
                Spacer(minLength: 8)
                Text(right)
                    .font(HaloType.body)
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(high ? 0.95 : 0.7))
                    .contentTransition(.numericText())
            }
            .animation(Motion.standard, value: title)
            .animation(Motion.standard, value: scrub.time == nil ? right : "")

            GlowBar(progress: window?.progress(at: t) ?? 0, color: palette.light(for: window), height: 3, trackOpacity: 0.16,
                    animated: !scrub.isActive && scrub.time == nil, pulse: store.pulse)
        }
        .accessibilityElement(children: .combine)
    }

    private func trailing(_ t: Date, window: PrayerWindow?) -> String {
        if scrub.isActive {
            let s = Int(t.timeIntervalSince(store.now)), a = abs(s)
            if a < 60 { return "now" }
            let h = a / 3600, m = (a % 3600) / 60
            let body = h > 0 ? "\(h) hr \(m) min" : "\(m) min"
            return s > 0 ? "in \(body)" : "\(body) ago"
        }
        if let a = store.arrival { return "\(a.title) has begun" }
        guard let window else { return "" }
        let left = store.countdown(to: window.end, compact: false)
        return window.isWaiting ? "in \(left)" : "\(left) left"
    }
}

// MARK: - Scene

/// The sun path over the city: horizon, a faint arc, one sun that becomes the moon below the
/// horizon. Touch and drag anywhere on it to hold the sun.
struct PhoneSkyScene: View {
    @EnvironmentObject var store: PhoneStore
    @EnvironmentObject var scrub: ScrubModel
    @Environment(\.colorSchemeContrast) private var contrast
    let schedule: DaySchedule
    let palette: Palette
    @State private var labelWidth: CGFloat = 100

    var body: some View {
        let t = scrub.time ?? store.now
        GeometryReader { geo in
            let path = SunPath(size: geo.size, schedule: schedule)
            let sun = path.point(t)
            let high = contrast == .increased
            ZStack(alignment: .topLeading) {
                PathLines(path: path, schedule: schedule, accent: palette.accentColor, highContrast: high)

                let rise = smoothstep(-5, 5, path.horizonY - sun.y)
                if rise < 1 {
                    Rectangle()
                        .fill(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.05)],
                                             startPoint: .top, endPoint: .bottom))
                        .frame(width: 1, height: max(0, sun.y - path.horizonY))
                        .position(x: sun.x, y: (sun.y + path.horizonY) / 2)
                        .opacity(1 - rise)
                }

                let half = labelWidth / 2 + 2
                SunLabel(text: label(t), snapped: scrub.snapped != nil, visible: scrub.isActive)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { labelWidth = $0 }
                    .position(x: min(max(sun.x, half), max(half, geo.size.width - half)), y: max(9, sun.y - 21))

                CelestialOrb(rise: rise, palette: palette, moonPhase: MoonPhase.fraction(at: t),
                             grabbed: scrub.isActive, snapped: scrub.snapped != nil, size: 14)
                    .position(sun)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { g in scrub.drag(x: g.location.x, width: geo.size.width, store: store) }
                .onEnded { _ in scrub.release() })
            .accessibilityElement()
            .accessibilityLabel("Sun path")
            .accessibilityValue(store.timeString(t))
            .accessibilityHint("Drag to see the day's prayer times")
        }
    }

    private func label(_ t: Date) -> String {
        if let m = scrub.snapped {
            let title = m == .lastThird ? "Last third" : m.title
            return "\(title) · \(store.timeString(t))"
        }
        return store.timeString(t)
    }
}

/// The city and its ground, behind both sides of the open view. On the Niyyah side the city
/// sleeps until an intention lights it.
struct SceneGround: View, Animatable {
    @EnvironmentObject var store: PhoneStore
    let palette: Palette
    let schedule: DaySchedule
    let size: CGSize
    var orbX: CGFloat
    let orbAbove: Bool
    var candle: Double
    var warmth: Double

    nonisolated var animatableData: AnimatablePair<CGFloat, AnimatablePair<Double, Double>> {
        get { AnimatablePair(orbX, AnimatablePair(candle, warmth)) }
        set { orbX = newValue.first; candle = newValue.second.first; warmth = newValue.second.second }
    }

    var body: some View {
        let horizonY = size.height * SunPath.horizonRatio
        let rise: CGFloat = 62
        let below: CGFloat = 90
        Landscape(palette: palette.mix(.niyyah(warmth: warmth), candle),
                  seed: UInt64(max(0, Int(schedule.day.timeIntervalSince1970 / 86_400))),
                  horizon: rise, city: store.city, orbX: orbX + 20, orbAbove: orbAbove, waterfront: store.waterfront,
                  wake: warmth, wakeAlpha: candle)
            .frame(width: size.width + 40, height: rise + (size.height - horizonY) + below)
            .mask(LinearGradient(stops: [0, 0.36, 0.46, 0.56].map { .init(color: .white, location: $0) },
                                 startPoint: .top, endPoint: .bottom))
            .offset(x: -20, y: horizonY - rise)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .allowsHitTesting(false)
    }
}

/// Horizon line, faint arc, the last third of the night in the accent, midnight and sunrise ticks.
struct PathLines: View {
    let path: SunPath
    let schedule: DaySchedule
    let accent: Color
    let highContrast: Bool

    var body: some View {
        Canvas { ctx, size in
            let lineAlpha = highContrast ? 0.9 : 0.42
            var horizon = Path()
            horizon.move(to: CGPoint(x: 0, y: path.horizonY))
            horizon.addLine(to: CGPoint(x: size.width, y: path.horizonY))
            ctx.stroke(horizon, with: .color(.white.opacity(lineAlpha * 0.8)), lineWidth: 0.75)

            let line = StrokeStyle(lineWidth: highContrast ? 1.4 : 1, lineCap: .round)
            let full = path.curve()
            ctx.drawLayer { above in
                above.clip(to: Path(CGRect(x: 0, y: 0, width: size.width, height: path.horizonY)))
                above.stroke(full, with: .color(.white.opacity(highContrast ? 0.9 : 0.38)), style: line)
            }
            ctx.drawLayer { below in
                below.clip(to: Path(CGRect(x: 0, y: path.horizonY, width: size.width, height: size.height)))
                below.stroke(full, with: .color(.white.opacity(highContrast ? 0.6 : 0.2)), style: line)
            }

            if let lt = schedule.time(.lastThird) {
                let a = path.fraction(lt), b = path.fraction(schedule[.fajr])
                let spans: [(Double, Double)] = a < b ? [(a, b)] : [(a, 1), (0, b)]
                for (s, e) in spans {
                    ctx.stroke(path.curve(from: s, to: e, steps: 40),
                               with: .color(accent.opacity(highContrast ? 1 : 0.55)),
                               style: StrokeStyle(lineWidth: 2, lineCap: .round))
                }
            }

            if let m = schedule.midnight {
                let pt = path.point(m)
                var mt = Path()
                mt.move(to: CGPoint(x: pt.x, y: pt.y - 3))
                mt.addLine(to: CGPoint(x: pt.x, y: pt.y + 3))
                ctx.stroke(mt, with: .color(.white.opacity(highContrast ? 0.9 : 0.4)),
                           style: StrokeStyle(lineWidth: 1, lineCap: .round))
            }

            let sr = path.point(schedule[.sunrise])
            var tick = Path()
            tick.move(to: CGPoint(x: sr.x, y: path.horizonY - 3.5))
            tick.addLine(to: CGPoint(x: sr.x, y: path.horizonY + 3.5))
            ctx.stroke(tick, with: .color(.white.opacity(highContrast ? 1 : 0.7)),
                       style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
        }
        .allowsHitTesting(false)
    }
}

/// The time above the sun while it's held; a glass pill when it snaps to a marker.
struct SunLabel: View {
    let text: String
    let snapped: Bool
    let visible: Bool

    var body: some View {
        Text(snapped ? text.uppercased() : text)
            .font(.system(size: 10, weight: snapped ? .semibold : .medium, design: .monospaced))
            .tracking(snapped ? 0.5 : 0)
            .foregroundStyle(.white.opacity(snapped ? 1 : 0.85))
            .padding(.horizontal, snapped ? 8 : 0)
            .padding(.vertical, snapped ? 3 : 0)
            .background { if snapped { GlassCapsule().transition(.opacity) } }
            .fixedSize()
            .opacity(visible ? 1 : 0)
            .animation(Motion.quick, value: snapped)
            .animation(Motion.quick, value: visible)
            .allowsHitTesting(false)
    }
}

// MARK: - Cards

/// Every time of the day in one slim row: last third, the five prayers and sunrise. Touch and
/// hold a card and the sun goes to its moment.
struct PrayerCards: View {
    @EnvironmentObject var store: PhoneStore
    @EnvironmentObject var scrub: ScrubModel
    let schedule: DaySchedule
    let accent: Color
    @State private var pressed: Marker?

    var body: some View {
        let current = currentMarker
        HStack(spacing: 4) {
            ForEach(Marker.cards, id: \.self) { m in
                card(m, isCurrent: m == current)
                    .onLongPressGesture(minimumDuration: 0.12, maximumDistance: 24) {
                    } onPressingChanged: { down in
                        withAnimation(Motion.quick) {
                            if down { pressed = m } else if pressed == m { pressed = nil }
                        }
                        if down { scrub.pin(m, store: store) } else if pressed == nil { scrub.release() }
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
        return store.window(at: now).flatMap { $0.isWaiting ? nil : .prayer($0.kind) }
    }

    private func card(_ m: Marker, isCurrent: Bool) -> some View {
        let isPressed = pressed == m
        let short: String, symbol: String
        switch m {
        case .lastThird: short = "Last ⅓"; symbol = "moon.stars.fill"
        case .midnight: short = "Midnight"; symbol = "moon.fill"
        case .prayer(let k): short = k.title; symbol = k.symbol
        }
        return VStack(spacing: 3) {
            Image(systemName: symbol)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(isCurrent ? accent : .white.opacity(0.65))
            Text(short)
                .font(HaloType.caption)
                .foregroundStyle(.white.opacity(isCurrent ? 1 : 0.75))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(time(m).map { store.shortTimeString($0) } ?? "–")
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .card(accent: isCurrent ? accent : nil)
        .offset(y: isPressed ? -2 : 0)
        .scaleEffect(isPressed ? 1.04 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

struct EmptyLocationView: View {
    @EnvironmentObject var store: PhoneStore

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: store.locationDenied ? "location.slash" : "location.circle")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(.white.opacity(0.7))
                .symbolEffect(.pulse, isActive: !store.locationDenied)
            Text(store.locationDenied ? "Location is off" : "Finding your location…")
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
            Text("Tap the location in the top left to pick a city.")
                .font(.system(size: 11.5, design: .rounded))
                .foregroundStyle(.white.opacity(0.6))
        }
        .padding(.bottom, 20)
    }
}
