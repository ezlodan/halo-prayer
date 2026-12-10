import SwiftUI

/// Maps times of day onto a sun-path curve, centred on Dhuhr (solar noon).
struct SunPath {
    let size: CGSize
    let schedule: DaySchedule
    let horizonY: CGFloat
    private let amp: CGFloat
    private let v0: Double
    private let noon: Date

    static let day: TimeInterval = 86_400

    init(size: CGSize, schedule: DaySchedule) {
        self.size = size
        self.schedule = schedule
        noon = schedule[.dhuhr]
        horizonY = size.height * 0.6
        v0 = cos(2 * .pi * schedule[.sunrise].timeIntervalSince(schedule[.dhuhr]) / Self.day)
        let top: CGFloat = 16, bottom: CGFloat = 12
        amp = min((horizonY - top) / CGFloat(max(0.05, 1 - v0)),
                  (size.height - bottom - horizonY) / CGFloat(max(0.05, 1 + v0)))
    }

    /// 0…1 across the width, with Dhuhr at 0.5.
    func fraction(_ date: Date) -> Double {
        var f = (date.timeIntervalSince(noon) / Self.day) + 0.5
        f = f - floor(f)
        return f
    }

    func point(fraction f: Double) -> CGPoint {
        let v = cos(2 * .pi * (f - 0.5))
        return CGPoint(x: size.width * f, y: horizonY - CGFloat(v - v0) * amp)
    }

    func point(_ date: Date) -> CGPoint { point(fraction: fraction(date)) }

    func isAboveHorizon(_ date: Date) -> Bool { point(date).y < horizonY }

    func curve(from a: Double = 0, to b: Double = 1, steps: Int = 160) -> Path {
        var p = Path()
        for i in 0...steps {
            let f = a + (b - a) * Double(i) / Double(steps)
            let pt = point(fraction: f)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        return p
    }
}

struct SkyScene: View {
    let schedule: DaySchedule
    let now: Date
    let palette: Palette
    let next: PrayerKind?
    @Binding var hovered: PrayerKind?

    var body: some View {
        GeometryReader { geo in
            let path = SunPath(size: geo.size, schedule: schedule)
            let sun = path.point(now)
            let above = sun.y < path.horizonY

            ZStack(alignment: .topLeading) {
                // Sky: cross-fades between palettes.
                LinearGradient(colors: [palette.skyTop, palette.skyBottom], startPoint: .top, endPoint: .bottom)
                    .id(palette.id)
                    .transition(.opacity)

                // Sun glow, or a faint afterglow on the horizon at night.
                RadialGradient(colors: [palette.glow.opacity(above ? 0.85 : 0.4), palette.glow.opacity(0)],
                               center: UnitPoint(x: sun.x / geo.size.width,
                                                 y: min(sun.y, path.horizonY) / geo.size.height),
                               startRadius: 2, endRadius: geo.size.width * (above ? 0.42 : 0.3))
                    .blendMode(.screen)

                Atmosphere(palette: palette)

                Hills(palette: palette, horizonY: path.horizonY)

                SunCurve(path: path, nowFraction: path.fraction(now), accent: palette.accent)

                ForEach(PrayerKind.allCases) { kind in
                    PrayerDot(kind: kind,
                              time: schedule[kind],
                              isPast: schedule[kind] <= now,
                              isNext: kind == next,
                              isHovered: kind == hovered,
                              accent: palette.accent)
                        .pointerHover { inside in
                            guard kind.isPrayer else { return }
                            withAnimation(Motion.snappy) {
                                if inside { hovered = kind } else if hovered == kind { hovered = nil }
                            }
                        }
                        .position(path.point(schedule[kind]))
                }

                SunMarker(above: above, glow: palette.glow)
                    .position(sun)
                    .animation(.linear(duration: 1), value: sun)
            }
            .animation(.easeInOut(duration: 1.6), value: palette)
        }
    }
}

/// Horizon line, the full day's path, and a glowing trail from midnight to now.
struct SunCurve: View {
    let path: SunPath
    let nowFraction: Double
    let accent: Color

    var body: some View {
        Canvas { ctx, size in
            let horizon = Path { p in
                p.move(to: CGPoint(x: 0, y: path.horizonY))
                p.addLine(to: CGPoint(x: size.width, y: path.horizonY))
            }
            ctx.stroke(horizon, with: .color(.white.opacity(0.35)), lineWidth: 0.75)

            let full = path.curve()
            // Brighter above the horizon, faint below, like the Watch's solar face.
            ctx.drawLayer { above in
                above.clip(to: Path(CGRect(x: 0, y: 0, width: size.width, height: path.horizonY)))
                above.stroke(full, with: .color(.white.opacity(0.7)), lineWidth: 1.25)
            }
            ctx.drawLayer { below in
                below.clip(to: Path(CGRect(x: 0, y: path.horizonY, width: size.width, height: size.height)))
                below.stroke(full, with: .color(.white.opacity(0.28)), lineWidth: 1)
            }

            // Elapsed trail.
            let trail = path.curve(from: 0, to: nowFraction, steps: max(2, Int(160 * nowFraction)))
            let end = path.point(fraction: nowFraction)
            ctx.addFilter(.shadow(color: accent.opacity(0.8), radius: 4))
            ctx.stroke(trail,
                       with: .linearGradient(Gradient(colors: [accent.opacity(0), accent.opacity(0.95)]),
                                             startPoint: CGPoint(x: max(0, end.x - size.width * 0.45), y: 0),
                                             endPoint: end),
                       style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
        }
        .allowsHitTesting(false)
    }
}

struct SunMarker: View {
    let above: Bool
    let glow: Color

    var body: some View {
        ZStack {
            if above {
                Circle().fill(.white)
                    .frame(width: 14, height: 14)
                    .shadow(color: .white, radius: 4)
                    .shadow(color: glow, radius: 14)
                    .phaseAnimator([false, true]) { v, on in
                        v.scaleEffect(on ? 1.08 : 1)
                    } animation: { _ in .easeInOut(duration: 2.2) }
            } else {
                Circle().fill(.black)
                    .frame(width: 13, height: 13)
                    .overlay(Circle().strokeBorder(.white, lineWidth: 2.2))
                    .shadow(color: glow.opacity(0.7), radius: 6)
            }
        }
        .allowsHitTesting(false)
    }
}

struct PrayerDot: View {
    let kind: PrayerKind
    let time: Date
    let isPast: Bool
    let isNext: Bool
    let isHovered: Bool
    let accent: Color

    var body: some View {
        let d: CGFloat = kind.isPrayer ? 7 : 4
        ZStack {
            if isNext {
                Circle()
                    .stroke(accent, lineWidth: 1)
                    .frame(width: d, height: d)
                    .phaseAnimator([false, true]) { v, on in
                        v.scaleEffect(on ? 3 : 1).opacity(on ? 0 : 0.9)
                    } animation: { on in on ? .easeOut(duration: 1.6) : .linear(duration: 0.01) }
            }
            Circle()
                .fill(isNext ? accent : (isPast ? Color.white.opacity(0.9) : Color.black.opacity(0.35)))
                .overlay(Circle().strokeBorder(isNext ? accent : .white.opacity(isPast ? 0 : 0.8), lineWidth: 1.2))
                .frame(width: d, height: d)
                .shadow(color: isNext ? accent : .clear, radius: 5)
                .scaleEffect(isHovered ? 1.7 : 1)

            if isHovered {
                Text("\(kind.title)  \(PrayerStore.timeFormatter.string(from: time))")
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Capsule().fill(.black.opacity(0.55)))
                    .fixedSize()
                    .offset(y: -18)
                    .transition(.scale(scale: 0.7, anchor: .bottom).combined(with: .opacity))
            }
        }
        .frame(width: 22, height: 22)
        .contentShape(Rectangle())
    }
}

// MARK: - Landscape

/// Three drifting layers of soft hills, coloured by the time of day.
struct Hills: View {
    let palette: Palette
    let horizonY: CGFloat

    private struct Layer { let rise: CGFloat; let amp: CGFloat; let f1: Double; let f2: Double; let seed: Double; let speed: Double }
    private let layers: [Layer] = [
        Layer(rise: 10, amp: 9, f1: 0.018, f2: 0.041, seed: 1.3, speed: 0.020),
        Layer(rise: -6, amp: 8, f1: 0.025, f2: 0.057, seed: 4.1, speed: 0.045),
        Layer(rise: -22, amp: 7, f1: 0.031, f2: 0.072, seed: 7.7, speed: 0.08),
    ]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                for (i, l) in layers.enumerated() {
                    let base = horizonY - l.rise
                    let phase = t * l.speed
                    var p = Path()
                    p.move(to: CGPoint(x: 0, y: size.height))
                    var x: CGFloat = 0
                    while x <= size.width + 4 {
                        let xd = Double(x)
                        let y = base - l.amp * CGFloat(0.6 * sin(xd * l.f1 + l.seed + phase)
                                                       + 0.4 * sin(xd * l.f2 + l.seed * 2 + phase * 1.6))
                        p.addLine(to: CGPoint(x: x, y: y))
                        x += 4
                    }
                    p.addLine(to: CGPoint(x: size.width, y: size.height))
                    p.closeSubpath()
                    let c = palette.hills[min(i, palette.hills.count - 1)]
                    ctx.fill(p, with: .linearGradient(Gradient(colors: [c, c.opacity(0.92)]),
                                                       startPoint: CGPoint(x: 0, y: base - l.amp),
                                                       endPoint: CGPoint(x: 0, y: size.height)))
                }
            }
        }
        .opacity(0.9)
        .allowsHitTesting(false)
    }
}

/// Twinkling stars at night and slow floating dust in daylight.
struct Atmosphere: View {
    let palette: Palette

    private struct Speck { let x: Double; let y: Double; let r: Double; let phase: Double; let speed: Double }

    private static let specks: [Speck] = {
        var seed: UInt64 = 0x9E3779B97F4A7C15
        func rnd() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 11) / Double(1 << 53)
        }
        return (0..<46).map { _ in
            Speck(x: rnd(), y: rnd(), r: 0.5 + rnd() * 1.1, phase: rnd() * .pi * 2, speed: 0.6 + rnd() * 1.8)
        }
    }()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                if palette.stars > 0 {
                    for s in Self.specks {
                        let twinkle = 0.55 + 0.45 * sin(t * s.speed + s.phase)
                        let rect = CGRect(x: s.x * size.width, y: s.y * size.height * 0.62, width: s.r * 2, height: s.r * 2)
                        ctx.fill(Path(ellipseIn: rect), with: .color(.white.opacity(palette.stars * twinkle)))
                    }
                }
                if palette.dust > 0 {
                    for s in Self.specks.prefix(18) {
                        // Drift up and sideways, wrapping around.
                        let y = (s.y - t * 0.012 * s.speed).truncatingRemainder(dividingBy: 1)
                        let yy = (y < 0 ? y + 1 : y) * size.height
                        let x = s.x * size.width + 6 * sin(t * 0.5 + s.phase)
                        let a = palette.dust * (0.4 + 0.6 * sin(t * 0.8 + s.phase).magnitude)
                        let rect = CGRect(x: x, y: yy, width: s.r * 1.6, height: s.r * 1.6)
                        ctx.fill(Path(ellipseIn: rect), with: .color(palette.glow.opacity(a)))
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }
}
