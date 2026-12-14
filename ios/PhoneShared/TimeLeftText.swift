import SwiftUI

/// The time left until `end`, running by itself in widgets and the island as "2h 42m", the way
/// the app writes it. Before iOS 18 nothing can run in that form, so it names the hour instead.
struct TimeLeftText: View {
    let end: Date
    /// Words around it: "in" before, "left" after.
    var before = "", after = ""
    var zone: TimeZone = .current

    var body: some View {
        if #available(iOS 18.0, *) {
            let time = Text(TimeDataSource<Range<Date>>.dateRange(endingAt: end),
                            format: Date.ComponentsFormatStyle(style: .narrow, fields: [.hour, .minute]))
            (Text(before.isEmpty ? "" : before + " ") + time + Text(after.isEmpty ? "" : " " + after)).monospacedDigit()
        } else {
            Text("until \(ClockText.string(end, zone))").monospacedDigit()
        }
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
