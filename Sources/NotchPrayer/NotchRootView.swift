import SwiftUI

struct NotchRootView: View {
    @EnvironmentObject var store: PrayerStore
    @EnvironmentObject var state: NotchState
    @EnvironmentObject var scrub: ScrubModel
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let expanded = state.isExpanded
        let minimal = state.minimal && !expanded
        let size = expanded ? state.expandedSize : state.collapsedSize
        let flare: CGFloat = expanded ? 14 : (minimal ? 0 : 7)
        let radius: CGFloat = expanded ? 30 : (minimal ? 12 : 11)
        let high = contrast == .increased
        // While scrubbing, the whole notch takes on the colours of the moment under the cursor.
        let palette = store.palette(at: scrub.time ?? store.now)
        let shape = NotchShape(topRadius: flare, bottomRadius: radius)
        let glassFade = expanded && state.glassFade && !reduceTransparency && !high
        let outer = CGSize(width: size.width + flare * 2, height: size.height)

        ZStack(alignment: .top) {
            // The soft glow behind the notch. It is the notch's own shape, blurred, laid out in
            // the same frame and changed in the same animation, so it grows and shrinks exactly
            // with the window instead of trailing it.
            // Tinted from the time of day: the accent leaning toward the low sky, so it sits
            // with the scene instead of matching it exactly.
            NotchGlow(shape: shape, size: outer, color: palette.accent.mix(palette.skyBottom, 0.35).color,
                      radius: expanded ? 13 : 8, drop: expanded ? 5 : 3,
                      opacity: expanded ? 0.34 : (minimal ? 0 : (store.isApproaching ? 0.15 : 0.07)))

            ZStack {
                if glassFade {
                    GlassNotchBase(shape: shape, tint: palette.skyBottom.mix(palette.accent, 0.3).color)
                        .transition(Motion.layer)
                }
                ZStack {
                    // In the minimal style the closed notch is just the hardware notch: nothing drawn.
                    shape.fill(Color.black).opacity(minimal ? 0 : 1)
                    if expanded {
                        SkyBackground(palette: palette, notchHeight: state.notchSize.height,
                                      reduceTransparency: reduceTransparency, highContrast: high)
                            .padding(.horizontal, flare)
                            .clipShape(shape)
                            .transition(Motion.layer)
                    }
                }
                // From the horizon down, the sky dissolves into the glass beneath.
                .mask(LinearGradient(stops: glassFade
                                     ? [.init(color: .white, location: 0), .init(color: .white, location: 0.46),
                                        .init(color: .white.opacity(0.4), location: 0.56),
                                        .init(color: .white.opacity(0.06), location: 0.66),
                                        .init(color: .clear, location: 0.72)]
                                     : [.init(color: .white, location: 0), .init(color: .white, location: 1)],
                                     startPoint: .top, endPoint: .bottom))
            }
            .frame(width: outer.width, height: outer.height)
            .overlay {
                if expanded {
                    // A quiet light edge along the bottom of the open notch.
                    shape
                        .stroke(Color.white.opacity(high ? 0.8 : 0.12), lineWidth: high ? 1.5 : 0.75)
                        .mask(LinearGradient(colors: [.clear, .white], startPoint: .top, endPoint: .center))
                        .transition(Motion.layer)
                }
            }

            ZStack(alignment: .top) {
                if expanded {
                    ExpandedView(palette: palette, glassFade: glassFade)
                        .clipShape(NotchShape(topRadius: 0, bottomRadius: radius))
                        .transition(Motion.layer)
                } else if minimal {
                    MinimalCollapsedView(palette: palette)
                        .transition(Motion.collapsedLayer)
                } else {
                    CollapsedView(palette: palette)
                        .transition(Motion.collapsedLayer)
                }
            }
            .frame(width: size.width, height: size.height, alignment: .top)
        }
        .frame(width: NotchController.canvas.width, height: NotchController.canvas.height, alignment: .top)
        .coordinateSpace(name: "canvas")
        .environment(\.colorScheme, .dark)
    }
}

/// The glow behind the notch: the notch shape filled with the palette's glow colour, blurred,
/// and cut out where the notch itself sits (so it never tints the see-through glass).
struct NotchGlow: View {
    let shape: NotchShape
    let size: CGSize
    let color: Color
    let radius: CGFloat
    let drop: CGFloat
    let opacity: Double

    private let pad: CGFloat = 70

    var body: some View {
        ZStack(alignment: .top) {
            shape.fill(color)
                .frame(width: size.width, height: size.height)
                .offset(y: drop)
                .blur(radius: radius)
        }
        .frame(width: size.width + pad * 2, height: size.height + pad, alignment: .top)
        .mask {
            ZStack(alignment: .top) {
                Rectangle()
                shape.frame(width: size.width, height: size.height).blendMode(.destinationOut)
            }
            .compositingGroup()
        }
        .opacity(opacity)
        .allowsHitTesting(false)
    }
}

/// Clear Liquid Glass under the glass-fade style.
struct GlassNotchBase: View {
    let shape: NotchShape
    let tint: Color

    var body: some View {
        if #available(macOS 26.0, *) {
            // Clear Liquid Glass (refraction, no frost), tinted by the time of day.
            Color.clear.glassEffect(Glass.clear.tint(tint.opacity(0.14)), in: shape)
        } else {
            shape.fill(.ultraThinMaterial)
        }
    }
}

// MARK: - Hover driven by the controller's pointer polling

/// Reports whether the pointer is over this view. Works even though the panel is never key.
struct PointerHover: ViewModifier {
    @EnvironmentObject var pointer: PointerModel
    let onChange: (Bool) -> Void
    @ViewState private var frame: CGRect = .zero
    @ViewState private var inside = false

    func body(content: Content) -> some View {
        content
            .background(
                GeometryReader { g in
                    Color.clear
                        .onAppear { frame = g.frame(in: .named("canvas")) }
                        .onChange(of: g.frame(in: .named("canvas"))) { _, f in frame = f }
                }
            )
            .onChange(of: pointer.location) { _, p in
                let now = p.map { frame.contains($0) } ?? false
                if now != inside {
                    inside = now
                    onChange(now)
                }
            }
    }
}

extension View {
    func pointerHover(_ onChange: @escaping (Bool) -> Void) -> some View {
        modifier(PointerHover(onChange: onChange))
    }
}
