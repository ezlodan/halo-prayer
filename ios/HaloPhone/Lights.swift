import SwiftUI

// The Mac notch's lights, as they are there: the glow bar, the pulse, breathing, the traced
// line, the capsule, the niyyah's candle, the sun and the moon.

/// A thin progress line with a bright head. It glides when it moves at least a pixel.
struct GlowBar: View {
    let progress: Double
    let color: Color
    var height: CGFloat = 3
    var trackOpacity: Double = 0.16
    var animated = true
    var drop: CGFloat = 0
    var bloom: Double = 0
    var pulse: Double = 0
    @State private var shown: Double = -1

    var body: some View {
        GeometryReader { g in
            let value = shown < 0 || !animated ? progress : shown
            let w = max(height, g.size.width * value)
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(trackOpacity))
                Capsule()
                    .fill(LinearGradient(colors: [color.opacity(0.6), color], startPoint: .leading, endPoint: .trailing))
                    .frame(width: w)
                    .shadow(color: color.opacity(0.6), radius: drop > 0 ? 3 : 4, y: drop)
                    .shadow(color: color.opacity(bloom), radius: 9, y: drop * 2)
                PulseLight(shape: Capsule(), color: color, pulse: pulse)
                Circle().fill(.white)
                    .frame(width: height * 2, height: height * 2)
                    .shadow(color: color.opacity(0.9), radius: drop > 0 ? 3 : 4, y: drop)
                    .offset(x: w - height)
            }
            .frame(height: height)
            .frame(maxHeight: .infinity, alignment: .center)
        }
        .frame(height: height * 2)
        .onAppear { shown = progress }
        .onChange(of: progress) { _, new in GlowBar.advance(from: shown, to: new, animated: animated) { shown = $0 } }
    }

    static func advance(from shown: Double, to new: Double, animated: Bool, set: (Double) -> Void) {
        if shown >= 0 && abs(new - shown) < 0.002 { return }
        if animated && shown >= 0 {
            withAnimation(Motion.slow) { set(new) }
        } else {
            var t = Transaction(); t.disablesAnimations = true
            withTransaction(t) { set(new) }
        }
    }
}

/// The pulse's light: the whole shape, bright, with a wide halo. Nothing at rest.
struct PulseLight<S: Shape>: View {
    let shape: S
    let color: Color
    let pulse: Double

    var body: some View {
        shape.fill(color)
            .shadow(color: color, radius: 4)
            .shadow(color: color.opacity(0.9), radius: 12)
            .shadow(color: color.opacity(0.6), radius: 22)
            .opacity(pulse)
            .allowsHitTesting(false)
    }
}

/// Breathes slowly while `active` (1 → .45 → 1 every 4 s, at 15 fps).
struct Breathing<Content: View>: View {
    let active: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        if active {
            TimelineView(.animation(minimumInterval: 1.0 / 15)) { tl in
                content().opacity(0.725 + 0.275 * cos(tl.date.timeIntervalSinceReferenceDate * 2 * .pi / 4))
            }
        } else {
            content()
        }
    }
}

/// The island's outline as one open line, as the Mac's NotchTrace: from the top of the left
/// end, round it, along the bottom, round the right end and up to its top. Trimmed from 0 it
/// fills left to right.
struct IslandTrace: Shape {
    func path(in rect: CGRect) -> Path {
        let r = rect.height / 2
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + r, y: rect.minY))
        p.addArc(center: CGPoint(x: rect.minX + r, y: rect.midY), radius: r,
                 startAngle: .degrees(270), endAngle: .degrees(90), clockwise: true)
        p.addLine(to: CGPoint(x: rect.maxX - r, y: rect.maxY))
        p.addArc(center: CGPoint(x: rect.maxX - r, y: rect.midY), radius: r,
                 startAngle: .degrees(90), endAngle: .degrees(270), clockwise: true)
        return p
    }
}

/// A small upright capsule that fills from the bottom, glowing like the traced line.
struct LightCapsule: View {
    let progress: Double
    let color: Color
    let width: CGFloat
    var breathing = false
    var pulse: Double = 0
    var rise: Double = 1
    /// The niyyah's deep orange inside a warm rim.
    var core = false
    @State private var shown: Double = -1

    var body: some View {
        GeometryReader { g in
            let value = shown < 0 ? progress : shown
            ZStack(alignment: .bottom) {
                Capsule().fill(.black.opacity(0.25))
                Capsule().fill(.white.opacity(0.36))
                Breathing(active: breathing) {
                    Capsule()
                        .fill(core ? Palette.lavaRim : color)
                        .overlay { if core { Capsule().fill(Palette.lavaCore).padding(width * 0.28) } }
                        .frame(height: max(width, g.size.height * value))
                        .shadow(color: color.opacity(0.75), radius: 2.5)
                        .shadow(color: color.opacity(0.6), radius: 7)
                }
                PulseLight(shape: Capsule(), color: color, pulse: pulse)
                    .frame(height: max(width, g.size.height * rise))
            }
        }
        .frame(width: width)
        .onAppear { shown = progress }
        .onChange(of: progress) { _, new in GlowBar.advance(from: shown, to: new, animated: new > shown - 0.5) { shown = $0 } }
    }
}

/// The niyyah's progress line: deep orange with a warm rim.
struct CandleBar: View {
    let progress: Double
    var height: CGFloat = 2.4
    var drop: CGFloat = 0
    var pulse = 0.0
    @State private var shown: Double = -1

    var body: some View {
        let amber = Palette.niyyah.accentColor
        GeometryReader { g in
            let w = max(height, g.size.width * (shown < 0 ? progress : shown))
            ZStack(alignment: .leading) {
                Capsule().fill(amber.opacity(0.2))
                ZStack {
                    Capsule().fill(Palette.lavaRim)
                    Capsule().fill(Palette.lavaCore).frame(height: height * 0.44).padding(.horizontal, height * 0.28)
                }
                .frame(width: w)
                .shadow(color: amber.opacity(0.9), radius: 2.5, y: drop)
                .shadow(color: amber.opacity(0.7), radius: 8, y: drop * 2)
                PulseLight(shape: Capsule(), color: amber, pulse: pulse)
            }
            .frame(height: height)
            .frame(maxHeight: .infinity, alignment: .center)
        }
        .frame(height: 6)
        .onAppear { shown = progress }
        .onChange(of: progress) { _, new in GlowBar.advance(from: shown, to: new, animated: true) { shown = $0 } }
    }
}

/// The one body in the sky: a solid glowing sun by day, today's moon by night.
struct CelestialOrb: View {
    /// 0 = fully moon, 1 = fully sun; in between both are drawn, overlapping.
    let rise: Double
    let palette: Palette
    let moonPhase: Double
    let grabbed: Bool
    let snapped: Bool
    var size: CGFloat = 13

    var body: some View {
        let glow = palette.glowColor
        let sun = min(1, rise * 2), moon = min(1, (1 - rise) * 2)
        ZStack {
            MoonDisc(phase: moonPhase)
                .frame(width: size + 1, height: size + 1)
                .shadow(color: Color(hex: 0xDDE4FF).opacity(0.55), radius: grabbed ? 10 : 7)
                .opacity(moon)
            Circle()
                .fill(Color(hex: 0xFFF8E7))
                .frame(width: size, height: size)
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
        let k = cos(2 * .pi * phase)
        let side: CGFloat = phase < 0.5 ? 1 : -1
        let n = 40
        var p = Path()
        for i in 0...n {
            let a = -Double.pi / 2 + Double.pi * Double(i) / Double(n)
            let pt = CGPoint(x: c.x + side * r * CGFloat(cos(a)), y: c.y + r * CGFloat(sin(a)))
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        for i in 0...n {
            let a = Double.pi / 2 - Double.pi * Double(i) / Double(n)
            p.addLine(to: CGPoint(x: c.x + side * r * CGFloat(k * cos(a)), y: c.y + r * CGFloat(sin(a))))
        }
        p.closeSubpath()
        return p
    }
}

enum MoonPhase {
    /// 0 = new, 0.5 = full, from a reference new moon and the mean synodic month.
    static func fraction(at date: Date) -> Double {
        let reference = Date(timeIntervalSince1970: 947_182_440)
        let f = date.timeIntervalSince(reference) / (29.530588853 * 86_400)
        return f - floor(f)
    }
}

extension Palette {
    /// The niyyah's own light: the glowing orange of a lava lamp, the same at every hour.
    static let niyyah = Palette(
        skyTop: RGB(0x260D08), skyBottom: RGB(0x98431A), glow: RGB(0xFFB05A), accent: RGB(0xFF8024),
        hills: [RGB(0x5E2A17), RGB(0x451D10), RGB(0x2F140C), RGB(0x1D0C08)],
        haze: RGB(0x7F3B1C), stars: 0.1, dust: 0)
    /// The same city before an intention is set: asleep, only embers of warmth in the dark.
    static let asleep = Palette(
        skyTop: RGB(0x0B0708), skyBottom: RGB(0x2E1C19), glow: RGB(0x98522E), accent: RGB(0xFF8024),
        hills: [RGB(0x291A17), RGB(0x1D1210), RGB(0x150D0B), RGB(0x0E0807)],
        haze: RGB(0x35211B), stars: 0.5, dust: 0)
    static func niyyah(warmth: Double) -> Palette { asleep.mix(.niyyah, warmth) }
    static let lavaRim = Color(hex: 0xFFB347), lavaCore = Color(hex: 0xFF7216)

    /// The halo's colour: the accent leaning toward the low sky.
    var haloColor: Color { accent.mix(skyBottom, 0.35).color }
}
