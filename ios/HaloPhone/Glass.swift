import SwiftUI

/// Halo's glass on iPhone: Liquid Glass (clear, so the sky shows through) on iOS 26, a thin
/// frosted wash before that, and a solid, high-contrast surface when Reduce Transparency or
/// Increase Contrast is on. Lighter than the system's regular glass on purpose.
struct GlassSurface<S: InsettableShape>: View {
    let shape: S
    var tint: Color? = nil
    var interactive = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        if contrast == .increased || reduceTransparency {
            shape.fill(Color.black.opacity(0.82))
                .overlay(shape.fill((tint ?? .clear).opacity(0.3)))
                .overlay(shape.strokeBorder(.white.opacity(contrast == .increased ? 0.95 : 0.3), lineWidth: 1))
        } else if #available(iOS 26.0, *) {
            let glass = Glass.clear.tint(tint?.opacity(0.25))
            Color.clear.glassEffect(interactive ? glass.interactive() : glass, in: shape)
        } else {
            shape.fill(.ultraThinMaterial.opacity(0.55))
                .overlay(shape.fill((tint ?? .white).opacity(tint == nil ? 0.04 : 0.18)))
                .overlay(shape.strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.32), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom),
                    lineWidth: 0.75))
        }
    }
}

extension View {
    /// Sits the view on a pane of Halo glass.
    func glass<S: InsettableShape>(_ shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        background(GlassSurface(shape: shape, tint: tint, interactive: interactive))
    }

    /// `scrim` lays a faint shade under the glass where text sits over a busy skyline.
    func glassCard(radius: CGFloat = 22, tint: Color? = nil, scrim: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(shape.fill(.black.opacity(scrim ? 0.18 : 0)))
            .glass(shape, tint: tint)
    }
}

/// Secondary text, as beside the notch.
struct Quiet: ViewModifier {
    var size: CGFloat = 13
    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: .medium, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.white.opacity(0.65))
    }
}

/// The notch's glowing line: a hairline track, a lit stretch and a bright bead at its end.
struct GlowLine: View {
    let value: Double
    let color: Color
    var thickness: CGFloat = 3

    var body: some View {
        GeometryReader { g in
            let w = g.size.width * min(1, max(0, value))
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.14))
                Capsule()
                    .fill(LinearGradient(colors: [color.opacity(0.5), color], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(thickness, w))
                    .shadow(color: color.opacity(0.7), radius: 5)
                    .opacity(value > 0 ? 1 : 0)
                Circle().fill(.white).frame(width: thickness * 2.2, height: thickness * 2.2)
                    .shadow(color: color, radius: 5)
                    .offset(x: min(max(0, w - thickness * 1.1), g.size.width - thickness * 2.2))
                    .opacity(value > 0 ? 1 : 0)
            }
            .frame(height: thickness)
            .frame(maxHeight: .infinity)
        }
        .frame(height: thickness * 2.4)
    }
}

/// A small glass pill button with a light label.
struct GlassPill: View {
    let label: String
    var symbol: String? = nil
    var tint: Color? = nil
    let action: () -> Void

    var body: some View {
        Button(action: { Haptics.detent(); action() }) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).font(.system(size: 12, weight: .semibold)) }
                Text(label).font(.system(size: 13, weight: .semibold, design: .rounded))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .glass(Capsule(), tint: tint, interactive: true)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
