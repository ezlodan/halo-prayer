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
        velocity += (d * 36 - velocity * 11.5) * dt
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

/// Qibla, as Find My finds an item: a drop of clear glass among the stars, drawn out to a point
/// towards the Kaaba, trailing a little as you turn. Its point warms from blue to amber, and pulses
/// quicken and strengthen, as you come to face it.
struct QiblaScreen: View {
    @EnvironmentObject var store: PhoneStore
    @StateObject private var compass = Compass()
    @StateObject private var fluid = QiblaFluid()
    @State private var visible = false
    /// Without a compass (the simulator, or a Mac): drag to turn.
    @State private var virtualHeading = 0.0
    @State private var dragFrom: Double?
    @State private var dropArea: CGRect = .zero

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
        let palette = store.steadyPalette
        GeometryReader { g in
            ZStack {
                // The stars, and the drop: a lens in them, bending what's behind.
                TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !visible)) { tl in
                    let t = tl.date.timeIntervalSinceReferenceDate
                    let _ = fluid.step(to: t, delta: delta)
                    let c = bearing == nil ? 0 : fluid.closeness
                    let drop = QiblaDrop(area: dropArea, angle: fluid.angle, closeness: c)
                    StarSky(palette: palette, t: t, heading: heading)
                        .layerEffect(ShaderLibrary.qiblaLens(
                            .float2(drop.centre), .float(drop.R), .float(fluid.angle), .float(drop.tip), .float(drop.reach),
                            .float(max(-0.22, min(0.22, -fluid.velocity * 0.09))), .float(t.truncatingRemainder(dividingBy: 3600)),
                            .float(c), .color(QiblaColour.at(c))),
                            maxSampleOffset: CGSize(width: 120, height: 120), isEnabled: dropArea.width > 0)
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)

                VStack(spacing: 0) {
                    header
                        .padding(.horizontal, 20)
                        .padding(.top, 14)
                    // The drop's place, centred in the space between the title and the readout.
                    Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    // Where the drop sits on screen, for the lens drawn in the sky behind.
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { dropArea = $0 }
                    readout
                        .padding(.horizontal, 20)
                        .padding(.bottom, 24)
                }
            }
            .frame(width: g.size.width, height: g.size.height)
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
                    .font(.fit(12, .semibold))
                    .foregroundStyle(.white.opacity(0.6))
                Text("Makkah")
                    .font(.fit(30, .bold))
                    .foregroundStyle(.white)
            }
            .accessibilityElement(children: .combine)
            Spacer()
        }
    }

    /// As Find My's distance and direction: the turn large, which way dimmer, then how far.
    private var readout: some View {
        VStack(alignment: .center, spacing: 4) {
            if let delta {
                let a = Int(abs(delta).rounded())
                let facing = abs(delta) <= 3
                // Two lines either way, so the drop above never shifts as the words change.
                VStack(spacing: 0) {
                    Text(facing ? "Ahead" : "\(a)°")
                        .font(.system(size: 76, weight: .regular, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .contentTransition(.numericText(value: facing ? 0 : Double(a)))
                    Text(facing ? "facing the Qibla" : delta > 0 ? "to your right" : "to your left")
                        .font(.fit(22, .regular))
                        .foregroundStyle(.white.opacity(0.6))
                        .contentTransition(.opacity)
                }
                Text("\(distance()) to the Kaaba")
                    .font(.fit(15, .medium))
                    .foregroundStyle(.white.opacity(0.6))
                    .padding(.top, 6)
                if compass.heading == nil {
                    Text("No compass here. Drag to turn.")
                        .font(.fit(12, .medium))
                        .foregroundStyle(.white.opacity(0.6))
                        .padding(.top, 2)
                }
            } else {
                Text("Set your city to find the Qibla.")
                    .font(.fit(17, .medium))
                    .foregroundStyle(.white.opacity(0.7))
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .animation(Motion.standard, value: delta.map { abs($0) <= 3 })
        .accessibilityElement(children: .combine)
    }

    /// `-HaloQiblaTurn 40` starts that many degrees from the Qibla (for screenshots).
    private func demo() {
        let d = UserDefaults.standard
        sweep(d.double(forKey: "HaloQiblaSweep"))
        guard compass.heading == nil, let b = bearing else { return }
        virtualHeading = b - (d.object(forKey: "HaloQiblaTurn") != nil ? d.double(forKey: "HaloQiblaTurn") : 70)
    }

    /// `-HaloQiblaSweep 120` turns that many degrees towards the Qibla over 4 s (for recording the motion).
    private func sweep(_ by: Double) {
        guard by > 0 else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            for _ in 0..<240 {
                virtualHeading += by / 240
                try? await Task.sleep(nanoseconds: 16_666_667)
            }
        }
    }

    private func distance() -> String {
        let m = CLLocation(latitude: store.latitude, longitude: store.longitude).distance(from: Self.kaaba)
        let f = MeasurementFormatter()
        f.unitOptions = .naturalScale
        f.numberFormatter.maximumFractionDigits = 0
        return f.string(from: Measurement(value: m / 1000, unit: UnitLength.kilometers))
    }
}

/// The light in the drop's point: night blue facing away, violet, then the amber of a lamp.
enum QiblaColour {
    static func at(_ c: Double) -> Color {
        let stops: [(Double, RGB)] = [(0, RGB(0x6E9BFF)), (0.6, RGB(0xA487FF)), (0.85, RGB(0xFF9A8E)), (1, RGB(0xFFB65C))]
        let x = max(0, min(1, c))
        var i = 0
        while i < stops.count - 2 && x > stops[i + 1].0 { i += 1 }
        let f = (x - stops[i].0) / (stops[i + 1].0 - stops[i].0)
        return stops[i].1.mix(stops[i + 1].1, f * f * (3 - 2 * f)).color
    }
}

/// The drop's measures. It always points: short and full while you face away, drawn out long and
/// fine as you turn to the Kaaba. Its whole length stays balanced in the middle of the screen.
struct QiblaDrop {
    let centre: CGPoint
    let R, tip, reach: CGFloat

    init(area: CGRect, angle: Double, closeness c: Double) {
        let pull = CGFloat(pow(c, 1.8))
        R = min(area.width, area.height) * (0.215 - 0.02 * pull)
        tip = R * (0.24 - 0.06 * pull)
        reach = R * (1.28 + 0.72 * pull)
        let back = (reach + tip - R) / 2
        centre = CGPoint(x: area.midX - sin(angle) * back, y: area.midY + cos(angle) * back)
    }
}
