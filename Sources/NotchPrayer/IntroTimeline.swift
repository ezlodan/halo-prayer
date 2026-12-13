import SwiftUI

/// The intro's one timeline, in seconds since it began. The picture, the choir and the haptics
/// are all read from here, so changing a moment or the sun's pace moves all three together.
enum Beat {
    /// 0 → 1 between `a` and `b`, eased in and out.
    static func ease(_ t: Double, _ a: Double, _ b: Double) -> Double {
        let x = min(1, max(0, (t - a) / (b - a)))
        return x * x * (3 - 2 * x)
    }

    /// The night sky opens, and the city comes up out of the haze.
    static let irisDone: Double = 1.1
    static let cityIn: Double = 0.35
    static let cityDone: Double = 1.5

    // The day: one pass of the sun from left to right, just before sunrise to just after
    // sunset, then a long cross-fade from dusk to the sky as it is now.
    static let sweepStart: Double = 0.6
    static let sweepEnd: Double = 5.1
    static let landed: Double = 6.3
    /// The sun at its highest and fastest.
    static let noon: Double = (sweepStart + sweepEnd) / 2

    /// The title settles over the dusk, then makes room for the card.
    static let titleIn: Double = 5.0
    /// The setup card fades in over this stretch, and the music fades out over the same one.
    static let cardIn: Double = 6.1
    static let cardDone: Double = 6.9
    static let end: Double = 7.0
    /// Where Skip jumps to: just before the card.
    static let skipTo: Double = 6.0

    private static func u(_ t: Double) -> Double { min(1, max(0, (t - sweepStart) / (sweepEnd - sweepStart))) }

    /// Sweep progress (0 → 1): half a cosine, the gentlest ease in and out there is. The sun
    /// starts from rest, is never hurried, and comes to rest again.
    static func sweep(_ t: Double) -> Double { (1 - cos(.pi * u(t))) / 2 }

    /// The second at which the sweep reaches `p`.
    static func time(sweep p: Double) -> Double {
        sweepStart + (sweepEnd - sweepStart) * acos(1 - 2 * min(1, max(0, p))) / .pi
    }

    /// Dusk to now, as the title appears.
    static func toNow(_ t: Double) -> Double { ease(t, sweepEnd, landed) }

    /// How far in the card is, and so how far out the music is.
    static func card(_ t: Double) -> Double { ease(t, cardIn, cardDone) }
}

/// The intro's day: the sun crosses the window once, from the far left before sunrise to the
/// far right after sunset, low behind the skyline at both ends.
struct IntroDay {
    let rise: Date
    let set: Date
    let from: Date
    let to: Date

    static let margin: TimeInterval = 35 * 60
    /// Elevation (in points) at which the sun clears the skyline.
    static let clearance: CGFloat = 34

    init(schedule d: DaySchedule) {
        rise = d[.sunrise]
        set = max(d[.maghrib], rise.addingTimeInterval(3600))
        from = rise.addingTimeInterval(-Self.margin)
        to = set.addingTimeInterval(Self.margin)
    }

    /// The virtual clock for sweep progress `p` (0 → 1).
    func time(_ p: Double) -> Date { from.addingTimeInterval(to.timeIntervalSince(from) * p) }

    func isDay(_ date: Date) -> Bool { date > rise && date < set }

    /// Height above the horizon, 0 at sunrise and sunset and 1 at its highest; negative
    /// (behind the ground) in the margins.
    func elevation(_ date: Date) -> Double {
        sin(.pi * date.timeIntervalSince(rise) / set.timeIntervalSince(rise))
    }

    static func peak(horizonY: CGFloat) -> CGFloat { horizonY - 40 }

    func point(_ date: Date, width: CGFloat, horizonY: CGFloat) -> CGPoint {
        let q = date.timeIntervalSince(from) / to.timeIntervalSince(from)
        return CGPoint(x: 18 + (width - 36) * CGFloat(q),
                       y: horizonY - Self.peak(horizonY: horizonY) * CGFloat(elevation(date)))
    }

    /// The sun's height at `t` seconds into the intro, 0 when it's down.
    func height(_ t: Double) -> Double { max(0, elevation(time(Beat.sweep(t)))) }

    /// The second the sun comes over the horizon.
    var sunrise: Double {
        stride(from: Beat.sweepStart, to: Beat.noon, by: 0.001).first { elevation(time(Beat.sweep($0))) >= 0 } ?? Beat.sweepStart
    }

    /// How loud and bright the choir is at `t`: silent until sunrise, then exactly as high as
    /// the sun. It comes down with the sun to a hush, and goes as the card arrives.
    func voice(_ t: Double) -> Double {
        let hush = t < Beat.noon ? 0 : 0.3
        return (hush + (1 - hush) * height(t)) * (1 - Beat.card(t))
    }
}

extension Palette {
    /// The intro's colours at sweep progress `p`. Unlike the notch, where each prayer keeps its
    /// own colours for hours, here the day never stops changing: every moment is a soft blend of
    /// the palettes around it, weighted by how near they are, so nothing steps or lurches.
    static func intro(_ p: Double) -> Palette {
        let keys: [(Double, Palette)] = [(-0.04, .fajr), (0.14, .sunrise), (0.36, .morning), (0.46, .dhuhr),
                                         (0.79, .asr), (0.95, .maghrib), (1.15, .isha)]
        let width = 0.115
        return blend(keys.map { ($0.1, exp(-pow((p - $0.0) / width, 2) / 2)) })
    }
}
