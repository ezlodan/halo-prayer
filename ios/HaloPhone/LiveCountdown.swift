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

    private static func show(_ state: HaloActivityAttributes.ContentState) {
        let content = ActivityContent(state: state, staleDate: state.end)
        if let current = Activity<HaloActivityAttributes>.activities.first {
            for extra in Activity<HaloActivityAttributes>.activities.dropFirst() {
                Task { await extra.end(nil, dismissalPolicy: .immediate) }
            }
            guard current.content.state != state else { return }
            Task { await current.update(content) }
        } else {
            _ = try? Activity.request(attributes: HaloActivityAttributes(), content: content)
        }
    }

    static func endAll() {
        for a in Activity<HaloActivityAttributes>.activities {
            Task { await a.end(nil, dismissalPolicy: .immediate) }
        }
    }
}
