import SwiftUI

struct NotchRootView: View {
    @EnvironmentObject var store: PrayerStore
    @EnvironmentObject var state: NotchState

    var body: some View {
        let expanded = state.isExpanded
        let size = expanded ? state.expandedSize : state.collapsedSize
        let flare: CGFloat = expanded ? 14 : 7
        let palette = Palette.of(store.phase)
        let glowing = expanded || store.isApproaching

        ZStack(alignment: .top) {
            NotchShape(topRadius: flare, bottomRadius: expanded ? 32 : 11)
                .fill(Color.black)
                .frame(width: size.width + flare * 2, height: size.height)
                .shadow(color: palette.glow.opacity(glowing ? (expanded ? 0.32 : 0.22) : 0),
                        radius: expanded ? 28 : 12, y: expanded ? 10 : 3)

            ZStack(alignment: .top) {
                if expanded {
                    ExpandedView(palette: palette)
                        .transition(AnyTransition.asymmetric(
                            insertion: AnyTransition(.blurReplace).combined(with: .offset(y: -10)).animation(Motion.open.delay(0.05)),
                            removal: .opacity.animation(.easeOut(duration: 0.12))))
                } else {
                    CollapsedView(palette: palette)
                        .transition(AnyTransition.asymmetric(
                            insertion: .opacity.combined(with: .scale(scale: 0.92)).animation(Motion.close.delay(0.1)),
                            removal: .opacity.animation(.easeOut(duration: 0.1))))
                }
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .clipShape(NotchShape(topRadius: 0, bottomRadius: expanded ? 32 : 11))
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
