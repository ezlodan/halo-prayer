import SwiftUI

struct NotchRootView: View {
    @EnvironmentObject var store: PrayerStore
    @EnvironmentObject var state: NotchState
    @EnvironmentObject var scrub: ScrubModel
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let expanded = state.isExpanded
        let size = expanded ? state.expandedSize : state.collapsedSize
        let flare: CGFloat = expanded ? 14 : 7
        let radius: CGFloat = expanded ? 30 : 11
        let high = contrast == .increased
        // While scrubbing, the whole notch takes on the colours of the moment under the cursor.
        let palette = store.palette(at: scrub.time ?? store.now)
        let shape = NotchShape(topRadius: flare, bottomRadius: radius)
        let glassFade = expanded && state.glassFade && !reduceTransparency && !high

        ZStack(alignment: .top) {
            ZStack {
                if glassFade {
                    GlassNotchBase(shape: shape)
                        .transition(Motion.layer)
                }
                ZStack {
                    shape.fill(Color.black)
                    if expanded {
                        SkyBackground(palette: palette, notchHeight: state.notchSize.height,
                                      reduceTransparency: reduceTransparency, highContrast: high)
                            .padding(.horizontal, flare)
                            .clipShape(shape)
                            .transition(Motion.layer)
                    }
                }
                // Experimental: from the horizon down, the sky fades into the glass beneath.
                .mask(LinearGradient(stops: glassFade
                                     ? [.init(color: .white, location: 0), .init(color: .white, location: 0.55),
                                        .init(color: .white.opacity(0.05), location: 1)]
                                     : [.init(color: .white, location: 0), .init(color: .white, location: 1)],
                                     startPoint: .top, endPoint: .bottom))
            }
            .frame(width: size.width + flare * 2, height: size.height)
            // Rim light: a thin glowing line along the bottom edge, like light catching the edge
            // of the glass. Only the lower part of the outline is lit, so nothing glows "behind"
            // the hardware notch.
            .overlay {
                RimLight(shape: shape, color: palette.accentColor,
                         strength: expanded ? 0.75 : (store.isApproaching ? 0.85 : 0.45),
                         highContrast: high)
            }

            ZStack(alignment: .top) {
                if expanded {
                    ExpandedView(palette: palette, glassFade: glassFade)
                        .transition(Motion.layer)
                } else {
                    CollapsedView(palette: palette)
                        .transition(.asymmetric(
                            insertion: .opacity.animation(.timingCurve(0.25, 0, 0.2, 1, duration: 0.3).delay(0.2)),
                            removal: .opacity.animation(Motion.fadeOut)))
                }
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .clipShape(NotchShape(topRadius: 0, bottomRadius: radius))
        }
        .frame(width: NotchController.canvas.width, height: NotchController.canvas.height, alignment: .top)
        .coordinateSpace(name: "canvas")
        .environment(\.colorScheme, .dark)
    }
}

/// The notch's outline lit only along its lower edge.
struct RimLight: View {
    let shape: NotchShape
    let color: Color
    let strength: Double
    let highContrast: Bool

    var body: some View {
        let mask = LinearGradient(stops: [
            .init(color: .clear, location: 0), .init(color: .clear, location: 0.45),
            .init(color: .white, location: 0.9),
        ], startPoint: .top, endPoint: .bottom)
        ZStack {
            shape.stroke(color.opacity(highContrast ? 1 : strength), lineWidth: highContrast ? 1.5 : 1)
            if !highContrast {
                shape.stroke(color.opacity(strength * 0.6), lineWidth: 2.5).blur(radius: 2.5)
            }
        }
        .mask(mask)
        .allowsHitTesting(false)
        .animation(.easeInOut(duration: 0.6), value: strength)
    }
}

/// Real Liquid Glass under the experimental glass-fade style.
struct GlassNotchBase: View {
    let shape: NotchShape

    var body: some View {
        if #available(macOS 26.0, *) {
            Color.clear.glassEffect(.regular, in: shape)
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
