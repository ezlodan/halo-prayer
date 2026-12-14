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
        manager.headingFilter = kCLHeadingFilterNone      // the dial needs every degree as it passes
    }

    func start() { if CLLocationManager.headingAvailable() { manager.startUpdatingHeading() } }
    func stop() { manager.stopUpdatingHeading() }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading h: CLHeading) {
        let value = h.trueHeading >= 0 ? h.trueHeading : h.magneticHeading
        Task { @MainActor in self.heading = value }
    }

    nonisolated func locationManagerShouldDisplayHeadingCalibration(_ manager: CLLocationManager) -> Bool { true }
}

/// The Qibla's feel: a vault's dial. Every few degrees turned is a click under the thumb, closer
/// together and a little firmer as you near; landing on the true bearing, the bolt drops home. Then
/// nothing, until you turn away and it lets go. It answers to where you are, never to the clock.
struct QiblaDial {
    enum Event: Equatable { case click(nearness: Double), lock, release }

    private(set) var locked = false
    /// The mark last clicked past, in degrees from the Qibla.
    private var mark: Double?
    private var lastClick = -1.0

    static let lockWithin = 2.0, holdWithin = 4.0

    /// Degrees between marks: coarse far off, fine close to.
    static func spacing(_ off: Double) -> Double { off <= 10 ? 1 : off <= 30 ? 2 : 5 }

    mutating func turn(to delta: Double, at t: Double) -> Event? {
        let off = abs(delta)
        if locked {
            guard off > Self.holdWithin else { return nil }
            locked = false
            (mark, lastClick) = (delta.rounded(), t)
            return .release
        }
        if off <= Self.lockWithin { locked = true; return .lock }
        let step = Self.spacing(off), here = (delta / step).rounded() * step
        guard let from = mark else { mark = here; return nil }
        // A mark is passed only once it's well behind, so a trembling hand doesn't rattle one.
        var moved = abs(delta - from).truncatingRemainder(dividingBy: 360)
        if moved > 180 { moved = 360 - moved }
        guard here != from, moved >= step * 0.7 else { return nil }
        mark = here
        // The last mark before the bolt stays quiet, so the clunk lands clean.
        guard abs(here) > Self.lockWithin else { return nil }
        guard t - lastClick >= 0.03 else { return nil }      // a fast spin ticks, it doesn't buzz
        lastClick = t
        return .click(nearness: 1 - min(off, 90) / 90)
    }
}

/// The liquid's state between frames: where it leans and how hard. It follows the compass on a
/// spring, so the drop lags, overshoots a touch and settles.
@MainActor
final class QiblaFluid: ObservableObject {
    private(set) var angle = 0.0          // radians, 0 = straight up the screen
    private(set) var velocity = 0.0
    private(set) var closeness = 0.0      // 0 facing away, 1 facing the Kaaba
    /// The dial has seated on the Qibla.
    @Published private(set) var locked = false
    private var dial = QiblaDial()
    private var lockedAt = -10.0
    private var last: Double?

    /// The heading moved: feel what the dial does.
    func turn(to delta: Double) {
        let t = Date().timeIntervalSinceReferenceDate
        guard let event = dial.turn(to: delta, at: t) else { return }
        switch event {
        case .click(let nearness): Haptics.dialClick(nearness)
        case .lock: lockedAt = t; Haptics.dialLock()
        case .release: Haptics.dialRelease()
        }
        if locked != dial.locked { locked = dial.locked }
    }

    /// As the dial seats, the drop gives with it: a small swell that dies away.
    func settle(at t: Double) -> Double {
        let s = t - lockedAt
        return s < 0 || s > 1 ? 0 : 0.11 * exp(-7 * s) * sin(22 * s)
    }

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
    }
}

/// Qibla, as Find My finds an item: a drop of clear glass among the stars, round while you face
/// away, growing softly towards the Kaaba as you turn to it. That side warms from blue to amber, and the
/// turn clicks like a vault's dial until it drops into place.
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
                    let drop = QiblaDrop(area: dropArea, angle: fluid.angle, closeness: c, settle: fluid.settle(at: t))
                    StarSky(palette: palette, t: t, heading: heading)
                        .layerEffect(ShaderLibrary.qiblaLens(
                            .float2(drop.centre), .float(drop.R), .float(fluid.angle), .float(drop.grow),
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
        .onChange(of: delta) { _, d in if visible, let d { fluid.turn(to: d) } }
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
                let facing = fluid.locked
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
        .animation(Motion.standard, value: fluid.locked)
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

/// The drop's measures. Facing away it's a circle; turning to the Kaaba, it grows that way little
/// by little, and gives up a touch of its size to do it. It stays balanced in the middle.
struct QiblaDrop {
    let centre: CGPoint
    let R, grow: CGFloat

    init(area: CGRect, angle: Double, closeness c: Double, settle: Double) {
        let x = min(1, max(0, (c - 0.3) / 0.7))
        grow = CGFloat(0.58 * pow(x * x * (3 - 2 * x), 1.35) + settle)
        R = min(area.width, area.height) * (0.235 - 0.05 * grow)
        let back = R * grow / 2
        centre = CGPoint(x: area.midX - sin(angle) * back, y: area.midY + cos(angle) * back)
    }
}
