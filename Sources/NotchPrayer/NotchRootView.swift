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
        // While scrubbing, the whole notch takes on the colours of the moment under the cursor.
        let palette = store.palette(at: scrub.time ?? store.now)
        let glow = palette.glowColor
        let shape = NotchShape(topRadius: flare, bottomRadius: radius)

        ZStack(alignment: .top) {
            ZStack {
                shape.fill(Color.black)
                if expanded {
                    SkyBackground(palette: palette, notchHeight: state.notchSize.height,
                                  reduceTransparency: reduceTransparency)
                        .padding(.horizontal, flare)
                        .clipShape(shape)
                        .transition(.opacity.animation(.easeInOut(duration: 0.35)))
                }
            }
            .frame(width: size.width + flare * 2, height: size.height)
            .overlay {
                if expanded {
                    // A prism edge, or a plain bright edge when Increase Contrast is on.
                    shape
                        .stroke(contrast == .increased
                                ? AnyShapeStyle(Color.white.opacity(0.8))
                                : AnyShapeStyle(AngularGradient(colors: Prism.colors, center: .bottom)),
                                lineWidth: contrast == .increased ? 1.5 : 1)
                        .opacity(contrast == .increased ? 1 : 0.45)
                        .blur(radius: contrast == .increased ? 0 : 0.4)
                        .mask(LinearGradient(colors: [.clear, .white], startPoint: .top, endPoint: .center))
                        .transition(.opacity)
                }
            }
            .shadow(color: glow.opacity(expanded ? 0.45 : (store.isApproaching ? 0.3 : 0.12)),
                    radius: expanded ? 30 : 10, y: expanded ? 12 : 3)

            ZStack(alignment: .top) {
                if expanded {
                    ExpandedView(palette: palette)
                        .transition(AnyTransition.asymmetric(
                            insertion: AnyTransition(.blurReplace).combined(with: .offset(y: -10))
                                .animation(Motion.open.delay(0.05)),
                            removal: .opacity.animation(.easeOut(duration: 0.12))))
                } else {
                    CollapsedView(palette: palette)
                        .transition(AnyTransition.asymmetric(
                            insertion: AnyTransition.opacity.combined(with: .scale(scale: 0.92))
                                .animation(Motion.close.delay(0.1)),
                            removal: .opacity.animation(.easeOut(duration: 0.1))))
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
