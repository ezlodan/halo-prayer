import ActivityKit
import Foundation

/// Keeps one Live Activity: a Niyyah while one runs, otherwise the next prayer. Refreshed
/// whenever the app is opened and the schedule changes; it goes stale (and says the prayer has
/// come in) if the app isn't opened again before then.
@MainActor
enum NextPrayerActivity {
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "liveCountdown") as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: "liveCountdown")
            if !newValue { endAll() }
        }
    }

    private static var niyyahRunning = false
    private weak static var lastStore: PhoneStore?

    static func refresh(_ store: PhoneStore) {
        lastStore = store
        guard enabled, !niyyahRunning, ActivityAuthorizationInfo().areActivitiesEnabled,
              let next = store.nextPrayer, let today = store.today else { return }
        let window = today.window(at: Date())
        let accent = Palette.at(next.time.addingTimeInterval(-60), schedule: today).accent
        let state = HaloActivityAttributes.ContentState(
            kind: .prayer, title: next.kind.title, symbol: next.kind.symbol,
            start: window.start, end: next.time, r: accent.r, g: accent.g, b: accent.b)
        show(state)
    }

    static func showNiyyah(_ s: NiyyahModel.Session) {
        guard enabled, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        niyyahRunning = true
        let accent = lastStore?.palette.accent ?? Palette.isha.accent
        show(.init(kind: .niyyah, title: s.intention, symbol: "hourglass", start: s.start, end: s.end,
                   r: accent.r, g: accent.g, b: accent.b))
    }

    static func endNiyyah() {
        niyyahRunning = false
        if let store = lastStore { refresh(store) } else { endAll() }
    }

    private static func show(_ state: HaloActivityAttributes.ContentState) {
        let content = ActivityContent(state: state, staleDate: state.end)
        if let current = Activity<HaloActivityAttributes>.activities.first {
            guard current.content.state != state else { return }
            Task { await current.update(content) }
            for extra in Activity<HaloActivityAttributes>.activities.dropFirst() {
                Task { await extra.end(nil, dismissalPolicy: .immediate) }
            }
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
