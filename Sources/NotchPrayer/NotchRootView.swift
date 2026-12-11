import AppKit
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
                    GlassNotchBase(shape: shape, tint: palette.hills[1].mix(palette.skyBottom, 0.45))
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

/// Real system Liquid Glass under the glass-fade style. AppKit's NSGlassEffectView blends
/// with whatever is behind the window (the desktop, other apps), which SwiftUI's in-window
/// glass can't do in a transparent panel, so the bottom of the notch is genuinely see-through.
/// Tinted with the scene's own colour so the skyline carries on into the glass.
struct GlassNotchBase: View {
    let shape: NotchShape
    let tint: RGB

    var body: some View {
        SystemGlass(topRadius: shape.topRadius, bottomRadius: shape.bottomRadius, tint: tint)
    }
}

struct SystemGlass: NSViewRepresentable {
    var topRadius: CGFloat
    var bottomRadius: CGFloat
    var tint: RGB

    func makeNSView(context: Context) -> GlassHostView { GlassHostView() }

    func updateNSView(_ view: GlassHostView, context: Context) {
        view.shape = NotchShape(topRadius: topRadius, bottomRadius: bottomRadius)
        view.setTint(NSColor(srgbRed: tint.r, green: tint.g, blue: tint.b, alpha: 0.38))
    }
}

/// Hosts the system glass and masks it to the notch outline (re-masked on every layout, so it
/// follows the open/close animation frame by frame).
final class GlassHostView: NSView {
    var shape = NotchShape(topRadius: 14, bottomRadius: 30) { didSet { needsLayout = true } }
    private let effect: NSView
    private let maskLayer = CAShapeLayer()

    override init(frame: NSRect) {
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.style = .clear
            glass.cornerRadius = 0
            effect = glass
        } else {
            let v = NSVisualEffectView()
            v.blendingMode = .behindWindow
            v.material = .hudWindow
            v.state = .active
            effect = v
        }
        super.init(frame: frame)
        wantsLayer = true
        addSubview(effect)
        layer?.mask = maskLayer
    }

    required init?(coder: NSCoder) { fatalError() }

    func setTint(_ color: NSColor) {
        if #available(macOS 26.0, *), let glass = effect as? NSGlassEffectView {
            glass.tintColor = color
        }
    }

    override func layout() {
        super.layout()
        effect.frame = bounds
        // NotchShape draws top-down; AppKit layers are bottom-up.
        var flip = CGAffineTransform(translationX: 0, y: bounds.height).scaledBy(x: 1, y: -1)
        let path = shape.path(in: bounds).cgPath
        maskLayer.frame = bounds
        maskLayer.path = path.copy(using: &flip)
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
