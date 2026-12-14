import ActivityKit
import SwiftUI

/// The Live Activity: the current prayer's time around the Dynamic Island and on the Lock
/// Screen, drawn in the island style chosen in the app. A running niyyah rides along with it.
struct HaloActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// The window's name ("Asr", "Duha") and its symbol.
        var title: String
        var symbol: String
        var start: Date
        var end: Date
        /// Between midnight and Fajr: Fajr hasn't begun, so it counts up to it ("in 41m").
        var waiting: Bool
        /// "detailed", "minimal" or "rings", as the app's island style.
        var style: String
        /// The hour's accent and the halo's colour (the accent leaning toward the low sky).
        var r: Double, g: Double, b: Double
        var hr: Double, hg: Double, hb: Double
        /// A niyyah running alongside, if any.
        var niyyahText: String?
        var niyyahStart: Date?
        var niyyahEnd: Date?

        var accent: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: 1) }
        var halo: Color { Color(.sRGB, red: hr, green: hg, blue: hb, opacity: 1) }
        var hasNiyyah: Bool { niyyahEnd != nil }
    }
}
