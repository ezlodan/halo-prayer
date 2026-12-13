import SwiftUI

/// Plain RGB so palettes can be blended continuously as time moves (or is scrubbed).
struct RGB: Equatable {
    var r: Double, g: Double, b: Double

    init(_ hex: UInt32) {
        r = Double((hex >> 16) & 0xFF) / 255
        g = Double((hex >> 8) & 0xFF) / 255
        b = Double(hex & 0xFF) / 255
    }

    init(r: Double, g: Double, b: Double) { self.r = r; self.g = g; self.b = b }

    func mix(_ o: RGB, _ t: Double) -> RGB {
        RGB(r: r + (o.r - r) * t, g: g + (o.g - g) * t, b: b + (o.b - b) * t)
    }

    var color: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: 1) }
}

/// One colour story per moment of the day, in the spirit of layered, saturated landscape art.
struct Palette: Equatable {
    var skyTop: RGB
    var skyBottom: RGB
    var glow: RGB
    var accent: RGB
    /// Far to near.
    var hills: [RGB]
    /// Atmospheric haze that tints the far hills and the horizon.
    var haze: RGB
    var stars: Double
    var dust: Double

    func mix(_ o: Palette, _ t: Double) -> Palette {
        Palette(skyTop: skyTop.mix(o.skyTop, t),
                skyBottom: skyBottom.mix(o.skyBottom, t),
                glow: glow.mix(o.glow, t),
                accent: accent.mix(o.accent, t),
                hills: zip(hills, o.hills).map { $0.mix($1, t) },
                haze: haze.mix(o.haze, t),
                stars: stars + (o.stars - stars) * t,
                dust: dust + (o.dust - dust) * t)
    }

    // MARK: Key palettes
    // Deep, muted dusk tones (Alto-like) so white text always stays legible.

    static let deepNight = Palette(
        skyTop: RGB(0x05061A), skyBottom: RGB(0x1E1B45), glow: RGB(0x9C8FD9), accent: RGB(0xB3A8EC),
        hills: [RGB(0x2A2556), RGB(0x1F1B45), RGB(0x161334), RGB(0x0D0B22)],
        haze: RGB(0x37306A), stars: 0.9, dust: 0)

    static let fajr = Palette(
        skyTop: RGB(0x1A1840), skyBottom: RGB(0x6E4469), glow: RGB(0xE6A3B8), accent: RGB(0xEBB0C6),
        hills: [RGB(0x4E3466), RGB(0x3D2856), RGB(0x2C1D44), RGB(0x1C1230)],
        haze: RGB(0x6E4675), stars: 0.4, dust: 0)

    static let sunrise = Palette(
        skyTop: RGB(0x2B2A57), skyBottom: RGB(0x9E6560), glow: RGB(0xF5C59A), accent: RGB(0xF2BE95),
        hills: [RGB(0x6E4456), RGB(0x553449), RGB(0x3D263B), RGB(0x27182A)],
        haze: RGB(0x8A5862), stars: 0, dust: 0)

    static let morning = Palette(
        skyTop: RGB(0x245866), skyBottom: RGB(0x6F9488), glow: RGB(0xF3EBC9), accent: RGB(0xAEE0CF),
        hills: [RGB(0x43706A), RGB(0x335A55), RGB(0x244441), RGB(0x162E2C)],
        haze: RGB(0x5E8780), stars: 0, dust: 0)

    static let dhuhr = Palette(
        skyTop: RGB(0x205B60), skyBottom: RGB(0x72978A), glow: RGB(0xF6F0D0), accent: RGB(0xB2E6D3),
        hills: [RGB(0x3F7065), RGB(0x2F5A51), RGB(0x21443D), RGB(0x142E29)],
        haze: RGB(0x5E8A7F), stars: 0, dust: 0)

    static let asr = Palette(
        skyTop: RGB(0x5E3520), skyBottom: RGB(0xA8774A), glow: RGB(0xF5D78E), accent: RGB(0xF2CD86),
        hills: [RGB(0x7A4E2E), RGB(0x613D24), RGB(0x472C1B), RGB(0x2E1C12)],
        haze: RGB(0x8E6040), stars: 0, dust: 0)

    static let maghrib = Palette(
        skyTop: RGB(0x26163C), skyBottom: RGB(0x86403A), glow: RGB(0xEFA06C), accent: RGB(0xF2A684),
        hills: [RGB(0x5A2838), RGB(0x451F30), RGB(0x321726), RGB(0x200E19)],
        haze: RGB(0x6E3440), stars: 0.2, dust: 0)

    static let isha = Palette(
        skyTop: RGB(0x060919), skyBottom: RGB(0x1A2149), glow: RGB(0x9FB0EE), accent: RGB(0xB2BEF2),
        hills: [RGB(0x222851), RGB(0x191E42), RGB(0x121632), RGB(0x0B0E22)],
        haze: RGB(0x2D3566), stars: 1, dust: 0)
}

extension Palette {
    var top: Color { skyTop.color }
    var bottom: Color { skyBottom.color }
    var glowColor: Color { glow.color }
    var accentColor: Color { accent.color }
}

extension Palette {
    /// Colours for any moment of a day's schedule. Each prayer holds its own palette and only
    /// blends into the next one in the half hour or so before it begins.
    static func at(_ t: Date, schedule d: DaySchedule) -> Palette {
        let noon = d[.dhuhr]
        var keyed: [(Date, Palette)] = [
            (d[.fajr], Palette.fajr), (d[.sunrise], Palette.sunrise),
            (d[.sunrise].addingTimeInterval(50 * 60), Palette.morning),
            (d[.dhuhr], Palette.dhuhr), (d[.asr], Palette.asr), (d[.maghrib], Palette.maghrib),
            (d[.isha], Palette.isha),
        ]
        if let lt = d.time(.lastThird) { keyed.append((lt, Palette.deepNight)) }
        var keys = keyed.map { (SunPath.fraction($0.0, noon: noon), $0.1) }
        keys.sort { $0.0 < $1.0 }

        let f = SunPath.fraction(t, noon: noon)
        let n = keys.count
        let after = keys.firstIndex { $0.0 > f } ?? 0
        let a = keys[(after - 1 + n) % n], b = keys[after]
        var span = b.0 - a.0; if span <= 0 { span += 1 }
        var pos = f - a.0; if pos < 0 { pos += 1 }
        let blend = min(0.028, span * 0.6)          // ≈ 40 minutes at most
        guard pos > span - blend else { return a.1 }
        let x = min(1, max(0, (pos - (span - blend)) / blend))
        return a.1.mix(b.1, x * x * (3 - 2 * x))
    }
}

/// Everything eases in and out; no bouncy overshoot.
enum Motion {
    static let open = Animation.timingCurve(0.32, 0.0, 0.18, 1.0, duration: 0.5)
    static let close = Animation.timingCurve(0.4, 0.0, 0.2, 1.0, duration: 0.38)
    static let snappy = Animation.easeInOut(duration: 0.28)
    static let pop = Animation.easeInOut(duration: 0.32)
    static let flip = Animation.timingCurve(0.45, 0.0, 0.2, 1.0, duration: 0.42)

    /// Open/close choreography: the sky, the content and the glow appear together
    /// and leave together.
    static let fadeIn = Animation.timingCurve(0.25, 0.0, 0.2, 1.0, duration: 0.42).delay(0.04)
    static let fadeOut = Animation.timingCurve(0.4, 0.0, 1.0, 1.0, duration: 0.16)
    static var layer: AnyTransition {
        .asymmetric(insertion: .opacity.animation(fadeIn), removal: .opacity.animation(fadeOut))
    }
    /// The sky, glass and rim appear at once on open: the growing notch outline reveals them,
    /// so nothing semi-transparent stacks up mid-animation (that stacking read as a ghost).
    static var reveal: AnyTransition {
        .asymmetric(insertion: .identity, removal: .opacity.animation(fadeOut))
    }
    /// Text, cards and the scene arrive once the notch is mostly open, over a solid sky.
    static var content: AnyTransition {
        .asymmetric(insertion: .opacity.animation(.timingCurve(0.25, 0, 0.2, 1, duration: 0.22).delay(0.14)),
                    removal: .opacity.animation(.timingCurve(0.4, 0, 1, 1, duration: 0.1)))
    }
    /// The closed content waits until the notch has nearly finished shrinking.
    static var collapsedLayer: AnyTransition {
        .asymmetric(insertion: .opacity.animation(.timingCurve(0.25, 0, 0.2, 1, duration: 0.3).delay(0.2)),
                    removal: .opacity.animation(.linear(duration: 0.08)))
    }
}
