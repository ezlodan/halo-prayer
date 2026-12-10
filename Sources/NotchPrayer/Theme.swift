import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

/// One colour story per time of day: dawn rose, teal noon, gold afternoon, ember sunset, starry night.
struct Palette: Equatable {
    let id: SkyPhase
    let skyTop: Color
    let skyBottom: Color
    let glow: Color
    let accent: Color
    /// Far to near.
    let hills: [Color]
    let stars: Double
    /// Floating dust in daylight.
    let dust: Double

    static func of(_ phase: SkyPhase) -> Palette {
        switch phase {
        case .fajr:
            Palette(id: phase,
                    skyTop: Color(hex: 0x1C1B4D), skyBottom: Color(hex: 0xE48FA8),
                    glow: Color(hex: 0xFFB8C9), accent: Color(hex: 0xF7A6C8),
                    hills: [Color(hex: 0x4B3A78), Color(hex: 0x352A60), Color(hex: 0x221B44)],
                    stars: 0.45, dust: 0.0)
        case .morning:
            Palette(id: phase,
                    skyTop: Color(hex: 0x4BB0CF), skyBottom: Color(hex: 0xD6F2E8),
                    glow: Color(hex: 0xFFF5D6), accent: Color(hex: 0x86E3D3),
                    hills: [Color(hex: 0x6BB8AA), Color(hex: 0x3F948B), Color(hex: 0x24675F)],
                    stars: 0, dust: 0.35)
        case .dhuhr:
            Palette(id: phase,
                    skyTop: Color(hex: 0x23AFC0), skyBottom: Color(hex: 0xE8F8EF),
                    glow: Color(hex: 0xFFFBE8), accent: Color(hex: 0x5BE7D4),
                    hills: [Color(hex: 0x5CB8A8), Color(hex: 0x2E8C84), Color(hex: 0x1A5F5A)],
                    stars: 0, dust: 0.4)
        case .asr:
            Palette(id: phase,
                    skyTop: Color(hex: 0xE58A36), skyBottom: Color(hex: 0xFCE3A0),
                    glow: Color(hex: 0xFFE48A), accent: Color(hex: 0xFFC857),
                    hills: [Color(hex: 0xC98A43), Color(hex: 0x9E6229), Color(hex: 0x6E3F19)],
                    stars: 0, dust: 0.5)
        case .maghrib:
            Palette(id: phase,
                    skyTop: Color(hex: 0x4E2468), skyBottom: Color(hex: 0xFF7A3D),
                    glow: Color(hex: 0xFFB067), accent: Color(hex: 0xFF8A4C),
                    hills: [Color(hex: 0x8C2F45), Color(hex: 0x5E1F3C), Color(hex: 0x37142C)],
                    stars: 0.25, dust: 0.25)
        case .night:
            Palette(id: phase,
                    skyTop: Color(hex: 0x04060F), skyBottom: Color(hex: 0x1A2858),
                    glow: Color(hex: 0x8FA8FF), accent: Color(hex: 0x9DB2FF),
                    hills: [Color(hex: 0x1A2550), Color(hex: 0x10183A), Color(hex: 0x080C20)],
                    stars: 1, dust: 0)
        }
    }
}

enum Motion {
    static let open = Animation.spring(response: 0.42, dampingFraction: 0.78)
    static let close = Animation.spring(response: 0.36, dampingFraction: 0.9)
    static let snappy = Animation.spring(response: 0.3, dampingFraction: 0.72)
}
