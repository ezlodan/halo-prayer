import SwiftUI
import Adhan

/// A capsule of Liquid Glass on macOS 26+, so it follows the system's Clear / Tinted choice.
/// Falls back to a solid, high-contrast capsule when Increase Contrast or Reduce Transparency is on,
/// and to a material on older systems.
struct GlassCapsule: View {
    var tint: Color? = nil
    var interactive = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        if contrast == .increased || reduceTransparency {
            Capsule()
                .fill(Color.black.opacity(0.8))
                .overlay(Capsule().fill((tint ?? .clear).opacity(0.35)))
                .overlay(Capsule().strokeBorder(.white.opacity(contrast == .increased ? 0.95 : 0.3), lineWidth: 1))
        } else if #available(macOS 26.0, *) {
            let glass = Glass.regular.tint(tint?.opacity(0.4))
            Color.clear
                .glassEffect(interactive ? glass.interactive() : glass, in: Capsule())
        } else {
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(Capsule().fill((tint ?? .white).opacity(0.14)))
                .overlay(Capsule().strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.08)],
                                   startPoint: .top, endPoint: .bottom), lineWidth: 0.75))
        }
    }
}

/// One button for the Asr madhab. Hover flips it over to show the other option; click switches.
struct MadhabFlip: View {
    @EnvironmentObject var store: PrayerStore
    let accent: Color
    @ViewState private var hovering = false
    @ViewState private var justSwitched = false

    private var flipped: Bool { hovering && !justSwitched }

    private func name(_ m: Madhab) -> String { m == .hanafi ? "Hanafi" : "Shafiʿi" }

    var body: some View {
        let current = store.madhab
        let other: Madhab = current == .shafi ? .hanafi : .shafi

        ZStack {
            face(icon: "sun.min", text: "Asr · \(name(current))", tint: nil)
                .opacity(flipped ? 0 : 1)
            face(icon: "arrow.triangle.2.circlepath", text: name(other), tint: accent)
                .rotation3DEffect(.degrees(180), axis: (x: 1, y: 0, z: 0))
                .opacity(flipped ? 1 : 0)
        }
        .rotation3DEffect(.degrees(flipped ? 180 : 0), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
        .scaleEffect(hovering ? 1.06 : 1)
        .animation(.spring(response: 0.45, dampingFraction: 0.68), value: flipped)
        .animation(Motion.snappy, value: hovering)
        .contentShape(Capsule())
        .pointerHover { inside in
            hovering = inside
            if inside { Haptics.flip() } else { justSwitched = false }
        }
        .onTapGesture {
            store.madhab = other
            justSwitched = true
            Haptics.confirm()
        }
        .help("Asr time. Shafiʿi, Maliki and Hanbali use a shadow of 1×, Hanafi uses 2×. Click to switch.")
    }

    private func face(icon: String, text: String, tint: Color?) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 9.5, weight: .semibold))
            Text(text).font(.system(size: 11, weight: .semibold, design: .rounded))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(GlassCapsule(tint: tint, interactive: true))
        .fixedSize()
    }
}
