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
                                        .init(color: .white.opacity(0.35), location: 0.54),
                                        .init(color: .clear, location: 0.64)]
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
    @EnvironmentObject var backdrop: GlassBackdrop
    @EnvironmentObject var state: NotchState
    let shape: NotchShape
    let tint: RGB

    var body: some View {
        if let image = backdrop.image {
            RefractedGlass(image: image, shape: shape, tint: tint.color,
                           full: CGSize(width: state.expandedSize.width + 28, height: state.expandedSize.height))
        } else {
            SystemGlass(topRadius: shape.topRadius, bottomRadius: shape.bottomRadius, tint: tint)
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
    var topRadius: CGFloat
    var bottomRadius: CGFloat
    var tint: RGB

    func makeNSView(context: Context) -> GlassHostView { GlassHostView() }

    func updateNSView(_ view: GlassHostView, context: Context) {
        view.shape = NotchShape(topRadius: topRadius, bottomRadius: bottomRadius)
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

/// Hosts the system glass under the bottom of the open notch.
///
/// No CALayer mask here on purpose: a mask (or group opacity) makes Core Animation render the
/// glass offscreen, and an offscreen backdrop can't see past the window, so it comes out as a
/// flat, opaque tint. Instead the glass is a plain rounded rectangle sized to the notch body
/// (inside the top flares) and covering only the lower part; its rounded top corners sit
/// behind the opaque sky, so the visible edge is the notch's own bottom outline.
///
/// `defaults write com.weeklybuild.notchprayer glassBackend classic` swaps in the older
/// NSVisualEffectView (behind-window blur) for comparison.
final class GlassHostView: NSView {
    var shape = NotchShape(topRadius: 14, bottomRadius: 30) { didSet { needsLayout = true } }
    /// Fraction of the height, from the bottom, the glass covers. The sky is opaque down to
    /// 46% from the top, so starting at 40% keeps the glass's top corners hidden.
    private let coverage: CGFloat = 0.6
    private let effect: NSView

    override init(frame: NSRect) {
        let classic = UserDefaults.standard.string(forKey: "glassBackend") == "classic"
        if #available(macOS 26.0, *), !classic {
            let glass = NSGlassEffectView()
            glass.style = .clear
            effect = glass
        } else {
            let v = NSVisualEffectView()
            v.blendingMode = .behindWindow
            v.material = .hudWindow
            v.state = .active
            v.wantsLayer = true
            effect = v
        }
        super.init(frame: frame)
        // No layer-level effects on this view or the glass: see the note above.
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
        let t = shape.topRadius
        let r = min(shape.bottomRadius, bounds.height * coverage / 2)
        let rect = NSRect(x: t, y: 0, width: max(0, bounds.width - t * 2), height: bounds.height * coverage)
        effect.frame = rect
        if #available(macOS 26.0, *), let glass = effect as? NSGlassEffectView {
            glass.cornerRadius = r
        } else if let v = effect as? NSVisualEffectView {
            v.layer?.cornerRadius = r
            v.layer?.cornerCurve = .continuous
            v.layer?.masksToBounds = true
        }
        if GlassDebug.on {
            print("glass frame: \(rect.integral) in \(bounds.size) radius=\(r) window.isOpaque=\(window?.isOpaque ?? true)")
            fflush(stdout)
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
