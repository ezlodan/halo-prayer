import ActivityKit
import Foundation

/// Keeps one Live Activity: the current prayer's time, drawn around the Dynamic Island in the
/// island style chosen in the app, with a running niyyah alongside. Refreshed whenever Halo is
/// open and a window turns; it goes stale if Halo isn't opened again before the window ends.
@MainActor
enum NextPrayerActivity {
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "liveCountdown") as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: "liveCountdown")
            if !newValue { endAll() }
        }
    }

    private static var niyyah: NiyyahSession?
    private weak static var lastStore: PhoneStore?

    static func niyyahChanged(_ session: NiyyahSession?) {
        niyyah = session
        if let store = lastStore { refresh(store) }
    }

    static func refresh(_ store: PhoneStore) {
        lastStore = store
        guard enabled, ActivityAuthorizationInfo().areActivitiesEnabled, let window = store.window(at: Date()) else { return }
        let palette = store.palette(at: Date())
        let a = palette.accent, h = palette.accent.mix(palette.skyBottom, 0.35)
        let n = niyyah.flatMap { $0.end > Date() ? $0 : nil }
        let state = HaloActivityAttributes.ContentState(
            title: window.title, symbol: window.kind.symbol, start: window.start, end: window.end, waiting: window.isWaiting,
            style: store.islandStyle.rawValue, r: a.r, g: a.g, b: a.b, hr: h.r, hg: h.g, hb: h.b,
            niyyahText: n?.text, niyyahStart: n?.start, niyyahEnd: n?.end)
        show(state)
    }

    /// The ones on screen. One that has ended stays in the system's list for a while.
    private static var live: [Activity<HaloActivityAttributes>] {
        Activity<HaloActivityAttributes>.activities.filter { $0.activityState == .active || $0.activityState == .stale }
    }
    private static var sending: Task<Void, Never>?
    private static var latest: HaloActivityAttributes.ContentState?

    /// Sends one state at a time and always ends on the newest. Two updates at once may land in
    /// either order, and leave the island showing the older.
    private static func show(_ state: HaloActivityAttributes.ContentState) {
        guard latest != state || live.isEmpty else { return }
        latest = state
        guard sending == nil else { return }
        sending = Task {
            var sent: HaloActivityAttributes.ContentState?
            while let next = latest, next != sent {
                sent = next
                let content = ActivityContent(state: next, staleDate: next.end)
                let live = live
                for extra in live.dropFirst() { await extra.end(nil, dismissalPolicy: .immediate) }
                if let current = live.first {
                    if current.content.state != next { await current.update(content) }
                } else {
                    _ = try? Activity.request(attributes: HaloActivityAttributes(), content: content)
                }
            }
            sending = nil
        }
    }

    static func endAll() {
        latest = nil
        for a in Activity<HaloActivityAttributes>.activities {
            Task { await a.end(nil, dismissalPolicy: .immediate) }
        }
    }
}
