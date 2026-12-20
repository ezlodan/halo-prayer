import SwiftUI

/// Closed state: the current prayer's name on the left wing, countdown on the right, and a glowing
/// progress line in a thin strip under the notch.
struct CollapsedView: View {
    @EnvironmentObject var store: PrayerStore
    @EnvironmentObject var state: NotchState
    @EnvironmentObject var niyyah: NiyyahModel
    let palette: Palette

    var body: some View {
        // The current prayer, the time left in it, and a bar that fills as it passes. While a
        // niyyah runs they share the notch: the prayer on the left, the niyyah on the right.
        let window = store.window(at: store.now)
        let accent = palette.light(for: window)
        let name = window?.title ?? "Locating"
        let left = window.map { store.countdown(to: $0.end) } ?? ""
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                if let session = niyyah.session, state.hasNiyyah {
                    switch state.fast {
                    case .suhoor: pair("Suhoor", "ends in \(left)")
                    case .iftar: pair("Iftar", "in \(left)")
                    case nil: pair(name, left)
                    }
                    Color.clear.frame(width: state.notchSize.width)
                    pair(session.text.isEmpty ? "Niyyah" : session.text, store.countdown(to: session.end), trailingSide: true)
                } else {
                    // "Suhoor ends in | 41m" and "Iftar in | 2h 14m", read across the notch.
                    switch state.fast {
                    case .suhoor: pair("Suhoor", "ends in")
                    case .iftar: wing("Iftar in")
                    case nil: wing(name)
                    }
                    Color.clear.frame(width: state.notchSize.width)
                    wing(left, counts: true)
                }
            }
            .offset(y: NotchState.textDrop)
            .frame(height: state.notchSize.height)

            // Sits low in the strip (the line 1 pt above the bottom edge) and glows downward,
            // so none of its light is lost behind the hardware notch above it.
            HStack(spacing: 8) {
                GlowBar(progress: window?.progress(at: store.now) ?? 0, color: accent, height: 2, drop: 1.5, bloom: 0.85,
                        pulse: store.pulse)
                if state.hasNiyyah, let progress = niyyah.progress(at: store.now) {
                    CandleBar(progress: progress, drop: 1.5, pulse: niyyah.pulse)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: NotchState.chin, alignment: .bottom)
        }
    }

    private func wing(_ text: String, counts: Bool = false) -> some View {
        Text(text)
            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .foregroundStyle(.white.opacity(0.92))
            .contentTransition(counts ? .numericText(countsDown: true) : .opacity)
            .animation(Motion.standard, value: text)
            .padding(.horizontal, 2)
            .frame(width: NotchState.wing)
    }

    /// Two lights share the notch at its usual width: each wing then has what it is over how
    /// long is left.
    /// The right-hand pair sits a little further out, clear of the notch's rounded corner.
    private func pair(_ title: String, _ time: String, trailingSide: Bool = false) -> some View {
        VStack(spacing: 0) {
            Text(title)
                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.95))
                .minimumScaleFactor(0.85)
                .contentTransition(.opacity)
            Text(time)
                .font(.system(size: 9, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.7))
                .contentTransition(.numericText(countsDown: true))
                .minimumScaleFactor(0.8)
        }
        .lineLimit(1)
        .truncationMode(.tail)
        .animation(Motion.standard, value: time)
        .padding(.leading, trailingSide ? 9 : 5)
        .padding(.trailing, trailingSide ? 1 : 4)
        .frame(width: NotchState.wing)
    }
}

/// A thin progress line with a bright head. It glides, also when a new prayer fills it again;
/// only while the sun is being moved does it follow directly.
struct GlowBar: View {
    let progress: Double
    let color: Color
    var height: CGFloat = 3
    var trackOpacity: Double = 0.12
    var animated = true
    /// Pushes the glow below the line instead of evenly around it.
    var drop: CGFloat = 0
    /// Strength of the wide outer glow (0 = none).
    var bloom: Double = 0
    /// The whole line lighting up for a moment.
    var pulse: Double = 0
    @ViewState private var shown: Double = -1

    var body: some View {
        GeometryReader { g in
            let value = shown < 0 ? progress : shown
            let w = max(height, g.size.width * value)
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(trackOpacity))
                Capsule()
                    .fill(LinearGradient(colors: [color.opacity(0.6), color],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: w)
                    .shadow(color: color.opacity(0.6), radius: drop > 0 ? 3 : 4, y: drop)
                    // A wider, softer bloom so the line reads as lit, not just coloured.
                    .shadow(color: color.opacity(bloom), radius: 9, y: drop * 2)
                PulseLight(shape: Capsule(), color: color, pulse: pulse)
                Circle()
                    .fill(.white)
                    .frame(width: height * 2, height: height * 2)
                    .shadow(color: color.opacity(0.9), radius: drop > 0 ? 3 : 4, y: drop)
                    .offset(x: w - height)
            }
            .frame(height: height)
            .frame(maxHeight: .infinity, alignment: .center)
        }
        .frame(height: height * 2)
        .onAppear { shown = progress }
        .onChange(of: progress) { _, new in GlowBar.advance(from: shown, to: new, animated: animated) { shown = $0 } }
    }

    /// The bar moves only when the change is big enough to see (about a pixel), then glides
    /// there. A prayer window lasts hours, so that's a short glide every several seconds,
    /// instead of a one-second animation restarting every second, which kept the screen
    /// redrawing 60 times a second and cost ~11% CPU while closed.
    static func advance(from shown: Double, to new: Double, animated: Bool, set: (Double) -> Void) {
        let delta = abs(new - shown)
        if shown >= 0 && delta < 0.002 { return }
        if animated && shown >= 0 {
            withAnimation(Motion.slow) { set(new) }
        } else {
            var t = Transaction(); t.disablesAnimations = true
            withTransaction(t) { set(new) }
        }
    }
}

/// Minimal closed state: the hardware notch as it is, with only a thin glowing line that
/// starts at its far left, runs down and around the bottom, and up the right side as the
/// current prayer's time passes. Only the filled part is drawn, so only it glows.
struct MinimalCollapsedView: View {
    @EnvironmentObject var store: PrayerStore
    @EnvironmentObject var niyyah: NiyyahModel
    @EnvironmentObject var state: NotchState
    let palette: Palette
    @ViewState private var shown: Double = -1

    var body: some View {
        let window = store.window(at: store.now)
        let progress = window?.progress(at: store.now) ?? 0
        let value = shown < 0 ? progress : shown
        let accent = palette.light(for: window)
        let gap = NotchState.traceGap
        NotchTrace(bottomRadius: 10 + gap)
            .trim(from: 0, to: value)
            .stroke(accent, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            .shadow(color: accent.opacity(store.isApproaching ? 0.95 : 0.75), radius: 2.5)
            .shadow(color: accent.opacity(0.6), radius: 7)
            .overlay(PulseLight(shape: NotchTrace(bottomRadius: 10 + gap).stroke(style: StrokeStyle(lineWidth: 1.5, lineCap: .round)),
                                color: accent, pulse: store.pulse))
            .padding(.horizontal, -gap)
            .padding(.bottom, -gap)
            .onAppear { shown = progress }
            .onChange(of: progress) { _, new in GlowBar.advance(from: shown, to: new, animated: true) { shown = $0 } }
            .overlay {
                if let progress = niyyah.progress(at: store.now) {
                    CandleTrace(progress: progress, pulse: niyyah.pulse).transition(.opacity)
                }
            }
            .allowsHitTesting(false)
    }
}

/// Tiny closed state: the hardware notch as it is, with one small capsule of light just to its
/// right that fills from the bottom as the prayer's time passes.
struct TinyCollapsedView: View {
    @EnvironmentObject var store: PrayerStore
    @EnvironmentObject var niyyah: NiyyahModel
    @EnvironmentObject var state: NotchState
    let palette: Palette

    var body: some View {
        LightCapsule(progress: store.window(at: store.now)?.progress(at: store.now) ?? 0, color: palette.light(for: store.window(at: store.now)),
                     width: NotchState.capsuleWidth, breathing: store.isApproaching,
                     pulse: store.pulse, rise: store.pulseRise)
            .overlay(alignment: .trailing) {
                if let progress = niyyah.progress(at: store.now) {
                    LightCapsule(progress: progress, color: Palette.niyyah.accentColor, width: 2.4,
                                 pulse: niyyah.pulse, rise: niyyah.pulseRise, core: true)
                        .offset(x: NotchState.capsuleWidth + 3)
                        .transition(.opacity)
                }
            }
            .frame(height: state.notchSize.height * 2 / 3)
            .frame(height: state.notchSize.height)
            .frame(width: state.notchSize.width, alignment: .trailing)
            .offset(x: NotchState.capsuleGap + NotchState.capsuleWidth)
            .allowsHitTesting(false)
    }
}

/// A small upright capsule that fills from the bottom, glowing like the minimal line.
struct LightCapsule: View {
    let progress: Double
    let color: Color
    let width: CGFloat
    /// Slowly dims and brightens: the last ten minutes.
    var breathing = false
    var still = false
    var pulse: Double = 0
    var rise: Double = 1
    /// The niyyah's deep orange inside a warm rim.
    var core = false
    @ViewState private var shown: Double = -1

    var body: some View {
        GeometryReader { g in
            let value = shown < 0 || still ? progress : shown
            ZStack(alignment: .bottom) {
                // Dark under light, so the empty part reads on any menu bar.
                Capsule().fill(.black.opacity(0.25))
                Capsule().fill(.white.opacity(0.36))
                Breathing(active: breathing) {
                    Capsule()
                        .fill(core ? Palette.lavaRim : color)
                        .overlay { if core { Capsule().fill(Palette.lavaCore).padding(width * 0.28) } }
                        .frame(height: max(width, g.size.height * value))
                        .shadow(color: color.opacity(0.75), radius: 2.5)
                        .shadow(color: color.opacity(0.6), radius: 7)
                }
                // Emptied by the new prayer, it fills with light once, from the bottom.
                PulseLight(shape: Capsule(), color: color, pulse: pulse)
                    .frame(height: max(width, g.size.height * rise))
            }
        }
        .frame(width: width)
        .onAppear { shown = progress }
        .onChange(of: progress) { _, new in GlowBar.advance(from: shown, to: new, animated: new > shown - 0.5) { shown = $0 } }
    }
}

/// The pulse's light on a progress line: the whole line, bright, with a wide halo. Nothing at rest.
struct PulseLight<S: Shape>: View {
    let shape: S
    let color: Color
    let pulse: Double

    var body: some View {
        shape.fill(color)
            .shadow(color: color, radius: 4)
            .shadow(color: color.opacity(0.9), radius: 12)
            .shadow(color: color.opacity(0.6), radius: 22)
            .opacity(pulse)
    }
}

/// Breathes its content slowly while `active`, at a low frame rate; otherwise draws nothing extra.
struct Breathing<Content: View>: View {
    let active: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        if active {
            TimelineView(.animation(minimumInterval: 1.0 / 15)) { tl in
                content().opacity(0.725 + 0.275 * cos(tl.date.timeIntervalSinceReferenceDate * 2 * .pi / 4))
            }
        } else {
            content()
        }
    }
}

/// The notch outline as one open line: from the top of the left side, down, round the bottom
/// corners, and up the right side. Trimmed from 0 it fills left to right.
struct NotchTrace: Shape {
    var bottomRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        let r = min(bottomRadius, rect.height, rect.width / 2)
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - r))
        p.addQuadCurve(to: CGPoint(x: rect.minX + r, y: rect.maxY),
                       control: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - r, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY - r),
                       control: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        return p
    }
}

/// Closed, on a Mac without a notch: no black shape over the menu bar, only a short line of light
/// along the screen's top edge that fills as the prayer passes. Push the pointer to the top
/// edge over it to open Halo.
struct FlatLineView: View {
    @EnvironmentObject var store: PrayerStore
    @EnvironmentObject var niyyah: NiyyahModel
    let palette: Palette

    static let width: CGFloat = 132

    var body: some View {
        let window = store.window(at: store.now)
        VStack(spacing: 3) {
            GlowBar(progress: window?.progress(at: store.now) ?? 0, color: palette.light(for: window),
                    height: 2, trackOpacity: 0.22, drop: 1.5, bloom: 0.6, pulse: store.pulse)
            if let progress = niyyah.progress(at: store.now) {
                CandleBar(progress: progress, drop: 1.5, pulse: niyyah.pulse).transition(.opacity)
            }
        }
        .frame(width: Self.width)
        .padding(.top, 1)
        .frame(maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(false)
    }
}
