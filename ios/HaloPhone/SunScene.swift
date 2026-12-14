import SwiftUI

/// Pressed, a control dims a little: the touch version of the Mac's hover.
struct PressDim: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(Motion.quick, value: configuration.isPressed)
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

/// The city on its calm water, as Today and Niyyah stand on it. On Niyyah the city sleeps until an
/// intention lights it.
struct SceneGround: View, Animatable {
    @EnvironmentObject var store: PhoneStore
    let palette: Palette
    let schedule: DaySchedule
    let size: CGSize
    var orbX: CGFloat
    let orbAbove: Bool
    var candle: Double
    var warmth: Double
    /// The niyyah's city: asleep until an intention wakes its windows.
    var sleeps = false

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
                  horizon: rise, city: store.skylineCity, orbX: orbX + 20, orbAbove: orbAbove, waterfront: true,
                  wake: warmth, wakeAlpha: sleeps ? 1 : candle)
            // One skyline fades into another, as on the Mac.
            .id(store.skylineCity?.id)
            .transition(.opacity)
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
        Text(text)
            .font(.system(size: 12, weight: snapped ? .semibold : .medium, design: .rounded))
            .monospacedDigit()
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

struct EmptyLocationView: View {
    @EnvironmentObject var store: PhoneStore

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: store.locationDenied ? "location.slash" : "location.circle")
                .font(.fit(22, .light))
                .foregroundStyle(.white.opacity(0.7))
                .symbolEffect(.pulse, isActive: !store.locationDenied)
            Text(store.locationDenied ? "Location is off" : "Finding your location…")
                .font(.fit(15, .semibold))
                .foregroundStyle(.white)
            Text("Tap the location in the top left to pick a city.")
                .font(.fit(13, .regular))
                .foregroundStyle(.white.opacity(0.6))
        }
        .padding(.bottom, 20)
    }
}
