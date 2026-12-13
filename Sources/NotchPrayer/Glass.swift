import SwiftUI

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
