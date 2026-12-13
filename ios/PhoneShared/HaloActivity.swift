import ActivityKit
import SwiftUI

/// The Dynamic Island and lock screen countdown: to the next prayer, or to the end of a Niyyah.
struct HaloActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        enum Kind: String, Codable { case prayer, niyyah }
        var kind: Kind
        /// The prayer's name, or the intention's words.
        var title: String
        var symbol: String
        var start: Date
        var end: Date
        /// The hour's accent, so the island glows in the sky's colour.
        var r: Double, g: Double, b: Double

        var accent: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: 1) }
    }
}
