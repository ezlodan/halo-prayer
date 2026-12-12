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
        let radius: CGFloat = expanded ? 30 : (minimal ? 12 : NotchState.closedRadius)
        let high = contrast == .increased
        // While scrubbing, the whole notch takes on the colours of the moment under the cursor.
        // Outside a scrub the colours step once a minute, not every second: a colour change
        // re-renders the blurred glow and the sky, which kept the GPU busy all day for no
        // visible difference.
        let minute = Date(timeIntervalSinceReferenceDate: (store.now.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
        let palette = store.palette(at: scrub.time ?? minute)
        let shape = NotchShape(topRadius: flare, bottomRadius: radius)
        let glassStyle = state.glassFade && !reduceTransparency && !high
        let glassFade = expanded && glassStyle
        let _ = GlassDebug.log(expanded: expanded, style: state.glassFade,
                               reduceTransparency: reduceTransparency, highContrast: high)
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
                // Kept in place while closed (hidden), not inserted on open: an inserted view gets
                // its final size at once, and the system blur is cut by the window server, so it
                // would flash the whole open outline before the notch had grown into it.
                if glassStyle {
                    GlassNotchBase(shape: shape, tint: palette.hills[1].mix(palette.skyBottom, 0.45),
                                   visible: expanded)
                }
                ZStack {
                    // In the minimal style the closed notch is just the hardware notch: nothing drawn.
                    shape.fill(Color.black).opacity(minimal ? 0 : 1)
                    if expanded {
                        SkyBackground(palette: palette, notchHeight: state.notchSize.height,
                                      reduceTransparency: reduceTransparency, highContrast: high)
                            .padding(.horizontal, flare)
                            .clipShape(shape)
                            .transition(Motion.reveal)
                    }
                }
                // From the horizon down, the sky dissolves into the glass beneath.
                .mask(LinearGradient(stops: glassFade
                                     ? [.init(color: .white, location: 0), .init(color: .white, location: 0.46),
                                        .init(color: .white.opacity(0.6), location: 0.56),
                                        .init(color: .white.opacity(0.22), location: 0.7),
                                        .init(color: .clear, location: 0.84)]
                                     : [.init(color: .white, location: 0), .init(color: .white, location: 1)],
                                     startPoint: .top, endPoint: .bottom))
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
                    ExpandedView(palette: palette, glassFade: glassFade)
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
                if minimal {
                    MinimalCollapsedView(palette: palette)
                        .transition(Motion.collapsedLayer)
                } else if !expanded {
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
    @EnvironmentObject var backdrop: GlassBackdrop
    @EnvironmentObject var state: NotchState
    let shape: NotchShape
    let tint: RGB
    var visible = true

    var body: some View {
        if let image = backdrop.image {
            if visible {
                RefractedGlass(image: image, shape: shape, tint: tint.color,
                               full: CGSize(width: state.expandedSize.width + 28, height: state.expandedSize.height))
                    .transition(Motion.reveal)
            }
        } else {
            ZStack {
                SystemGlass(closed: NotchShape(topRadius: state.minimal ? 0 : 7, bottomRadius: state.minimal ? 12 : NotchState.closedRadius),
                            open: NotchShape(topRadius: 14, bottomRadius: 30),
                            closedHeight: state.collapsedSize.height, openHeight: state.expandedSize.height,
                            tint: tint, visible: visible)
                if visible {
                // The scene's colour carries on down through the frost, so it never settles
                // into grey: strongest just under the skyline, still clearly tinted at the rim.
                LinearGradient(stops: [
                    .init(color: tint.color.opacity(0.62), location: 0.40),
                    .init(color: tint.color.opacity(0.42), location: 0.70),
                    .init(color: tint.color.opacity(0.34), location: 1.0),
                ], startPoint: .top, endPoint: .bottom)
                .clipShape(shape)
                .transition(Motion.reveal)
                }
            }
            .allowsHitTesting(false)
        }
    }
}

/// The custom glass: the live, lens-bent view of what's behind the notch (see GlassBackdrop),
/// with the scene's colour washed in toward the bottom and light catching the rim.
struct RefractedGlass: View {
    let image: CGImage
    let shape: NotchShape
    let tint: Color
    /// The fully open notch's size, which is what the capture covers.
    let full: CGSize

    var body: some View {
        // Fills whatever size the (animating) notch is, with the capture pinned to the top centre.
        Color.clear.overlay(alignment: .top) {
          ZStack(alignment: .top) {
            Image(decorative: image, scale: CGFloat(image.width) / max(1, full.width))
                .resizable()
                .frame(width: full.width, height: full.height)
            // Frosted glass catches a little light; the clear part below is just tinted.
            LinearGradient(stops: [
                .init(color: .white.opacity(0.07), location: 0.45),
                .init(color: .white.opacity(0.05), location: 0.62),
                .init(color: .white.opacity(0), location: 0.76),
            ], startPoint: .top, endPoint: .bottom)
            .frame(width: full.width, height: full.height)
            // The scene's colour carries on into the glass, evenly.
            tint.opacity(0.16)
                .frame(width: full.width, height: full.height)
          }
        }
        .clipShape(shape)
        .overlay {
            // Specular rim along the lower edge, brightest at the bends.
            shape.stroke(LinearGradient(colors: [.white.opacity(0.05), .white.opacity(0.6), .white.opacity(0.18),
                                                 .white.opacity(0.6), .white.opacity(0.05)],
                                        startPoint: .leading, endPoint: .trailing), lineWidth: 1)
                .mask(LinearGradient(colors: [.clear, .white], startPoint: UnitPoint(x: 0.5, y: 0.45), endPoint: .bottom))
            // Light gathering inside the thick edge.
            shape.stroke(.white.opacity(0.22), lineWidth: 5)
                .blur(radius: 4)
                .clipShape(shape)
                .mask(LinearGradient(colors: [.clear, .white], startPoint: UnitPoint(x: 0.5, y: 0.5), endPoint: .bottom))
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
    var tint: RGB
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
                NSAnimationContext.runAnimationGroup { $0.duration = 0.16; view.animator().alphaValue = 0 }
            }
        }
        view.outlines = (closed, open, closedHeight, openHeight)
        view.setTint(NSColor(srgbRed: tint.r, green: tint.g, blue: tint.b, alpha: 0.22))
    }
}

/// `--glass-debug`: prints why the glass is or isn't drawn, and what kind of glass it is.
enum GlassDebug {
    static let on = CommandLine.arguments.contains("--glass-debug")
    @MainActor private static var last = ""
    @MainActor static func log(expanded: Bool, style: Bool, reduceTransparency: Bool, highContrast: Bool) {
        guard on else { return }
        let line = "glass: expanded=\(expanded) style=\(style) reduceTransparency=\(reduceTransparency) increaseContrast=\(highContrast)"
        if line != last { last = line; print(line); fflush(stdout) }
    }
}

/// Hosts the frosted glass under the open notch.
///
/// Default: NSVisualEffectView blurring what's behind the window (WindowServer does the work,
/// so it costs the app nothing), cut to the exact notch outline with `maskImage`. That keeps
/// the corners identical to the notch's own curves; a plain rounded rect never matched them.
/// `maskImage` is applied by the window server, unlike a CALayer mask, so the blur still sees
/// past the window.
///
/// `defaults write com.weeklybuild.notchprayer glassBackend liquid` uses Apple's
/// NSGlassEffectView instead (rounded rect, unmasked, for comparison).
final class GlassHostView: NSView {
    var outlines = (closed: NotchShape(topRadius: 0, bottomRadius: 12), open: NotchShape(topRadius: 14, bottomRadius: 30),
                    closedHeight: CGFloat(32), openHeight: CGFloat(300)) { didSet { needsLayout = true } }
    /// The outline for the current height: where the frame is between closed and open.
    private var shape: NotchShape {
        let o = outlines
        let span = o.openHeight - o.closedHeight
        let t = span > 0 ? min(1, max(0, (bounds.height - o.closedHeight) / span)) : 1
        return NotchShape(topRadius: o.closed.topRadius + (o.open.topRadius - o.closed.topRadius) * t,
                          bottomRadius: o.closed.bottomRadius + (o.open.bottomRadius - o.closed.bottomRadius) * t)
    }
    private let effect: NSView
    private var maskedSize: CGSize = .zero
    private var maskedShape = NotchShape(topRadius: -1, bottomRadius: -1)

    private static var liquid: Bool { UserDefaults.standard.string(forKey: "glassBackend") == "liquid" }

    override init(frame: NSRect) {
        if #available(macOS 26.0, *), Self.liquid {
            let glass = NSGlassEffectView()
            glass.style = .regular
            effect = glass
        } else {
            let v = NSVisualEffectView()
            v.blendingMode = .behindWindow
            v.material = .hudWindow
            v.state = .active
            v.appearance = NSAppearance(named: .darkAqua)
            effect = v
        }
        super.init(frame: frame)
        addSubview(effect)
        if GlassDebug.on { print("glass view: \(type(of: effect))"); fflush(stdout) }
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isOpaque: Bool { false }

    func setTint(_ color: NSColor) {
        if #available(macOS 26.0, *), let glass = effect as? NSGlassEffectView {
            glass.tintColor = color
        }
    }

    override func layout() {
        super.layout()
        if #available(macOS 26.0, *), let glass = effect as? NSGlassEffectView {
            let t = shape.topRadius
            glass.frame = NSRect(x: t, y: 0, width: max(0, bounds.width - t * 2), height: bounds.height)
            glass.cornerRadius = shape.bottomRadius
        } else if let v = effect as? NSVisualEffectView {
            v.frame = bounds
            // Rebuilt only when the size or outline changes (during the open animation).
            if bounds.size != maskedSize || shape.topRadius != maskedShape.topRadius
                || shape.bottomRadius != maskedShape.bottomRadius {
                maskedSize = bounds.size; maskedShape = shape
                let s = shape, size = bounds.size
                v.maskImage = size.width > 0 && size.height > 0
                    ? NSImage(size: size, flipped: true) { rect in
                        NSColor.black.setFill()
                        let path = s.path(in: rect).cgPath
                        guard let cg = NSGraphicsContext.current?.cgContext else { return false }
                        cg.addPath(path); cg.fillPath()
                        return true
                    }
                    : nil
            }
        }
        if GlassDebug.on {
            print("glass frame: \(effect.frame.integral) in \(bounds.size)"); fflush(stdout)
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
