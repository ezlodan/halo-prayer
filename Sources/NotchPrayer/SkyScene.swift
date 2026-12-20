import SwiftUI

/// The sun path over a small procedural landscape: horizon, dashed arc, one sun that
/// becomes the moon below the horizon.
struct SkyScene: View {
    @EnvironmentObject var store: PrayerStore
    @EnvironmentObject var state: NotchState
    @EnvironmentObject var scrub: ScrubModel
    @Environment(\.colorSchemeContrast) private var contrast

    let schedule: DaySchedule
    let palette: Palette
    @ViewState private var labelWidth: CGFloat = 100
    @ViewState private var nowLabelWidth: CGFloat = 80

    var body: some View {
        let t = scrub.time ?? store.now
        GeometryReader { geo in
            let path = SunPath(size: geo.size, schedule: schedule)
            let sun = path.point(t)
            let above = sun.y < path.horizonY
            let high = contrast == .increased

            ZStack(alignment: .topLeading) {
                PathLines(path: path, schedule: schedule, accent: palette.accentColor, highContrast: high)

                // Sun and moon hand over continuously around the horizon instead of swapping
                // views (the swap faded both out at once, so the orb went see-through).
                let rise = smoothstep(-5, 5, path.horizonY - sun.y)   // 0 = moon, 1 = sun
                // Hairline from the horizon down to the moon.
                if rise < 1 {
                    Rectangle()
                        .fill(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.05)],
                                             startPoint: .top, endPoint: .bottom))
                        .frame(width: 1, height: max(0, sun.y - path.horizonY))
                        .position(x: sun.x, y: (sun.y + path.horizonY) / 2)
                        .opacity(1 - rise)
                }

                // Kept fully inside the window, however wide the label gets (e.g. "Last third · 3:41 AM").
                let half = labelWidth / 2 + 2
                SunLabel(text: label(t), snapped: scrub.snapped != nil, visible: scrub.isActive)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { labelWidth = $0 }
                    .position(x: min(max(sun.x, half), max(half, geo.size.width - half)), y: max(9, sun.y - 19))

                // While the sun is moved away, a faint ghost of it keeps its place at "now".
                let home = path.point(store.now)
                let away = scrub.time.map { abs($0.timeIntervalSince(store.now)) > 120 } ?? false
                CelestialOrb(rise: smoothstep(-5, 5, path.horizonY - home.y), palette: palette,
                             moonPhase: MoonPhase.fraction(at: store.now), grabbed: false, snapped: false)
                    .opacity(away ? 0.28 : 0)
                    .animation(Motion.quick, value: away)
                    .position(home)

                // Its card: just "Now", in the same glass pill, kept inside the window and
                // out of the way while the moved sun's own label would sit on top of it.
                let nowHalf = nowLabelWidth / 2 + 2
                let nowX = min(max(home.x, nowHalf), max(nowHalf, geo.size.width - nowHalf))
                let labelX = min(max(sun.x, half), max(half, geo.size.width - half))
                let clash = abs(nowX - labelX) < nowHalf + half + 4 && abs(home.y - sun.y) < 22
                SunLabel(text: "Now", snapped: true, visible: away && !clash)
                    .opacity(0.75)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { nowLabelWidth = $0 }
                    .position(x: nowX, y: max(9, home.y - 19))

                CelestialOrb(rise: rise, palette: palette, moonPhase: MoonPhase.fraction(at: t),
                             grabbed: scrub.isActive, snapped: scrub.snapped != nil)
                    .position(sun)
            }
            .onAppear { scrub.sceneFrame = geo.frame(in: .named("canvas")) }
            .onChange(of: geo.frame(in: .named("canvas"))) { _, f in scrub.sceneFrame = f }
        }
    }

    private func label(_ t: Date) -> String {
        if let m = scrub.snapped {
            let title = m == .lastThird ? "Last third" : m.title
            // The card's own time while it's hovered; once it's left, the pill fades with the sun.
            return "\(title) · \(store.timeString(scrub.pinned != nil ? (scrub.goal ?? t) : t))"
        }
        return store.timeString(t)
    }
}

/// The city and its ground, behind both sides of the open view. One view for both, so it never
/// moves between them: only its colours change. On the Niyyah side the city sleeps until an
/// intention lights it.
struct SceneGround: View, Animatable {
    @EnvironmentObject var store: PrayerStore
    @EnvironmentObject var state: NotchState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let palette: Palette
    let schedule: DaySchedule
    let size: CGSize
    var orbX: CGFloat
    let orbAbove: Bool
    /// 0 on the Prayer side, 1 on the Niyyah side.
    var candle: Double
    /// The sleeping city (0) to the lit one (1).
    var warmth: Double
    /// Frosted Glass: the ground fades out so the glass below shows through.
    var glassFade = false

    nonisolated var animatableData: AnimatablePair<CGFloat, AnimatablePair<Double, Double>> {
        get { AnimatablePair(orbX, AnimatablePair(candle, warmth)) }
        set { orbX = newValue.first; candle = newValue.second.first; warmth = newValue.second.second }
    }

    var body: some View {
        let horizonY = size.height * SunPath.horizonRatio
        let rise: CGFloat = 62   // headroom so tall landmarks aren't cut off
        let below: CGFloat = 90  // the ground goes on under the cards
        let city = SkylineChoice.city(state.skylinePreview ?? state.skyline, here: store.city)
        Landscape(palette: palette.mix(.niyyah(warmth: warmth), candle),
                  seed: UInt64(max(0, Int(schedule.day.timeIntervalSince1970 / 86_400))),
                  horizon: rise, city: city, orbX: orbX + 20, orbAbove: orbAbove,
                  wake: warmth, wakeAlpha: candle, still: reduceMotion)
            // One skyline fades into another.
            .id(city?.id)
            .transition(.opacity)
            .frame(width: size.width + 40, height: rise + (size.height - horizonY) + below)
            // Same as the sky's mask: the gradient stays, and Solid fades an opaque layer over it.
            .mask {
                ZStack {
                    LinearGradient(stops: [.init(color: .white, location: 0), .init(color: .white, location: 0.36),
                                           .init(color: .white.opacity(0.35), location: 0.46),
                                           .init(color: .clear, location: 0.56)],
                                   startPoint: .top, endPoint: .bottom)
                    Color.white.opacity(glassFade ? 0 : 1)
                }
            }
            .offset(x: -20, y: horizonY - rise)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .allowsHitTesting(false)
    }
}

/// Horizon line, dashed arc and a subtle band for the last third of the night.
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

            // A faint, solid arc: brighter in the sky, dimmer below the horizon.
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

            // Midnight: a small faint tick across the arc (Isha's preferred time ends here).
            if let m = schedule.midnight {
                let pt = path.point(m)
                var mt = Path()
                mt.move(to: CGPoint(x: pt.x, y: pt.y - 3))
                mt.addLine(to: CGPoint(x: pt.x, y: pt.y + 3))
                ctx.stroke(mt, with: .color(.white.opacity(highContrast ? 0.9 : 0.4)),
                           style: StrokeStyle(lineWidth: 1, lineCap: .round))
            }

            // Sunrise tick on the horizon.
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

/// Time above the sun while you hold it. Becomes a glass pill when it snaps to a marker.
struct SunLabel: View {
    let text: String
    let snapped: Bool
    let visible: Bool

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: snapped ? .semibold : .medium, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.white.opacity(snapped ? 1 : 0.8))
            .padding(.horizontal, snapped ? 8 : 0)
            .padding(.vertical, snapped ? 3 : 0)
            .background {
                if snapped { GlassCapsule().transition(.opacity) }
            }
            .fixedSize()
            .opacity(visible ? 1 : 0)
            .animation(Motion.quick, value: snapped)
            .animation(Motion.quick, value: visible)
            .allowsHitTesting(false)
    }
}

/// The one body in the sky: a solid glowing sun by day, today's moon by night.
struct CelestialOrb: View {
    /// 0 = fully moon, 1 = fully sun; in between both are drawn, overlapping, so the orb never
    /// thins out.
    let rise: Double
    let palette: Palette
    let moonPhase: Double
    let grabbed: Bool
    let snapped: Bool

    var body: some View {
        let glow = palette.glowColor
        let sun = min(1, rise * 2), moon = min(1, (1 - rise) * 2)
        ZStack {
            MoonDisc(phase: moonPhase)
                .frame(width: 14, height: 14)
                .shadow(color: Color(hex: 0xDDE4FF).opacity(0.55), radius: grabbed ? 10 : 7)
                .opacity(moon)
            Circle()
                .fill(Color(hex: 0xFFF8E7))
                .frame(width: 13, height: 13)
                .shadow(color: .white.opacity(0.85), radius: 2.5)
                .shadow(color: glow.opacity(0.9), radius: grabbed ? 14 : 10)
                .shadow(color: glow.opacity(0.45), radius: grabbed ? 30 : 22)
                .opacity(sun)
        }
        .scaleEffect(snapped ? 1.22 : (grabbed ? 1.12 : 1))
        .animation(Motion.quick, value: snapped)
        .animation(Motion.quick, value: grabbed)
        .allowsHitTesting(false)
    }
}

/// Hermite smoothstep: 0 below `a`, 1 above `b`, eased in between.
func smoothstep(_ a: CGFloat, _ b: CGFloat, _ x: CGFloat) -> Double {
    let t = min(1, max(0, (x - a) / (b - a)))
    return Double(t * t * (3 - 2 * t))
}

/// A moon drawn in its real phase (0 new, 0.5 full), lit from the right while waxing.
struct MoonDisc: View {
    let phase: Double

    var body: some View {
        ZStack {
            Circle().fill(Color(hex: 0x2A2E44))
            MoonLitShape(phase: phase)
                .fill(RadialGradient(colors: [Color(hex: 0xFBFAF3), Color(hex: 0xC9CCD8)],
                                     center: .init(x: 0.42, y: 0.38), startRadius: 0, endRadius: 9))
            Circle().strokeBorder(.white.opacity(0.18), lineWidth: 0.5)
        }
    }
}

struct MoonLitShape: Shape {
    var phase: Double

    func path(in rect: CGRect) -> Path {
        let r = min(rect.width, rect.height) / 2
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let k = cos(2 * .pi * phase)       // 1 new → -1 full
        let side: CGFloat = phase < 0.5 ? 1 : -1
        let n = 40
        var p = Path()
        // Bright limb, top to bottom.
        for i in 0...n {
            let a = -Double.pi / 2 + Double.pi * Double(i) / Double(n)
            let pt = CGPoint(x: c.x + side * r * CGFloat(cos(a)), y: c.y + r * CGFloat(sin(a)))
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        // Terminator, bottom back to top.
        for i in 0...n {
            let a = Double.pi / 2 - Double.pi * Double(i) / Double(n)
            p.addLine(to: CGPoint(x: c.x + side * r * CGFloat(k * cos(a)), y: c.y + r * CGFloat(sin(a))))
        }
        p.closeSubpath()
        return p
    }
}
