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

/// Qibla as a halo: a faint ring with one bead of light for the Kaaba. Turn until the bead
/// reaches the top; ticks come closer as you near it, and when you face it the whole ring
/// lights, like the notch's halo.
struct QiblaCard: View {
    @EnvironmentObject var store: PhoneStore
    @StateObject private var compass = Compass()
    @State private var lastStep: Int?
    @State private var aligned = false

    private static let kaaba = CLLocation(latitude: 21.4225, longitude: 39.8262)

    var body: some View {
        let accent = store.steadyPalette.accentColor
        let halo = store.steadyPalette.haloColor
        let bearing = store.hasLocation
            ? Qibla(coordinates: Coordinates(latitude: store.latitude, longitude: store.longitude)).direction : nil
        let heading = compass.heading
        let delta = bearing.map { b -> Double in
            var d = (b - (heading ?? 0)).truncatingRemainder(dividingBy: 360)
            if d > 180 { d -= 360 }
            if d < -180 { d += 360 }
            return d
        }

        VStack(spacing: 0) {
            SectionTitle(symbol: "location.north.line.fill", title: "Qibla",
                         trailing: bearing.map { "\(Int($0.rounded()))° from north" }, accent: accent)
            if let delta {
                dial(delta: delta, heading: heading ?? 0, accent: accent, halo: halo)
                    .padding(.top, 18)
                VStack(spacing: 4) {
                    Text(heading == nil ? "Hold your iPhone flat"
                         : aligned || abs(delta) < 1 ? "Facing the Qibla"
                         : "Turn \(delta > 0 ? "right" : "left") \(Int(abs(delta).rounded()))°")
                        .font(HaloType.title)
                        .foregroundStyle(.white)
                        .contentTransition(.numericText(value: delta))
                        .animation(Motion.quick, value: Int(delta))
                    Text(heading == nil ? "The compass needs a real iPhone." : "Makkah · \(distance())")
                        .font(HaloType.body)
                        .foregroundStyle(.white.opacity(0.6))
                }
                .padding(.top, 14)
                .onChange(of: Int(delta.rounded())) { _, d in if heading != nil { feel(Double(d)) } }
            } else {
                Text("Set your city to find the Qibla.")
                    .font(HaloType.body)
                    .foregroundStyle(.white.opacity(0.6))
                    .padding(.vertical, 30)
            }
        }
        .padding(16)
        .card()
        .onAppear { compass.start() }
        .onDisappear { compass.stop() }
    }

    private func dial(delta: Double, heading: Double, accent: Color, halo: Color) -> some View {
        let r: CGFloat = 84
        return ZStack {
            // The compass card turns with the phone; north is marked.
            ZStack {
                ForEach(0..<72) { i in
                    Capsule().fill(.white.opacity(i % 18 == 0 ? 0.55 : i % 6 == 0 ? 0.28 : 0.1))
                        .frame(width: 1, height: i % 6 == 0 ? 7 : 4)
                        .offset(y: -r - 12)
                        .rotationEffect(.degrees(Double(i) * 5))
                }
                Text("N").font(.system(size: 9.5, weight: .bold, design: .rounded)).foregroundStyle(.white.opacity(0.6))
                    .offset(y: -r - 26)
            }
            .rotationEffect(.degrees(-heading))
            .animation(Motion.quick, value: heading)

            // The halo: a faint ring, lit whole when you face the Kaaba.
            Circle().stroke(.white.opacity(0.14), lineWidth: 1.5).frame(width: r * 2, height: r * 2)
            Circle().stroke(accent, lineWidth: 1.5).frame(width: r * 2, height: r * 2)
                .shadow(color: halo.opacity(0.95), radius: 2.5)
                .shadow(color: halo.opacity(0.6), radius: 9)
                .opacity(aligned ? 1 : 0)

            // Where the phone points.
            Capsule().fill(.white.opacity(0.9)).frame(width: 1.5, height: 12).offset(y: -r)

            // The Kaaba's bead, riding the ring.
            Circle().fill(Color(hex: 0xFFF8E7)).frame(width: 11, height: 11)
                .shadow(color: .white.opacity(0.85), radius: 2)
                .shadow(color: halo.opacity(0.9), radius: 8)
                .offset(y: -r)
                .rotationEffect(.degrees(delta))
                .animation(Motion.quick, value: delta)
        }
        .frame(width: r * 2 + 64, height: r * 2 + 64)
        .animation(Motion.slow, value: aligned)
        .accessibilityHidden(true)
    }

    /// Ticks every 10° within 45°, every 5° within 15°, and the Halo signal on arrival.
    private func feel(_ d: Double) {
        let a = abs(d)
        if a <= 3 {
            if !aligned { aligned = true; Haptics.confirm() }
            return
        }
        if a > 6 { aligned = false }
        guard a < 45 else { lastStep = nil; return }
        let step = a < 15 ? Int(a / 5) : 10 + Int(a / 10)
        if step != lastStep { lastStep = step; Haptics.tick() }
    }

    private func distance() -> String {
        let m = CLLocation(latitude: store.latitude, longitude: store.longitude).distance(from: Self.kaaba)
        let f = MeasurementFormatter()
        f.unitOptions = .naturalScale
        f.numberFormatter.maximumFractionDigits = 0
        return f.string(from: Measurement(value: m / 1000, unit: UnitLength.kilometers))
    }
}
