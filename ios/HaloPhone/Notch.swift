import SwiftUI
import UIKit

/// Where the Dynamic Island sits, in screen points. Phones without one get a pill of the same
/// size at the top centre, where the notch is.
enum Island {
    static func exists(top: CGFloat) -> Bool { top >= 51 }

    static func rect(width: CGFloat, top: CGFloat) -> CGRect {
        let hasIsland = exists(top: top)
        let w: CGFloat = 126, h: CGFloat = hasIsland ? 37.33 : 30
        // The island sits 48 pt above the safe area's edge: 11 pt down where that is 59, 14 pt where it is 62.
        return CGRect(x: (width - w) / 2, y: hasIsland ? top - 48 : 4, width: w, height: h)
    }

    /// Closed, detailed: the black shape's wings either side of the island, and its chin.
    static let wing: CGFloat = 58, chin: CGFloat = 5
    /// With an intention to read on the right, both wings are wider.
    static let wideWing: CGFloat = 106
    static let traceGap: CGFloat = 1.5
}

/// The halo around the Dynamic Island, in the chosen style.
struct IslandStyleView: View {
    @EnvironmentObject var store: PhoneStore
    @EnvironmentObject var niyyah: NiyyahModel
    let island: CGRect

    var body: some View {
        let palette = store.steadyPalette
        ZStack(alignment: .topLeading) {
            switch store.islandStyle {
            case .detailed:
                wings(palette).transition(.opacity)
                DetailedClosed(palette: palette, island: island).transition(.opacity)
            case .minimal:
                MinimalClosed(palette: palette, island: island).transition(.opacity)
            case .rings:
                RingsClosed(palette: palette, island: island).transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .animation(Motion.slow, value: palette)
        .animation(Motion.slow, value: niyyah.session == nil)
        .animation(Motion.slow, value: store.isApproaching)
    }

    /// Detailed's black shape, a wing either side of the island and a chin under it, and its glow.
    private func wings(_ palette: Palette) -> some View {
        let flare: CGFloat = 7
        let size = CGSize(width: island.width + (niyyah.session == nil ? Island.wing : Island.wideWing) * 2 + flare * 2, height: island.maxY + Island.chin)
        let shape = NotchShape(topRadius: flare, bottomRadius: island.height / 2 + Island.chin)
        return ZStack(alignment: .top) {
            NotchGlow(shape: shape, size: size, color: palette.haloColor, radius: 8, drop: 3,
                      opacity: (store.isApproaching ? 0.15 : 0.07) + 0.5 * store.pulse)
            shape.fill(.black).frame(width: size.width, height: size.height)
        }
        .frame(maxWidth: .infinity, alignment: .top)
    }
}

/// The glow behind the notch: its own shape, blurred and dropped, cut out where the notch sits.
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
        .frame(width: size.width, height: size.height, alignment: .top)
        .opacity(opacity)
        .allowsHitTesting(false)
    }
}

/// The notch silhouette: flat top that flares into the screen's edge, rounded bottom corners.
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set { topRadius = newValue.first; bottomRadius = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let t = topRadius
        let b = min(bottomRadius, rect.height - t, (rect.width - 2 * t) / 2)
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.minX + t, y: rect.minY + t), control: CGPoint(x: rect.minX + t, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + t, y: rect.maxY - b))
        p.addQuadCurve(to: CGPoint(x: rect.minX + t + b, y: rect.maxY), control: CGPoint(x: rect.minX + t, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - t - b, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - t, y: rect.maxY - b), control: CGPoint(x: rect.maxX - t, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - t, y: rect.minY + t))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: rect.maxX - t, y: rect.minY))
        p.closeSubpath()
        return p
    }
}

// MARK: - Closed styles, around the island

/// Detailed: the prayer's name on the left wing, the time left on the right, and a 2 pt light
/// in the chin under the island that fills as the prayer passes. With a niyyah running, each
/// wing holds a pair.
struct DetailedClosed: View {
    @EnvironmentObject var store: PhoneStore
    @EnvironmentObject var niyyah: NiyyahModel
    let palette: Palette
    let island: CGRect

    var body: some View {
        let window = store.window(at: store.now)
        let accent = palette.light(for: window)
        let name = window?.title ?? "Locating"
        let time = window.map { store.countdown(to: $0.end) } ?? ""
        let left = window?.isWaiting == true ? "in \(time)" : time
        let reach = niyyah.session == nil ? Island.wing : Island.wideWing
        ZStack(alignment: .topLeading) {
            HStack(spacing: 0) {
                if let s = niyyah.session {
                    pair(name, left)
                    Color.clear.frame(width: island.width)
                    pair(s.title, store.countdown(to: s.end))
                } else {
                    wing(name)
                    Color.clear.frame(width: island.width)
                    wing(left, counts: true)
                }
            }
            .frame(height: island.height)
            .position(x: island.midX, y: island.midY)

            HStack(spacing: 8) {
                GlowBar(progress: window?.progress(at: store.now) ?? 0, color: accent, height: 2, trackOpacity: 0.12,
                        drop: 1.5, bloom: 0.85, pulse: store.pulse)
                if let p = niyyah.progress(at: store.now) { CandleBar(progress: p, height: 1.9, drop: 1.5, pulse: niyyah.pulse) }
            }
            .frame(width: island.width + reach * 2 - 24)
            .position(x: island.midX, y: island.maxY + Island.chin - 2.5)
        }
        .allowsHitTesting(false)
    }

    private func wing(_ text: String, counts: Bool = false) -> some View {
        Text(text)
            .font(HaloType.wing)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .foregroundStyle(.white.opacity(0.92))
            .contentTransition(counts ? .numericText(countsDown: true) : .opacity)
            .animation(Motion.standard, value: text)
            .padding(.horizontal, 2)
            .frame(width: Island.wing)
    }

    private func pair(_ title: String, _ time: String) -> some View {
        VStack(spacing: 0) {
            Text(title).font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundStyle(.white.opacity(0.95))
                .minimumScaleFactor(0.85)
            Text(time).font(.system(size: 11, weight: .medium, design: .rounded)).monospacedDigit()
                .foregroundStyle(.white.opacity(0.7)).contentTransition(.numericText(countsDown: true))
        }
        .lineLimit(1)
        .truncationMode(.tail)
        .animation(Motion.standard, value: time)
        .padding(.horizontal, 7)
        .frame(width: Island.wideWing)
    }
}

/// Minimal: the island as it is, with one line of light traced 1.5 pt outside it, filling from
/// its left end, along the bottom and up its right as the prayer passes. A niyyah runs an
/// amber line just outside.
struct MinimalClosed: View {
    @EnvironmentObject var store: PhoneStore
    @EnvironmentObject var niyyah: NiyyahModel
    let palette: Palette
    let island: CGRect
    @State private var shown: Double = -1

    var body: some View {
        let window = store.window(at: store.now)
        let progress = window?.progress(at: store.now) ?? 0
        let value = shown < 0 ? progress : shown
        let accent = palette.light(for: window)
        let gap = Island.traceGap
        let rect = island.insetBy(dx: -gap, dy: -gap)
        ZStack(alignment: .topLeading) {
            IslandTrace()
                .trim(from: 0, to: value)
                .stroke(accent, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                .shadow(color: accent.opacity(store.isApproaching ? 0.95 : 0.75), radius: 2.5)
                .shadow(color: accent.opacity(0.6), radius: 7)
                .overlay(PulseLight(shape: IslandTrace().stroke(style: StrokeStyle(lineWidth: 1.5, lineCap: .round)),
                                    color: accent, pulse: store.pulse))
                .frame(width: rect.width, height: rect.height)
                .position(x: rect.midX, y: rect.midY)
            if let p = niyyah.progress(at: store.now) {
                // The same line again in the candle's colour, just outside. It fades in from
                // nothing, so it starts as a line and never as a dot.
                let amber = Palette.niyyah.accentColor, out = gap + 3
                let outer = island.insetBy(dx: -out, dy: -out)
                IslandTrace().trim(from: 0, to: p)
                    .stroke(amber, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                    .shadow(color: amber.opacity(0.6), radius: 2)
                    .opacity(min(1, p / 0.03))
                    .frame(width: outer.width, height: outer.height)
                    .position(x: outer.midX, y: outer.midY)
                    .transition(.opacity)
            }
        }
        .onAppear { shown = progress }
        .onChange(of: progress) { _, new in GlowBar.advance(from: shown, to: new, animated: true) { shown = $0 } }
        .allowsHitTesting(false)
    }
}

/// Rings: beside the island, the prayer's ring closing as its time passes, and a running niyyah's
/// inside it, as Activity nests its own.
struct RingsClosed: View {
    @EnvironmentObject var store: PhoneStore
    @EnvironmentObject var niyyah: NiyyahModel
    let palette: Palette
    let island: CGRect

    static let size: CGFloat = 25

    var body: some View {
        let window = store.window(at: store.now)
        // Between the clock and the island; without an island, clear of the widest notch.
        let reach = island.minY > 8 ? island.width / 2 + 6 : 111
        HaloRings(prayer: window?.progress(at: store.now) ?? 0, color: palette.light(for: window),
                  niyyah: niyyah.progress(at: store.now), size: Self.size,
                  glow: (store.isApproaching ? 0.9 : 0.55) + 0.45 * store.pulse)
            .position(x: island.midX - reach - Self.size / 2, y: island.midY)
            .allowsHitTesting(false)
    }
}

/// One or two rings filling clockwise from the top, each over its own dim track.
struct HaloRings: View {
    let prayer: Double
    let color: Color
    var niyyah: Double?
    let size: CGFloat
    var glow = 0.55

    var body: some View {
        let line = size * 0.14
        ZStack {
            ring(prayer, color, line).frame(width: size - line, height: size - line)
            if let niyyah {
                let inner = size - line * 3 - size * 0.12
                ring(niyyah, Palette.niyyah.accentColor, line).frame(width: inner, height: inner)
                    .transition(.opacity)
            }
        }
        .frame(width: size, height: size)
    }

    private func ring(_ p: Double, _ c: Color, _ line: CGFloat) -> some View {
        ZStack {
            Circle().stroke(c.opacity(0.22), lineWidth: line)
            Circle().trim(from: 0, to: max(0.001, min(1, p)))
                .stroke(c, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: c.opacity(glow), radius: size * 0.1)
                .animation(Motion.slow, value: p)
        }
    }
}
