import SwiftUI

/// The time left until `end`, counting down by itself in widgets and the island. It's the system's
/// own timer: the "2h 42m" the app writes can't run on its own there, and would stand still.
struct TimeLeftText: View {
    let end: Date
    /// Words around it: "in" before, "left" after.
    var before = "", after = ""

    var body: some View {
        let now = Date()
        (Text(before.isEmpty ? "" : before + " ") + Text(timerInterval: min(now, end)...end, countsDown: true)
            + Text(after.isEmpty ? "" : " " + after)).monospacedDigit()
    }
}

/// A time of day where the prayers are.
enum ClockText {
    static func string(_ d: Date, _ zone: TimeZone, short: Bool = false) -> String {
        let f = DateFormatter()
        f.timeZone = zone
        let local = DateFormatter.dateFormat(fromTemplate: "jmm", options: 0, locale: .current) ?? "HH:mm"
        f.dateFormat = short ? (local.contains("a") ? "h:mm" : "HH:mm") : local
        return f.string(from: d)
    }
}
