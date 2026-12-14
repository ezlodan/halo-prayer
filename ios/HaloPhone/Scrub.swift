import SwiftUI

/// Holding the sun, by touch: drag along the scene and the sun follows, snapping to the day's
/// markers within ≈16 minutes, ticking each half hour, clicking at the horizon. Holding a card
/// pins the sun to its time. Let go and it glides home to now. The Mac's ScrubModel, for a
/// finger instead of a pointer.
@MainActor
final class ScrubModel: ObservableObject {
    /// nil means "now".
    @Published private(set) var time: Date?
    @Published private(set) var snapped: Marker?
    @Published private(set) var isActive = false

    private var target: Date?
    private var velocity = 0.0
    private var lastStep: TimeInterval?
    private var timer: Timer?
    private var lastHalfHour: Int?
    private var lastAbove: Bool?
    private weak var store: PhoneStore?

    /// A finger at `x` across a scene `width` wide.
    func drag(x: CGFloat, width: CGFloat, store: PhoneStore) {
        guard let d = store.today, width > 0 else { return }
        self.store = store
        if !isActive {
            withAnimation(Motion.quick) { isActive = true }
            Haptics.grab()
        }
        let noon = d[.dhuhr]
        var f = min(0.999, max(0.001, Double(x / width)))
        var best = 0.011, snap: Marker?
        for m in Marker.all {
            guard let t = d.time(m) else { continue }
            let mf = SunPath.fraction(t, noon: noon)
            if abs(mf - f) < best { best = abs(mf - f); snap = m; f = mf }
        }
        if snap != snapped {
            if snap != nil { Haptics.snap() }
            withAnimation(Motion.quick) { snapped = snap }
        }
        target = SunPath.date(fraction: f, noon: noon)
        run()
    }

    /// Holding a card sends the sun to its moment.
    func pin(_ m: Marker, store: PhoneStore) {
        guard let d = store.today, let t = d.time(m) else { return }
        self.store = store
        let noon = d[.dhuhr]
        target = SunPath.date(fraction: SunPath.fraction(t, noon: noon), noon: noon)
        if !isActive { withAnimation(Motion.quick) { isActive = true } }
        if snapped != m { Haptics.snap(); withAnimation(Motion.quick) { snapped = m } }
        run()
    }

    func release() {
        target = nil
        withAnimation(Motion.quick) { snapped = nil }
        run()
    }

    private func run() {
        guard timer == nil else { return }
        lastStep = nil
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.step() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// One step of a critically damped glide: it gathers speed, slows into place, never overshoots.
    private func step() {
        guard let store, let d = store.today else { stop(); return }
        let now = ProcessInfo.processInfo.systemUptime
        let dt = min(0.05, max(0.001, now - (lastStep ?? now - 1.0 / 60)))
        lastStep = now
        let home = target == nil
        let goal = target ?? store.now
        let from = time ?? store.now
        let over = home ? 0.2 : (snapped != nil ? 0.04 : 0.06)
        let w = 2 / over, decay = exp(-w * dt)
        let gap = from.timeIntervalSince(goal), push = (velocity + w * gap) * dt
        velocity = (velocity - w * push) * decay
        let next = goal.addingTimeInterval((gap + push) * decay)

        if home && abs(next.timeIntervalSince(store.now)) < 120 {
            time = nil
            withAnimation(Motion.quick) { isActive = false }
            stop()
            return
        }
        // Ticks each half hour; a click and an echo at the horizon.
        let noon = d[.dhuhr]
        let half = Int(SunPath.fraction(next, noon: noon) * 48)
        if !home, snapped == nil, let last = lastHalfHour, last != half { Haptics.tick() }
        lastHalfHour = half
        let above = next >= d[.sunrise] && next < d[.maghrib]
        if !home, let la = lastAbove, la != above { Haptics.horizon() }
        lastAbove = above
        time = next
    }

    private func stop() {
        timer?.invalidate(); timer = nil
        velocity = 0
        lastHalfHour = nil; lastAbove = nil
    }
}
