import SwiftUI
import Adhan

/// Liquid Glass on macOS 26+, so it follows the system's Clear / Tinted choice.
/// Falls back to a solid, high-contrast surface when Increase Contrast or Reduce Transparency
/// is on, and to a material on older systems.
struct GlassSurface<S: InsettableShape>: View {
    let shape: S
    var tint: Color? = nil
    var interactive = false
    /// Clear (refractive, unfrosted) glass instead of regular.
    var clear = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        if contrast == .increased || reduceTransparency {
            shape
                .fill(Color.black.opacity(0.82))
                .overlay(shape.fill((tint ?? .clear).opacity(0.3)))
                .overlay(shape.strokeBorder(.white.opacity(contrast == .increased ? 0.95 : 0.3), lineWidth: 1))
        } else if clear {
            // A clear pane: no blur, so whatever is behind stays readable.
            shape
                .fill((tint ?? .white).opacity(tint == nil ? 0.07 : 0.16))
                .overlay(shape.strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.5), .white.opacity(0.1), .white.opacity(0.3)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.75))
        } else if #available(macOS 26.0, *) {
            let glass = (clear ? Glass.clear : Glass.regular).tint(tint?.opacity(clear ? 0.25 : 0.35))
            Color.clear
                .glassEffect(interactive ? glass.interactive() : glass, in: shape)
        } else {
            shape
                .fill(.ultraThinMaterial)
                .overlay(shape.fill((tint ?? .white).opacity(0.1)))
                .overlay(shape.strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.35), .white.opacity(0.06)],
                                   startPoint: .top, endPoint: .bottom), lineWidth: 0.75))
        }
    }
}

struct GlassCapsule: View {
    var tint: Color? = nil
    var interactive = false
    var body: some View { GlassSurface(shape: Capsule(), tint: tint, interactive: interactive) }
}

/// One button for the Asr madhab. Hovering rolls the label to the other option with a soft
/// slide; clicking switches.
struct MadhabFlip: View {
    @EnvironmentObject var store: PrayerStore
    let accent: Color
    @ViewState private var hovering = false
    @ViewState private var justSwitched = false

    private var showOther: Bool { hovering && !justSwitched }
    private func name(_ m: Madhab) -> String { m == .hanafi ? "Hanafi" : "Shafiʿi" }

    var body: some View {
        let current = store.madhab
        let other: Madhab = current == .shafi ? .hanafi : .shafi
        let text = showOther ? "Switch to \(name(other))" : "Asr · \(name(current))"

        ZStack {
            Text(text)
                .id(text)
                .transition(.asymmetric(
                    insertion: .offset(y: 7).combined(with: .opacity),
                    removal: .offset(y: -7).combined(with: .opacity)))
        }
        .font(.system(size: 11, weight: .semibold, design: .rounded))
        .foregroundStyle(.white)
        .frame(height: 14)
        .clipped()
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(GlassCapsule(tint: showOther ? accent : nil, interactive: true))
        .fixedSize()
        .animation(Motion.flip, value: text)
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
        .help("Asr time. Shafiʿi, Maliki and Hanbali use a shadow of 1×, Hanafi uses 2×.")
    }
}
