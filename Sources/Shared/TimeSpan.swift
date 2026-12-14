import Foundation

/// How long something takes or has left, written the same way everywhere: "2h 30m", "1h", "45m",
/// and "40s" in the last minute.
enum TimeSpan {
    static func text(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds)), h = s / 3600, m = (s % 3600) / 60
        if s < 60 { return "\(s)s" }
        return h == 0 ? "\(m)m" : m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }
}
