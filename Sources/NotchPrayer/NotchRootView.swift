import AppKit
import SwiftUI

struct NotchRootView: View {
    @EnvironmentObject var store: PrayerStore
    @EnvironmentObject var state: NotchState
    @EnvironmentObject var scrub: ScrubModel
    @EnvironmentObject var niyyah: NiyyahModel
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let expanded = state.isExpanded
        let bare = state.isBare && !expanded
        let size = expanded ? state.expandedSize : state.collapsedSize
        let flare: CGFloat = expanded ? 14 : (bare ? 0 : 7)
        let radius: CGFloat = expanded ? NotchState.openRadius : (bare ? 12 : NotchState.closedRadius)
        let high = contrast == .increased
        // While scrubbing, the whole notch takes on the colours of the moment under the cursor.
        // Outside a scrub the colours step once a minute, not every second: a colour change
        // re-renders the blurred glow and the sky, which kept the GPU busy all day for no
        // visible difference.
        let minute = Date(timeIntervalSinceReferenceDate: (store.now.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
        let steady = store.palette(at: minute)
        // A prayer's arrival takes the notch, whatever was showing.
        let showsNiyyah = expanded && niyyah.isShowing && !state.isArrival
        let prayerPalette = scrub.time.map(store.palette) ?? steady
        let palette = showsNiyyah ? .niyyah(warmth: niyyah.warmth) : prayerPalette
        let shape = NotchShape(topRadius: flare, bottomRadius: radius)
        let glassStyle = state.glassFade && !reduceTransparency && !high
        let glassFade = expanded && glassStyle
        let outer = CGSize(width: size.width + flare * 2, height: size.height)

        ZStack(alignment: .top) {
            // The soft glow behind the notch. It is the notch's own shape, blurred, laid out in
            // the same frame and changed in the same animation, so it grows and shrinks exactly
            // with the window instead of trailing it.
            // Tinted from the time of day: the accent leaning toward the low sky, so it sits
            // with the scene instead of matching it exactly.
            NotchGlow(shape: shape, size: outer, color: palette.accent.mix(palette.skyBottom, 0.35).color,
                      radius: expanded ? 13 : 8, drop: expanded ? 5 : 3,
                      opacity: (expanded ? 0.34 : (bare ? 0 : (store.isApproaching ? 0.15 : 0.07)))
                          + (bare ? 0 : 0.5) * store.pulse + (showsNiyyah ? 0.4 * niyyah.heat : 0))

            ZStack {
                // Kept in place while closed (hidden), not inserted on open: an inserted view gets
                // its final size at once, and the system blur is cut by the window server, so it
                // would flash the whole open outline before the notch had grown into it.
                if glassStyle {
                    GlassNotchBase(shape: shape, tint: palette.hills[1].mix(palette.skyBottom, 0.45),
                                   visible: expanded)
                        // Switched to solid, the glass stays until the sky has closed over it.
                        .transition(.asymmetric(insertion: .identity,
                                                removal: .opacity.animation(Motion.quick.delay(Motion.standardTime))))
                }
                ZStack {
                    // In the minimal and tiny styles the closed notch is just the hardware notch: nothing drawn.
                    shape.fill(Color.black).opacity(bare ? 0 : 1)
                    if expanded {
                        SkyBackground(palette: palette, notchHeight: state.notchSize.height,
                                      reduceTransparency: reduceTransparency, highContrast: high)
                            .padding(.horizontal, flare)
                            .clipShape(shape)
                            .transition(Motion.reveal)
                    }
                }
                // From the horizon down, the sky dissolves into the glass beneath. Solid fades an
                // opaque layer over the same gradient rather than swapping the gradient's stops:
                // switched to all-white stops while open, the mask left the sky narrower than the
                // outline, with a black strip down one side.
                .mask {
                    ZStack {
                        LinearGradient(stops: [.init(color: .white, location: 0), .init(color: .white, location: 0.46),
                                               .init(color: .white.opacity(0.6), location: 0.56),
                                               .init(color: .white.opacity(0.22), location: 0.7),
                                               .init(color: .clear, location: 0.84)],
                                       startPoint: .top, endPoint: .bottom)
                        Color.white.opacity(glassFade ? 0 : 1)
                    }
                }
            }
            .frame(width: outer.width, height: outer.height)
            // Clipped here, on the layer that is always present, so the glass grows with the
            // outline: inserted on open, it would otherwise appear at full size at once.
            .clipShape(shape)
            .overlay {
                // A quiet light edge along the bottom of the open notch. Always present and
                // faded rather than inserted, so it grows with the outline instead of drawing
                // the full open outline on the first frame.
                shape
                    .stroke(Color.white.opacity(high ? 0.8 : 0.12), lineWidth: high ? 1.5 : 0.75)
                    .mask(LinearGradient(colors: [.clear, .white], startPoint: .top, endPoint: .center))
                    .opacity(expanded ? 1 : 0)
            }

            ZStack(alignment: .top) {
                if expanded {
                    // Laid out at its final size from the first frame; the growing outline
                    // uncovers it, so the open is one motion instead of a squeeze then a fill.
                    // The clip sits on the container below: a view that is just being inserted
                    // gets its final frame at once, so a clip of its own would not grow.
                    ExpandedView(palette: palette, prayerPalette: prayerPalette, glassFade: glassFade, showsNiyyah: showsNiyyah)
                        .frame(width: state.expandedSize.width, height: state.expandedSize.height, alignment: .top)
                        .transition(Motion.reveal)
                }
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .clipShape(NotchShape(topRadius: 0, bottomRadius: radius))

            // The closed views are never clipped: the progress bar and the minimal line sit just
            // outside the hardware notch and glow past its outline, so a clip to the notch shape
            // would cut them away.
            ZStack(alignment: .top) {
                if !expanded && !state.hasNotch {
                    FlatLineView(palette: palette).transition(Motion.collapsedLayer)
                } else if !expanded {
                    switch state.closedStyle {
                    case .detailed:
                        // Stepped aside for the menu bar: the wings fade and the black shrinks to
                        // the hardware notch. Faded, never swapped for another view, so nothing
                        // can be left behind mid-transition.
                        CollapsedView(palette: palette)
                            .opacity(state.wingsAside ? 0 : 1)
                            // Out quickly; back only once the black has grown under them again.
                            .animation(state.wingsAside ? Motion.quick : Motion.standard.delay(0.15), value: state.wingsAside)
                            .transition(Motion.collapsedLayer)
                    case .minimal: MinimalCollapsedView(palette: palette).transition(Motion.collapsedLayer)
                    case .tiny: TinyCollapsedView(palette: palette).transition(Motion.collapsedLayer)
                    }
                }
            }
            .frame(width: size.width, height: size.height, alignment: .top)
        }
        .frame(width: NotchController.canvas.width, height: NotchController.canvas.height, alignment: .top)
        .coordinateSpace(name: "canvas")
        // Each minute's small step in colour, and the bigger one when the place changes, fades.
        // Between steps nothing runs.
        .animation(Motion.slow, value: steady)
        .animation(Motion.standard, value: showsNiyyah)
        .animation(Motion.slow, value: store.isApproaching)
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

/// The frosted glass under the open notch (the Frosted Glass style), tinted with the scene's
/// own colour so the skyline carries on into the glass.
struct GlassNotchBase: View {
    @EnvironmentObject var state: NotchState
    let shape: NotchShape
    let tint: RGB
    var visible = true

    /// The closed outline the glass grows from. Not `isBare`: the wings stepping aside for the
    /// menu bar mustn't rebuild the (hidden) glass.
    private var closedBare: Bool { state.closedStyle != .detailed || !state.hasNotch }

    var body: some View {
        ZStack {
            SystemGlass(closed: NotchShape(topRadius: closedBare ? 0 : 7, bottomRadius: closedBare ? 12 : NotchState.closedRadius),
                        open: NotchShape(topRadius: 14, bottomRadius: NotchState.openRadius),
                        closedHeight: state.collapsedSize.height, openHeight: state.expandedSize.height,
                        visible: visible)
            if visible {
                // The scene's colour carries on down through the frost, so it never settles
                // into grey: strongest just under the skyline, still clearly tinted at the rim.
                LinearGradient(stops: [
                    .init(color: tint.color.opacity(0.55), location: 0.40),
                    .init(color: tint.color.opacity(0.36), location: 0.70),
                    .init(color: tint.color.opacity(0.24), location: 1.0),
                ], startPoint: .top, endPoint: .bottom)
                .clipShape(shape)
                .transition(Motion.reveal)
            }
        }
        .allowsHitTesting(false)
    }
}

struct SystemGlass: NSViewRepresentable {
    /// The outlines at both ends of the open/close. The view's frame animates frame by frame,
    /// but updateNSView only ever sees the final outline, so the frost's own mask works out
    /// the in-between outline from its height. Masked with the final outline instead, its
    /// corners stuck out past the growing notch and broke up the glow around them.
    var closed: NotchShape
    var open: NotchShape
    var closedHeight: CGFloat
    var openHeight: CGFloat
    var visible = true

    func makeNSView(context: Context) -> GlassHostView {
        let v = GlassHostView()
        v.alphaValue = visible ? 1 : 0
        return v
    }

    func updateNSView(_ view: GlassHostView, context: Context) {
        // Shown at once on open (the growing outline uncovers it); faded out on close.
        if visible != (view.alphaValue > 0.5) {
            if visible {
                view.alphaValue = 1
            } else {
                NSAnimationContext.runAnimationGroup { $0.duration = Motion.quickTime; view.animator().alphaValue = 0 }
            }
        }
        view.setOutlines(closed: closed, open: open, closedHeight: closedHeight, openHeight: openHeight)
    }
}

/// Hosts the frosted glass under the open notch.
///
/// NSVisualEffectView blurring what's behind the window (WindowServer does the work,
/// so it costs the app nothing), cut to the exact notch outline with `maskImage`. That keeps
/// the corners identical to the notch's own curves; a plain rounded rect never matched them.
/// `maskImage` is applied by the window server, unlike a CALayer mask, so the blur still sees
/// past the window.
final class GlassHostView: NSView {
    private var outlines = (closed: NotchShape(topRadius: 0, bottomRadius: 12), open: NotchShape(topRadius: 14, bottomRadius: NotchState.openRadius),
                            closedHeight: CGFloat(32), openHeight: CGFloat(300))

    /// Lays out again only when an outline actually changed, not on every SwiftUI update.
    func setOutlines(closed: NotchShape, open: NotchShape, closedHeight: CGFloat, openHeight: CGFloat) {
        let o = outlines
        guard closed.topRadius != o.closed.topRadius || closed.bottomRadius != o.closed.bottomRadius
                || open.topRadius != o.open.topRadius || open.bottomRadius != o.open.bottomRadius
                || closedHeight != o.closedHeight || openHeight != o.openHeight else { return }
        outlines = (closed, open, closedHeight, openHeight)
        needsLayout = true
    }
    /// The outline for the current height: where the frame is between closed and open.
    private var shape: NotchShape {
        let o = outlines
        let span = o.openHeight - o.closedHeight
        let t = span > 0 ? min(1, max(0, (bounds.height - o.closedHeight) / span)) : 1
        return NotchShape(topRadius: o.closed.topRadius + (o.open.topRadius - o.closed.topRadius) * t,
                          bottomRadius: o.closed.bottomRadius + (o.open.bottomRadius - o.closed.bottomRadius) * t)
    }
    /// The strong frost. It fades out toward the bottom over `light`.
    private let effect = GlassHostView.material()
    /// A light blur under the whole outline. Where the strong frost fades out, this is what
    /// shows: two blurs of the same backdrop mixed read as one blur getting gradually weaker,
    /// where fading a single blur out over nothing mixes in the sharp backdrop (a double image).
    private let light = GlassHostView.material()
    private var maskedSize: CGSize = .zero
    private var maskedShape = NotchShape(topRadius: -1, bottomRadius: -1)

    /// Where the frost starts fading (fraction of the open height): where the sky starts
    /// dissolving into the glass. It is gone by the bottom edge.
    static let fadeStart: CGFloat = 0.46
    /// Blur radius of the light layer, in points (the system's own is about 30).
    static let lightRadius = 5.0

    private static func material() -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.blendingMode = .behindWindow
        v.material = .hudWindow
        v.state = .active
        v.appearance = NSAppearance(named: .darkAqua)
        return v
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        addSubview(light)
        addSubview(effect)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isOpaque: Bool { false }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        needsLayout = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let v = effect
        v.frame = bounds
        light.frame = bounds
        // Rebuilt only when the size or outline changes (during the open animation).
        if bounds.size != maskedSize || shape.topRadius != maskedShape.topRadius
            || shape.bottomRadius != maskedShape.bottomRadius {
            maskedSize = bounds.size; maskedShape = shape
            let s = shape, size = bounds.size
            let fade = Self.fadeStart * outlines.openHeight
            let ok = size.width > 0 && size.height > 0
            // The light layer: the whole outline.
            light.maskImage = ok ? NSImage(size: size, flipped: true) { rect in
                guard let cg = NSGraphicsContext.current?.cgContext else { return false }
                cg.addPath(s.path(in: rect).cgPath); cg.setFillColor(.black); cg.fillPath()
                return true
            } : nil
            // The strong frost: full under the sky, fading out to nothing at the bottom edge
            // of the open notch (measured against the open height, so the fade doesn't move
            // while the notch grows).
            let openH = outlines.openHeight
            v.maskImage = ok ? NSImage(size: size, flipped: true) { rect in
                guard let cg = NSGraphicsContext.current?.cgContext,
                      let gradient = CGGradient(colorSpace: CGColorSpaceCreateDeviceGray(),
                                                colorComponents: [0, 1, 0, 1, 0, 0],
                                                locations: [0, fade / openH, 1], count: 3) else { return false }
                cg.addPath(s.path(in: rect).cgPath); cg.clip()
                cg.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: openH),
                                      options: [.drawsAfterEndLocation])
                return true
            } : nil
        }
        lighten()
    }

    // MARK: Light blur

    /// How much of the material's own dark tint the light layer keeps (the scene tint on top
    /// still carries the colour down).
    static let lightTint: Float = 0.4

    /// Turns the light layer's blur down. NSVisualEffectView has no public radius, so this
    /// reaches the backdrop layer it draws with, lowers its blur filter's radius, neutralises
    /// the saturation boost and thins the material's dark tint, so it stays see-through.
    /// Checked on every layout and appearance change, in case AppKit rebuilds or resets the
    /// layers. If the layer or filter isn't there (a future macOS), falls back to the least
    /// frosted public material.
    private func lighten() {
        guard window != nil, let root = light.layer else { return }
        guard let backdrop = Self.find(in: root, where: { NSStringFromClass(type(of: $0)).contains("Backdrop") }) else {
            fallBack()
            return
        }
        var touchedBlur = false
        for f in (backdrop.filters ?? []) {
            guard let filter = f as? NSObject, let name = filter.value(forKey: "name") as? String else { continue }
            let kind = name.lowercased()
            if kind.contains("blur") {
                touchedBlur = true
                if (filter.value(forKey: "inputRadius") as? NSNumber)?.doubleValue != Self.lightRadius {
                    backdrop.setValue(Self.lightRadius, forKeyPath: "filters.\(name).inputRadius")
                }
            } else if kind.contains("saturate") {
                if (filter.value(forKey: "inputAmount") as? NSNumber)?.doubleValue != 1 {
                    backdrop.setValue(1.0, forKeyPath: "filters.\(name).inputAmount")
                }
            }
        }
        // The material's tint: the plain filled layers beside the backdrop.
        for layer in backdrop.superlayer?.sublayers ?? [] where layer !== backdrop
            && type(of: layer) == CALayer.self && layer.backgroundColor != nil
            && layer.compositingFilter == nil && layer.opacity != Self.lightTint {
            layer.opacity = Self.lightTint
        }
        if !touchedBlur { fallBack() }
    }

    private func fallBack() {
        guard light.material != .underWindowBackground else { return }
        light.material = .underWindowBackground
    }

    private static func find(in layer: CALayer, where match: (CALayer) -> Bool) -> CALayer? {
        if match(layer) { return layer }
        for sub in layer.sublayers ?? [] { if let hit = find(in: sub, where: match) { return hit } }
        return nil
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
