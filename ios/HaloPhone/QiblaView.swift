import Adhan
import CoreLocation
import SwiftUI

/// Reads the compass heading.
@MainActor
final class Compass: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var heading: Double?
    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        manager.headingFilter = 1
    }

    func start() { if CLLocationManager.headingAvailable() { manager.startUpdatingHeading() } }
    func stop() { manager.stopUpdatingHeading() }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading h: CLHeading) {
        let value = h.trueHeading >= 0 ? h.trueHeading : h.magneticHeading
        Task { @MainActor in self.heading = value }
    }

    nonisolated func locationManagerShouldDisplayHeadingCalibration(_ manager: CLLocationManager) -> Bool { true }
}

/// The liquid's state between frames: where it leans, how hard, and the haptic pulse's rhythm.
/// It follows the compass on a spring, so the drop lags, overshoots a touch and settles.
@MainActor
final class QiblaFluid: ObservableObject {
    private(set) var angle = 0.0          // radians, 0 = straight up the screen
    private(set) var velocity = 0.0
    private(set) var closeness = 0.0      // 0 facing away, 1 facing the Kaaba
    private(set) var aligned = false
    private var last: Double?
    private var lastPulse = 0.0
    var feels = true

    func step(to t: Double, delta: Double?) {
        let dt = min(1.0 / 20, max(0, t - (last ?? t)))
        last = t
        guard let delta else { closeness += (0 - closeness) * min(1, dt * 3); return }
        let target = delta * .pi / 180
        var d = (target - angle).truncatingRemainder(dividingBy: 2 * .pi)
        if d > .pi { d -= 2 * .pi }
        if d < -.pi { d += 2 * .pi }
        velocity += (d * 38 - velocity * 9) * dt
        angle += velocity * dt
        let c = 1 - abs(delta) / 180
        closeness += (c - closeness) * min(1, dt * 6)

        guard feels else { return }
        if abs(delta) <= 3 {
            if !aligned { aligned = true; lastPulse = t; Haptics.signal(strong: true) }
            else if t - lastPulse > 1.6 { lastPulse = t; Haptics.qibla(0.55) }   // a slow heartbeat while you hold it
            return
        }
        if abs(delta) > 6 { aligned = false }
        // As Find My: pulses come quicker and land harder as you turn towards it.
        let k = pow(closeness, 2.2)
        let interval = 0.95 - 0.86 * k
        if t - lastPulse > interval { lastPulse = t; Haptics.qibla(closeness) }
    }
}

/// Qibla, as Find My finds an item: a drop of liquid light under the night sky that leans and
/// draws itself out towards the Kaaba, like ferrofluid to a magnet. Cool blue while you face
/// away, warming to amber as you turn, one rounded point when you face it. Pulses quicken and
/// strengthen as you get closer.
struct QiblaScreen: View {
    @EnvironmentObject var store: PhoneStore
    @StateObject private var compass = Compass()
    @StateObject private var fluid = QiblaFluid()
    @State private var visible = false
    /// Without a compass (the simulator, or a Mac): drag to turn.
    @State private var virtualHeading = 0.0
    @State private var dragFrom: Double?
    @AppStorage("qibla.style") private var style: Style = .liquid

    enum Style: String, CaseIterable, Identifiable {
        case liquid, glass
        var id: String { rawValue }
        var title: String { self == .liquid ? "Liquid" : "Liquid Glass" }
        var symbol: String { self == .liquid ? "drop.fill" : "drop" }
    }

    private static let kaaba = CLLocation(latitude: 21.4225, longitude: 39.8262)

    private var bearing: Double? {
        store.hasLocation ? Qibla(coordinates: Coordinates(latitude: store.latitude, longitude: store.longitude)).direction : nil
    }

    private var heading: Double { compass.heading ?? virtualHeading }

    private var delta: Double? {
        bearing.map { b in
            var d = (b - heading).truncatingRemainder(dividingBy: 360)
            if d > 180 { d -= 360 }
            if d < -180 { d += 360 }
            return d
        }
    }

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                Color.black
                TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !visible)) { tl in
                    let t = tl.date.timeIntervalSinceReferenceDate
                    let _ = fluid.step(to: t, delta: delta)
                    ZStack {
                        NightSky(t: t, heading: heading, warmth: fluid.closeness, centreY: 0.43)
                        let c = bearing == nil ? 0 : fluid.closeness
                        let frame = CGSize(width: g.size.width, height: g.size.width * 1.7)
                        let at = CGPoint(x: g.size.width / 2, y: g.size.height * 0.43)
                        if style == .glass {
                            // The sky seen through the glass: magnified about the drop, as a lens bends it.
                            NightSky(t: t, heading: heading, warmth: c, centreY: 0.43, lens: true)
                                .scaleEffect(2.1, anchor: UnitPoint(x: 0.5, y: 0.43))
                                .mask(FerroShape(t: t, angle: fluid.angle, closeness: c)
                                    .frame(width: frame.width, height: frame.height).position(at))
                            GlassDrop(t: t, angle: fluid.angle, closeness: c)
                                .frame(width: frame.width, height: frame.height)
                                .position(at)
                        } else {
                            FerroDrop(t: t, angle: fluid.angle, closeness: c)
                                .frame(width: frame.width, height: frame.height)
                                .position(at)
                        }
                    }
                }
                .ignoresSafeArea()

                header
                    .padding(.horizontal, 22)
                    .padding(.top, 14)
                readout
                    .padding(.horizontal, 22)
                    .padding(.bottom, 22)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 4)
                .onChanged { v in
                    guard compass.heading == nil else { return }
                    let from = dragFrom ?? virtualHeading
                    dragFrom = from
                    virtualHeading = (from - Double(v.translation.width) * 0.6).truncatingRemainder(dividingBy: 360)
                }
                .onEnded { _ in dragFrom = nil })
        }
        .onAppear {
            visible = true
            compass.start()
            demo()
        }
        .onDisappear { visible = false; compass.stop() }
    }

    /// As Find My: a small label and the place as the title.
    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text("QIBLA")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.6))
                Text("Makkah")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(.white)
            }
            .accessibilityElement(children: .combine)
            Spacer()
            Menu {
                Picker("Style", selection: Binding(get: { style }, set: { s in
                    Haptics.flip(); withAnimation(Motion.standard) { style = s }
                })) {
                    ForEach(Style.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                }
            } label: {
                Image(systemName: style.symbol)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(GlassSurface(shape: Circle(), interactive: true))
                    .contentTransition(.symbolEffect(.replace))
            }
            .accessibilityLabel("Qibla style")
        }
    }

    /// As Find My's distance and direction: the turn large, which way dimmer, then how far.
    private var readout: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let delta {
                let a = Int(abs(delta).rounded())
                let facing = abs(delta) <= 3
                if facing {
                    Text("Ahead")
                        .font(.system(size: 64, weight: .regular))
                        .foregroundStyle(.white)
                        .transition(.opacity)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text("\(a)°")
                            .font(.system(size: 76, weight: .regular))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .contentTransition(.numericText(value: Double(a)))
                        Text(delta > 0 ? "to your right" : "to your left")
                            .font(.system(size: 30, weight: .regular))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                    .transition(.opacity)
                }
                Text(facing ? "You're facing the Qibla · \(distance())" : "\(distance()) to the Kaaba")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
                if compass.heading == nil {
                    Text("No compass here. Drag to turn.")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.4))
                        .padding(.top, 2)
                }
            } else {
                Text("Set your city to find the Qibla.")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.white.opacity(0.7))
            }
        }
        .animation(Motion.standard, value: delta.map { abs($0) <= 3 })
        .accessibilityElement(children: .combine)
    }

    /// `-HaloQiblaTurn 40` starts that many degrees from the Qibla (for screenshots).
    private func demo() {
        let d = UserDefaults.standard
        if let s = d.string(forKey: "HaloQibla").flatMap(Style.init) { style = s }
        guard compass.heading == nil, let b = bearing else { return }
        virtualHeading = b - (d.object(forKey: "HaloQiblaTurn") != nil ? d.double(forKey: "HaloQiblaTurn") : 70)
    }

    private func distance() -> String {
        let m = CLLocation(latitude: store.latitude, longitude: store.longitude).distance(from: Self.kaaba)
        let f = MeasurementFormatter()
        f.unitOptions = .naturalScale
        f.numberFormatter.maximumFractionDigits = 0
        return f.string(from: Measurement(value: m / 1000, unit: UnitLength.kilometers))
    }
}

/// The colours the drop walks through: night blue facing away, violet, then the amber of a lamp.
enum QiblaColour {
    static func at(_ c: Double) -> (light: RGB, mid: RGB, deep: RGB, glow: RGB) {
        let stops: [(Double, RGB, RGB, RGB, RGB)] = [
            (0.0, RGB(0x9FC4FF), RGB(0x3D63E8), RGB(0x0A1240), RGB(0x4A7BFF)),
            (0.6, RGB(0xC9B5FF), RGB(0x7656E0), RGB(0x1A0F45), RGB(0x8F6BFF)),
            (0.85, RGB(0xFFC9B0), RGB(0xE0607A), RGB(0x3A0F28), RGB(0xFF7A8A)),
            (1.0, RGB(0xFFF1CC), RGB(0xFFA43D), RGB(0x5A1E05), RGB(0xFFB050)),
        ]
        let x = max(0, min(1, c))
        var i = 0
        while i < stops.count - 2 && x > stops[i + 1].0 { i += 1 }
        let a = stops[i], b = stops[i + 1]
        let f = (x - a.0) / (b.0 - a.0)
        let e = f * f * (3 - 2 * f)
        return (a.1.mix(b.1, e), a.2.mix(b.2, e), a.3.mix(b.3, e), a.4.mix(b.4, e))
    }

    struct RGB {
        let r, g, b: Double
        init(_ hex: UInt32) {
            r = Double((hex >> 16) & 0xFF) / 255; g = Double((hex >> 8) & 0xFF) / 255; b = Double(hex & 0xFF) / 255
        }
        init(r: Double, g: Double, b: Double) { self.r = r; self.g = g; self.b = b }
        func mix(_ o: RGB, _ t: Double) -> RGB { RGB(r: r + (o.r - r) * t, g: g + (o.g - g) * t, b: b + (o.b - b) * t) }
        var color: Color { Color(red: r, green: g, blue: b) }
    }
}

/// A sphere of liquid that answers the Kaaba like ferrofluid answers a magnet. Far off it's a
/// round drop with a slow inner tide; as you turn it leans, then draws out into one rounded point,
/// two smaller ones rising at its sides. Shaded as glass-smooth liquid: a deep core, a lit
/// face, a rim of light, one soft highlight. Gradients only.
struct FerroDrop: View {
    let t: Double
    let angle: Double
    let closeness: Double

    var body: some View {
        Canvas { ctx, size in
            let c = closeness
            let R = size.width * 0.24
            let k = pow(c, 1.6)
            // The whole drop leans a little towards the point.
            let lean = CGFloat(0.1 * k) * R
            let centre = CGPoint(x: size.width / 2 + sin(angle) * lean, y: size.height / 2 - cos(angle) * lean)
            let shape = outline(centre: centre, R: R, c: c)
            let col = QiblaColour.at(c)

            // The glow it casts, wide and then close.
            var glow = ctx
            glow.addFilter(.blur(radius: R * 0.55))
            glow.opacity = 0.35 + 0.35 * k
            glow.fill(shape, with: .color(col.glow.color))
            var near = ctx
            near.addFilter(.blur(radius: R * 0.14))
            near.opacity = 0.5
            near.fill(shape, with: .color(col.mid.color))

            // The body: deep at its far side, lit towards the top left.
            let lit = CGPoint(x: centre.x - R * 0.35, y: centre.y - R * 0.42)
            ctx.fill(shape, with: .radialGradient(
                Gradient(stops: [.init(color: col.light.color, location: 0),
                                 .init(color: col.mid.color, location: 0.38),
                                 .init(color: col.deep.color, location: 1)]),
                center: lit, startRadius: 0, endRadius: R * 2.1))

            // A slow tide of colour inside, turning, so the liquid never sits still.
            var tide = ctx
            tide.clip(to: shape)
            tide.addFilter(.blur(radius: R * 0.3))
            tide.blendMode = .plusLighter
            let ta = t * 0.35
            let tp = CGPoint(x: centre.x + cos(ta) * R * 0.35, y: centre.y + sin(ta * 1.3) * R * 0.3)
            tide.opacity = 0.35
            tide.fill(Path(ellipseIn: CGRect(x: tp.x - R * 0.6, y: tp.y - R * 0.45, width: R * 1.2, height: R * 0.9)),
                      with: .color(col.glow.color))

            // Light pooling in the point as it forms.
            if k > 0.02 {
                var tip = ctx
                tip.clip(to: shape)
                tip.addFilter(.blur(radius: R * 0.22))
                tip.blendMode = .plusLighter
                tip.opacity = k
                let tp = CGPoint(x: centre.x + sin(angle) * R * 1.05, y: centre.y - cos(angle) * R * 1.05)
                tip.fill(Path(ellipseIn: CGRect(x: tp.x - R * 0.45, y: tp.y - R * 0.45, width: R * 0.9, height: R * 0.9)),
                         with: .color(col.light.color))
            }

            // The rim: light caught at the edge, brightest where it faces the light.
            var rim = ctx
            rim.clip(to: shape)
            rim.addFilter(.blur(radius: 2.5))
            rim.stroke(shape, with: .linearGradient(
                Gradient(colors: [.white.opacity(0.75), col.light.color.opacity(0.2), col.glow.color.opacity(0.6)]),
                startPoint: CGPoint(x: centre.x - R, y: centre.y - R), endPoint: CGPoint(x: centre.x + R, y: centre.y + R)),
                lineWidth: 5)

            // One soft highlight, as on a bead of liquid.
            var spec = ctx
            spec.addFilter(.blur(radius: R * 0.07))
            let hw = R * 0.5, hh = R * 0.3
            spec.fill(Path(ellipseIn: CGRect(x: lit.x - hw / 2, y: lit.y - hh / 2, width: hw, height: hh)),
                      with: .radialGradient(Gradient(colors: [.white.opacity(0.85), .white.opacity(0)]),
                                            center: lit, startRadius: 0, endRadius: hw * 0.55))
        }
        .accessibilityHidden(true)
    }

    private func outline(centre: CGPoint, R: CGFloat, c: Double) -> Path {
        FerroShape(t: t, angle: angle, closeness: c).path(centre: centre, R: R)
    }
}

/// The drop's edge: a circle with a slow wobble, drawn out towards `angle` as `closeness` nears 1.
/// Fills its frame the way FerroDrop draws it, so the glass and the liquid share one outline.
struct FerroShape: Shape {
    let t: Double
    let angle: Double
    let closeness: Double

    func path(in rect: CGRect) -> Path {
        let R = rect.width * 0.24
        let k = pow(closeness, 1.6)
        let lean = CGFloat(0.1 * k) * R
        let centre = CGPoint(x: rect.midX + sin(angle) * lean, y: rect.midY - cos(angle) * lean)
        return path(centre: centre, R: R)
    }

    func path(centre: CGPoint, R: CGFloat) -> Path {
        let c = closeness
        let k = pow(c, 1.6)
        // Far off a broad lean; facing, a narrow rounded spike with concave flanks, as ferrofluid
        // stands up to a magnet, and smaller spikes rising either side of it.
        let sigma = 0.95 - 0.8 * pow(c, 2.5)
        let reach = 0.1 + 1.0 * k
        // The side spikes only stand up in the last few degrees, so turning in reads as one lean
        // becoming one point, and facing it brings the crown.
        func rise(_ a: Double, _ b: Double) -> Double { let x = min(1, max(0, (c - a) / (b - a))); return x * x * (3 - 2 * x) }
        let side = 0.3 * rise(0.93, 0.995)
        let outer = 0.15 * rise(0.965, 0.999)
        let calm = 1 - 0.92 * k
        var path = Path()
        let n = 540
        for i in 0...n {
            let th = Double(i) / Double(n) * 2 * .pi
            let rel = th - angle
            var r = 1.0
            var w = rel.truncatingRemainder(dividingBy: 2 * .pi)
            if w > .pi { w -= 2 * .pi }
            if w < -.pi { w += 2 * .pi }
            r += reach * exp(-w * w / (2 * sigma * sigma))
            r += side * (exp(-pow(w - 0.42, 2) / 0.018) + exp(-pow(w + 0.42, 2) / 0.018))
            r += outer * (exp(-pow(w - 0.8, 2) / 0.013) + exp(-pow(w + 0.8, 2) / 0.013))
            r += calm * (0.028 * sin(3 * th + t * 1.1) + 0.02 * sin(5 * th - t * 1.7) + 0.012 * sin(7 * th + t * 2.3))
            r *= 1 + 0.012 * sin(t * 2.4)
            let p = CGPoint(x: centre.x + CGFloat(sin(th) * r) * R, y: centre.y - CGFloat(cos(th) * r) * R)
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        path.closeSubpath()
        return path
    }
}

/// The same drop in Liquid Glass: clear, so the stars bend through it, with the colour living
/// only in its rim, the light pooling in its point and the glow it casts.
struct GlassDrop: View {
    let t: Double
    let angle: Double
    let closeness: Double
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let shape = FerroShape(t: t, angle: angle, closeness: closeness)
        let col = QiblaColour.at(closeness)
        let k = pow(closeness, 1.6)
        ZStack {
            // The glow it casts on the sky.
            shape.fill(col.glow.color).blur(radius: 46).opacity(0.28 + 0.3 * k)
            // The glass itself.
            glass(shape, tint: col.mid.color)
            // Colour gathering inside the point as it forms, and a faint core.
            shape.fill(RadialGradient(colors: [col.light.color.opacity(0.55 * k), .clear],
                                      center: UnitPoint(x: 0.5 + 0.3 * sin(angle), y: 0.5 - 0.3 * cos(angle)),
                                      startRadius: 0, endRadius: 90))
                .blendMode(.plusLighter)
            // The glass's thickness: light bending at its edge, darker just inside it.
            shape.stroke(.black.opacity(0.35), lineWidth: 18).blur(radius: 10).mask(shape)
            shape.stroke(.white.opacity(0.22), lineWidth: 4).blur(radius: 3).mask(shape)
            // A rim of coloured light, brightest towards the top left.
            shape.stroke(LinearGradient(colors: [.white.opacity(0.9), col.light.color.opacity(0.35), col.glow.color.opacity(0.8)],
                                        startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.2)
                .blur(radius: 0.4)
            shape.stroke(col.glow.color.opacity(0.5 + 0.4 * k), lineWidth: 6)
                .blur(radius: 8)
                .mask(shape)
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder private func glass(_ shape: FerroShape, tint: Color) -> some View {
        if reduceTransparency {
            shape.fill(Color.black.opacity(0.8))
        } else if #available(iOS 26.0, *) {
            Color.clear.glassEffect(Glass.clear.tint(tint.opacity(0.06 + 0.12 * closeness)), in: shape)
        } else {
            shape.fill(.ultraThinMaterial)
                .overlay(shape.fill(LinearGradient(colors: [.white.opacity(0.18), tint.opacity(0.1), .white.opacity(0.02)],
                                                   startPoint: .topLeading, endPoint: .bottomTrailing)))
        }
    }
}

/// The night sky behind it: still stars that turn as you turn, twinkling, and a low haze of the
/// drop's colour.
struct NightSky: View {
    let t: Double
    let heading: Double
    let warmth: Double
    var centreY: CGFloat = 0.43
    /// Seen through the glass: stars only, brighter, no haze.
    var lens = false

    var body: some View {
        Canvas { ctx, size in
            let col = QiblaColour.at(warmth)
            // A haze low in the sky, in the drop's colour.
            if !lens { ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                Gradient(stops: [.init(color: .black, location: 0),
                                 .init(color: col.deep.color.opacity(0.55), location: 0.75),
                                 .init(color: col.deep.color.opacity(0.9), location: 1)]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height))) }

            // The stars turn about the drop as the phone turns, so the sky stays put.
            let centre = CGPoint(x: size.width / 2, y: size.height * centreY)
            let spin = -heading * .pi / 180
            let span = hypot(size.width, size.height) * 0.62
            for i in 0..<220 {
                let a = hash(i, 1) * 2 * .pi + spin
                let d = sqrt(hash(i, 2)) * span
                let p = CGPoint(x: centre.x + CGFloat(cos(a) * d), y: centre.y + CGFloat(sin(a) * d))
                guard p.x > -4, p.x < size.width + 4, p.y > -4, p.y < size.height + 4 else { continue }
                let big = hash(i, 3)
                let s = 0.6 + 1.6 * pow(big, 6)
                let twinkle = 0.55 + 0.45 * sin(t * (0.6 + 1.8 * hash(i, 4)) + hash(i, 5) * 6.3)
                let o = min(1, (0.15 + 0.7 * pow(big, 2)) * twinkle * (lens ? 1.6 : 1))
                let rect = CGRect(x: p.x - s / 2, y: p.y - s / 2, width: s, height: s)
                if s > 1.6 {
                    var g = ctx
                    g.addFilter(.blur(radius: 2))
                    g.opacity = o * 0.6
                    g.fill(Path(ellipseIn: rect.insetBy(dx: -1.5, dy: -1.5)), with: .color(.white))
                }
                ctx.opacity = o
                ctx.fill(Path(ellipseIn: rect), with: .color(Color(white: 1, opacity: 1)))
                ctx.opacity = 1
            }
        }
        .accessibilityHidden(true)
    }

    private func hash(_ i: Int, _ salt: Int) -> Double {
        var x = UInt64(truncatingIfNeeded: i &* 73856093 ^ salt &* 19349663) &+ 0x9E3779B97F4A7C15
        x = (x ^ (x >> 30)) &* 0xBF58476D1CE4E5B9
        x = (x ^ (x >> 27)) &* 0x94D049BB133111EB
        x ^= x >> 31
        return Double(x % 100_000) / 100_000
    }
}
