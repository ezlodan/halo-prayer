import SwiftUI

/// The Mac's glass, on iPhone: Liquid Glass on iOS 26 (regular, tinted .35; clear, .25), a
/// material with a fine rim before that, and a solid, high-contrast surface when Increase
/// Contrast or Reduce Transparency is on.
struct GlassSurface<S: InsettableShape>: View {
    let shape: S
    var tint: Color? = nil
    var interactive = false
    var clear = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        if contrast == .increased || reduceTransparency {
            shape.fill(Color.black.opacity(0.82))
                .overlay(shape.fill((tint ?? .clear).opacity(0.3)))
                .overlay(shape.strokeBorder(.white.opacity(contrast == .increased ? 0.95 : 0.3), lineWidth: 1))
        } else if #available(iOS 26.0, *) {
            let glass = (clear ? Glass.clear : Glass.regular).tint(tint?.opacity(clear ? 0.25 : 0.35))
            Color.clear.glassEffect(interactive ? glass.interactive() : glass, in: shape)
        } else {
            shape.fill(.ultraThinMaterial)
                .overlay(shape.fill((tint ?? .white).opacity(tint == nil ? 0.1 : 0.3)))
                .overlay(shape.strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.35), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom),
                    lineWidth: 0.75))
        }
    }
}

struct GlassCapsule: View {
    var tint: Color? = nil
    var interactive = false
    var body: some View { GlassSurface(shape: Capsule(), tint: tint, interactive: interactive) }
}

/// The prayer card's body: glass over a black .22 body; the current one tinted with the accent
/// and given an accent edge at .6.
struct CardBody: ViewModifier {
    var accent: Color? = nil
    var radius: CGFloat = HaloCorner.large

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background(GlassSurface(shape: shape, tint: accent))
            .background(shape.fill(.black.opacity(0.22)))
            .overlay(shape.strokeBorder((accent ?? .clear).opacity(accent == nil ? 0 : 0.6), lineWidth: 1))
    }
}

extension View {
    func card(accent: Color? = nil, radius: CGFloat = HaloCorner.large) -> some View { modifier(CardBody(accent: accent, radius: radius)) }
}

/// Two corners, and no others: containers, sheets of glass and full-width controls; and the small
/// cards inside them.
enum HaloCorner {
    static let large: CGFloat = 22, small: CGFloat = 11
}

/// Type, from the design system's tokens.
extension Font {
    /// The system font at a size that follows the reader's text size, up to the largest standard
    /// one. Counts and countdowns, already large, keep their own size.
    static func fit(_ size: CGFloat, _ weight: Font.Weight = .regular, design: Font.Design = .rounded) -> Font {
        let asked = UITraitCollection.current.preferredContentSizeCategory
        let cap = UIContentSizeCategory.extraExtraExtraLarge
        let traits = UITraitCollection(preferredContentSizeCategory: asked > cap ? cap : asked)
        return .system(size: UIFontMetrics(forTextStyle: .body).scaledValue(for: size, compatibleWith: traits), weight: weight, design: design)
    }
}

enum HaloType {
    static let display = Font.system(size: 23, weight: .bold, design: .rounded)
    static var title: Font { .fit(16, .semibold) }
    static var body: Font { .fit(13, .medium) }
    static let wing = Font.system(size: 11.5, weight: .semibold, design: .rounded)
    static let label = Font.system(size: 11, weight: .semibold, design: .rounded)
    static let location = Font.system(size: 11, weight: .medium, design: .rounded)
    static var caption: Font { .fit(11, .medium) }
    static let segment = Font.system(size: 10.5, weight: .semibold, design: .rounded)
    static var eyebrow: Font { .fit(12, .semibold) }
}

/// A section's quiet label on black: uppercased, tracked.
struct Eyebrow: View {
    let text: String
    var trailing: String? = nil
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(text.uppercased()).font(HaloType.eyebrow).tracking(0.8).foregroundStyle(.white.opacity(0.6))
            Spacer()
            if let trailing {
                Text(trailing).font(HaloType.body).monospacedDigit().foregroundStyle(.white.opacity(0.7))
                    .contentTransition(.numericText())
            }
        }
        .padding(.horizontal, 4)
    }
}
