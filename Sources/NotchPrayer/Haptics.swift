import AppKit

/// Trackpad haptics. Felt while a finger is on a Force Touch trackpad.
@MainActor
enum Haptics {
    private static var last: TimeInterval = 0

    private static func play(_ pattern: NSHapticFeedbackManager.FeedbackPattern, minGap: TimeInterval = 0.025) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - last >= minGap else { return }
        last = now
        NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
    }

    /// Light texture while scrubbing, once per hour of the day crossed.
    static func tick() { play(.generic, minGap: 0.035) }

    /// Landing on a prayer, sunrise or the last third: a firm double knock.
    static func snap() {
        play(.levelChange, minGap: 0)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.07) {
            MainActor.assumeIsolated { play(.alignment, minGap: 0) }
        }
    }

    /// The sun crossing the horizon.
    static func horizon() {
        play(.levelChange, minGap: 0)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
            MainActor.assumeIsolated { play(.levelChange, minGap: 0) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            MainActor.assumeIsolated { play(.alignment, minGap: 0) }
        }
    }

    static func flip() { play(.alignment) }
    static func open() { play(.alignment) }
    static func confirm() {
        play(.levelChange, minGap: 0)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) {
            MainActor.assumeIsolated { play(.generic, minGap: 0) }
        }
    }
}
