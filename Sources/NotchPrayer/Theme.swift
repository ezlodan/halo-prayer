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

    static let deepNight = Palette(
        skyTop: RGB(0x070820), skyBottom: RGB(0x2C2368), glow: RGB(0xC9B8FF), accent: RGB(0xC2A6FF),
        hills: [RGB(0x3A3176), RGB(0x2A235C), RGB(0x1C1844), RGB(0x0F0D29)],
        haze: RGB(0x4B3F8F), stars: 1, dust: 0)

    static let fajr = Palette(
        skyTop: RGB(0x2A1F66), skyBottom: RGB(0xF2849F), glow: RGB(0xFFC0D0), accent: RGB(0xFF97BC),
        hills: [RGB(0x8A4E96), RGB(0x6A3B82), RGB(0x4A2A69), RGB(0x2C1A47)],
        haze: RGB(0xD878A6), stars: 0.45, dust: 0)

    static let sunrise = Palette(
        skyTop: RGB(0x5E4FA6), skyBottom: RGB(0xFFAE7E), glow: RGB(0xFFE2A6), accent: RGB(0xFFB070),
        hills: [RGB(0xD07C86), RGB(0xA4587A), RGB(0x733E67), RGB(0x47264B)],
        haze: RGB(0xFFA88E), stars: 0, dust: 0.25)

    static let morning = Palette(
        skyTop: RGB(0x3FAFC6), skyBottom: RGB(0xE6F3CF), glow: RGB(0xFFF7D2), accent: RGB(0x6EEBC6),
        hills: [RGB(0x8DCBAF), RGB(0x5BA88F), RGB(0x387F6E), RGB(0x1F574C)],
        haze: RGB(0xBFE6D3), stars: 0, dust: 0.4)

    static let dhuhr = Palette(
        skyTop: RGB(0x3BAA92), skyBottom: RGB(0xDDF1C8), glow: RGB(0xFFFBDC), accent: RGB(0x5FF5C4),
        hills: [RGB(0x7CC2A1), RGB(0x489E82), RGB(0x2A7762), RGB(0x154F42)],
        haze: RGB(0xC4E8C9), stars: 0, dust: 0.45)

    static let asr = Palette(
        skyTop: RGB(0xE5662A), skyBottom: RGB(0xFFD15E), glow: RGB(0xFFF182), accent: RGB(0xFFC23D),
        hills: [RGB(0xDC8A38), RGB(0xB86428), RGB(0x8C451C), RGB(0x5C2A12)],
        haze: RGB(0xFFB65A), stars: 0, dust: 0.55)

    static let maghrib = Palette(
        skyTop: RGB(0x4E2378), skyBottom: RGB(0xFF5F3A), glow: RGB(0xFFAA66), accent: RGB(0xFF7752),
        hills: [RGB(0xB8465C), RGB(0x8E3152), RGB(0x5F2045), RGB(0x38122F)],
        haze: RGB(0xF0606A), stars: 0.25, dust: 0.2)

    static let isha = Palette(
        skyTop: RGB(0x0A0E2E), skyBottom: RGB(0x343C8C), glow: RGB(0xB5C2FF), accent: RGB(0x9FB2FF),
        hills: [RGB(0x3B4183), RGB(0x2B2F66), RGB(0x1D204B), RGB(0x111332)],
        haze: RGB(0x4E58A8), stars: 1, dust: 0)
}

extension Palette {
    var top: Color { skyTop.color }
    var bottom: Color { skyBottom.color }
    var glowColor: Color { glow.color }
    var accentColor: Color { accent.color }
}

enum Motion {
    static let open = Animation.spring(response: 0.42, dampingFraction: 0.78)
    static let close = Animation.spring(response: 0.36, dampingFraction: 0.9)
    static let snappy = Animation.spring(response: 0.3, dampingFraction: 0.72)
    static let pop = Animation.spring(response: 0.25, dampingFraction: 0.5)
}
