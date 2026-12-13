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

    func start() { manager.startUpdatingHeading() }
    func stop() { manager.stopUpdatingHeading() }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading h: CLHeading) {
        let value = h.trueHeading >= 0 ? h.trueHeading : h.magneticHeading
        Task { @MainActor in self.heading = value }
    }

    nonisolated func locationManagerShouldDisplayHeadingCalibration(_ manager: CLLocationManager) -> Bool { true }
}

/// A thin halo with one glowing dot for the Kaaba. Turn until the dot reaches the top: the
/// haptic ticks come closer together as you near it, and one firm tap says you're facing it.
struct QiblaView: View {
    @EnvironmentObject var store: PhoneStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var compass = Compass()
    @State private var lastStep: Int?
    @State private var aligned = false

    private static let kaaba = CLLocation(latitude: 21.4225, longitude: 39.8262)

    var body: some View {
        let accent = store.palette.accentColor
        let settings = HaloSettings.load(from: store.defaults)
        let bearing = settings.map { Qibla(coordinates: Coordinates(latitude: $0.latitude, longitude: $0.longitude)).direction }
        let heading = compass.heading ?? 0
        // Where the Kaaba is relative to where the phone points, −180…180.
        let delta = bearing.map { b -> Double in
            var d = (b - heading).truncatingRemainder(dividingBy: 360)
            if d > 180 { d -= 360 }
            if d < -180 { d += 360 }
            return d
        }

        ZStack {
            SkyScene(palette: store.palette, schedule: store.today, now: store.now, city: store.city,
                     waterfront: store.waterfront, showsSun: false)
                .overlay(Color.black.opacity(0.35))
                .ignoresSafeArea()

            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                            .frame(width: 40, height: 40).glass(Circle(), interactive: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                }
                .padding(.horizontal, 18).padding(.top, 8)

                Text("Qibla").font(.system(size: 34, weight: .bold, design: .rounded)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 18)

                Spacer()
                if let delta {
                    dial(delta: delta, heading: heading, accent: accent)
                    VStack(spacing: 6) {
                        Text(aligned ? "Facing the Qibla" : abs(delta) < 1 ? "Facing the Qibla"
                             : "Turn \(delta > 0 ? "right" : "left") \(Int(abs(delta).rounded()))°")
                            .font(.system(size: 24, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                            .contentTransition(.numericText(value: delta))
                            .animation(Motion.quick, value: Int(delta))
                        if let s = settings {
                            Text("Makkah · \(distance(from: s)) · \(Int(bearing!.rounded()))° from north").modifier(Quiet(size: 13))
                        }
                        if compass.heading == nil {
                            Text("The compass needs a real iPhone").modifier(Quiet(size: 12)).padding(.top, 4)
                        }
                    }
                    .padding(.top, 36)
                    .onChange(of: Int(delta.rounded())) { _, d in feel(Double(d)) }
                } else {
                    Text("Set your city to find the Qibla").modifier(Quiet(size: 15))
                }
                Spacer()
                Spacer()
            }
        }
        .onAppear { compass.start() }
        .onDisappear { compass.stop() }
        .preferredColorScheme(.dark)
    }

    private func dial(delta: Double, heading: Double, accent: Color) -> some View {
        let r: CGFloat = 130
        return ZStack {
            // The compass card turns with the phone; north is marked.
            ZStack {
                ForEach(0..<72) { i in
                    Capsule().fill(.white.opacity(i % 18 == 0 ? 0.6 : i % 6 == 0 ? 0.3 : 0.12))
                        .frame(width: 1, height: i % 6 == 0 ? 9 : 5)
                        .offset(y: -r - 14)
                        .rotationEffect(.degrees(Double(i) * 5))
                }
                Text("N").font(.system(size: 11, weight: .bold, design: .rounded)).foregroundStyle(.white.opacity(0.7))
                    .offset(y: -r - 32)
            }
            .rotationEffect(.degrees(-heading))
            .animation(.easeOut(duration: 0.25), value: heading)

            Circle().stroke(.white.opacity(aligned ? 0 : 0.18), lineWidth: 1.5).frame(width: r * 2, height: r * 2)
            Circle().stroke(accent.opacity(aligned ? 0.9 : 0), lineWidth: 2).frame(width: r * 2, height: r * 2)
                .shadow(color: accent, radius: aligned ? 14 : 0)

            // Fixed marker: where the phone points.
            Capsule().fill(.white).frame(width: 2, height: 16).offset(y: -r)

            // The Kaaba's dot, riding the ring.
            Circle().fill(aligned ? .white : accent).frame(width: 16, height: 16)
                .shadow(color: accent, radius: 10)
                .offset(y: -r)
                .rotationEffect(.degrees(delta))
                .animation(.easeOut(duration: 0.25), value: delta)

            Image(systemName: "location.north.fill")
                .font(.system(size: 30, weight: .ultraLight))
                .foregroundStyle(.white.opacity(0.85))
                .rotationEffect(.degrees(delta))
                .animation(.easeOut(duration: 0.25), value: delta)
        }
        .frame(width: r * 2 + 80, height: r * 2 + 80)
        .animation(Motion.standard, value: aligned)
        .accessibilityHidden(true)
    }

    /// Ticks every 10° within 45°, every 5° within 15°, and one firm tap on arrival.
    private func feel(_ d: Double) {
        let a = abs(d)
        if a <= 3 {
            if !aligned { aligned = true; Haptics.confirm() }
            return
        }
        if a > 6 { aligned = false }
        guard a < 45 else { lastStep = nil; return }
        let step = a < 15 ? Int(a / 5) : 10 + Int(a / 10)
        if step != lastStep { lastStep = step; Haptics.detent() }
    }

    private func distance(from s: HaloSettings) -> String {
        let m = CLLocation(latitude: s.latitude, longitude: s.longitude).distance(from: Self.kaaba)
        let f = MeasurementFormatter()
        f.unitOptions = .naturalScale
        f.numberFormatter.maximumFractionDigits = 0
        return f.string(from: Measurement(value: m / 1000, unit: UnitLength.kilometers))
    }
}
