import SwiftUI
import UIKit

/// Where the Dynamic Island sits, in screen points. Phones without one get a pill of the same
/// size at the top centre, where the notch is.
enum Island {
    static func rect(width: CGFloat, top: CGFloat) -> CGRect {
        let hasIsland = top >= 51
        let w: CGFloat = 126, h: CGFloat = hasIsland ? 37.33 : 30
        // The island sits 48 pt above the safe area's edge: 11 pt down where that is 59, 14 pt where it is 62.
        return CGRect(x: (width - w) / 2, y: hasIsland ? top - 48 : 4, width: w, height: h)
    }

    /// Closed, detailed: the black shape's wings either side of the island, and its chin.
    static let wing: CGFloat = 58, chin: CGFloat = 5
    static let traceGap: CGFloat = 1.5
    static let capsuleWidth: CGFloat = 3, capsuleGap: CGFloat = 5
}

/// The open notch's measures on iPhone: the Mac's, with a taller scene.
enum PanelMetrics {
    static let header: CGFloat = 42
    static let scene: CGFloat = 150
    static let cards: CGFloat = 57
    static let inset: CGFloat = 8

    static func topRow(_ island: CGRect) -> CGFloat { island.maxY + 6 }
    static func height(_ island: CGRect) -> CGFloat { topRow(island) + 8 + header + 4 + scene + 8 + cards + 14 }
}

/// Halo on iPhone: the open notch, grown from the Dynamic Island, over black. Close it (tap the
/// island, swipe the notch up, or scroll) and it shrinks back into the island in the chosen
/// closed style; a prayer's arrival opens it for 9 s, as on the Mac.
struct HaloRoot: View {
    @EnvironmentObject var store: PhoneStore
    @EnvironmentObject var scrub: ScrubModel
    @EnvironmentObject var niyyah: NiyyahModel
    @State private var open = true
    /// Opened by an arrival rather than by hand: it closes itself again.
    @State private var openedForArrival = false
    @State private var showPlace = false

    var body: some View {
        // The safe area comes from SwiftUI: asking UIKit for it mid-layout makes a cycle that stops updates.
        GeometryReader { outer in page(top: outer.safeAreaInsets.top) }
            .environment(\.colorScheme, .dark)
            .onChange(of: store.arrival) { _, a in
                if a != nil && !open { openedForArrival = true; setOpen(true, haptic: false) }
                if a == nil && openedForArrival { openedForArrival = false; setOpen(false) }
            }
            .onChange(of: niyyah.finishedAt) { _, f in
                if f != nil { niyyah.isShowing = true; if !open { setOpen(true) } }
            }
            .sheet(isPresented: $showPlace) { PlaceSheet().presentationDetents([.medium, .large]) }
    }

    private func page(top: CGFloat) -> some View {
        GeometryReader { g in
            let width = g.size.width
            let island = Island.rect(width: width, top: top)
            let panel = CGSize(width: width - PanelMetrics.inset * 2, height: PanelMetrics.height(island))
            ZStack(alignment: .top) {
                Color.black

                ScrollViewReader { reader in
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        // Pulling down at the top opens the notch; scrolling away closes it.
                        GeometryReader { s in
                            Color.clear.preference(key: ScrollTop.self, value: s.frame(in: .named("page")).minY)
                        }
                        .frame(height: 0)
                        BelowNotch(showPlace: $showPlace)
                            .padding(.horizontal, 14)
                            .padding(.top, (open ? panel.height : island.maxY + Island.chin) + 26)
                            .padding(.bottom, 40)
                    }
                }
                .coordinateSpace(name: "page")
                .onPreferenceChange(ScrollTop.self) { y in
                    if open && y < -28 { setOpen(false) }
                    if !open && y > 70 { setOpen(true) }
                }
                .onAppear {
                    // `-HaloClosed YES` closes the notch; `-HaloScroll tasbih|sunnah|qibla|halo` shows that card.
                    let d = UserDefaults.standard
                    if d.bool(forKey: "HaloClosed") { open = false }
                    if let target = d.string(forKey: "HaloScroll") {
                        open = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { reader.scrollTo(target, anchor: .center) }
                    }
                }
                }

                // Cards scrolling up fade into the black before they reach the island.
                LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.72),
                                       .init(color: .black.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
                    .frame(height: island.maxY + 44)
                    .allowsHitTesting(false)

                NotchView(open: open, island: island, panel: panel, showPlace: $showPlace)
                    .gesture(DragGesture(minimumDistance: 20).onEnded { v in
                        if open && v.translation.height < -30 { setOpen(false) }
                        if !open && v.translation.height > 20 { setOpen(true) }
                    })

                // The island itself: a tap opens or closes the notch.
                Color.clear
                    .frame(width: island.width + 40, height: island.maxY + 8)
                    .contentShape(Rectangle())
                    .onTapGesture { setOpen(!open) }
            }
            // The open notch's flares reach past the screen: keep everything centred on the island.
            .frame(width: width, height: g.size.height, alignment: .top)
            .animation(open ? Motion.open : Motion.close, value: open)
        }
        .ignoresSafeArea()
        .statusBarHidden()
    }

    private func setOpen(_ value: Bool, haptic: Bool = true) {
        guard value != open else { return }
        if value && haptic { Haptics.open() }
        if !value { scrub.release() }
        open = value
    }
}

private struct ScrollTop: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// The notch itself: its glow, the black shape, the sky inside it when open, and either the
/// open view or the closed one around the island.
struct NotchView: View {
    @EnvironmentObject var store: PhoneStore
    @EnvironmentObject var scrub: ScrubModel
    @EnvironmentObject var niyyah: NiyyahModel
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let open: Bool
    let island: CGRect
    let panel: CGSize
    @Binding var showPlace: Bool

    var body: some View {
        let style = store.islandStyle
        let bare = !open && style != .detailed
        let steady = store.steadyPalette
        let showsNiyyah = open && niyyah.isShowing && store.arrival == nil
        let prayerPalette = scrub.time.map(store.palette) ?? steady
        let palette = showsNiyyah ? .niyyah(warmth: niyyah.warmth) : prayerPalette
        let high = contrast == .increased

        let size: CGSize = open ? panel
            : bare ? island.size
            : CGSize(width: island.width + Island.wing * 2, height: island.maxY + Island.chin)
        let top: CGFloat = bare ? island.minY : 0
        let flare: CGFloat = open ? 14 : (bare ? 0 : 7)
        let radius: CGFloat = open ? 30 : (bare ? island.height / 2 : island.height / 2 + Island.chin)
        let shape = NotchShape(topRadius: flare, bottomRadius: radius, pill: bare)
        let outer = CGSize(width: size.width + flare * 2, height: size.height)
        let glow = (open ? 0.34 : (bare ? 0 : (store.isApproaching ? 0.15 : 0.07)))
            + (bare ? 0 : 0.5) * store.pulse + (showsNiyyah ? 0.4 * niyyah.heat : 0)

        ZStack(alignment: .top) {
            NotchGlow(shape: shape, size: outer, color: palette.haloColor, radius: open ? 13 : 8, drop: open ? 5 : 3,
                      opacity: glow)

            ZStack {
                shape.fill(Color.black)
                if open {
                    SkyBackground(palette: palette, notchHeight: island.maxY, reduceTransparency: reduceTransparency,
                                  highContrast: high)
                        .padding(.horizontal, flare)
                        .transition(Motion.reveal)
                }
            }
            .frame(width: outer.width, height: outer.height)
            .clipShape(shape)
            .overlay {
                shape.stroke(Color.white.opacity(high ? 0.8 : 0.12), lineWidth: high ? 1.5 : 0.75)
                    .mask(LinearGradient(colors: [.clear, .white], startPoint: .top, endPoint: .center))
                    .opacity(open ? 1 : 0)
            }

            ZStack(alignment: .top) {
                if open {
                    OpenPanel(palette: palette, prayerPalette: prayerPalette, showsNiyyah: showsNiyyah, island: island,
                              size: panel, showPlace: $showPlace)
                        .frame(width: panel.width, height: panel.height, alignment: .top)
                        .transition(Motion.reveal)
                }
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .clipShape(NotchShape(topRadius: 0, bottomRadius: radius, pill: bare))
        }
        .frame(width: outer.width, height: outer.height, alignment: .top)
        .offset(y: top)
        .frame(maxWidth: .infinity, alignment: .top)
        .overlay(alignment: .top) {
            // The closed styles sit just outside the island and glow past it: never clipped.
            ZStack(alignment: .topLeading) {
                if !open {
                    switch style {
                    case .detailed: DetailedClosed(palette: steady, island: island)
                    case .minimal: MinimalClosed(palette: steady, island: island)
                    case .tiny: TinyClosed(palette: steady, island: island)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .transition(Motion.collapsedLayer)
        }
        .animation(Motion.slow, value: steady)
        .animation(Motion.standard, value: showsNiyyah)
        .animation(Motion.slow, value: store.isApproaching)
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
    /// Closed to the island itself: a pill, rounded top and bottom.
    var pill = false

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set { topRadius = newValue.first; bottomRadius = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        if pill { return Capsule().path(in: rect) }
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
        ZStack(alignment: .topLeading) {
            HStack(spacing: 0) {
                if let s = niyyah.session {
                    pair(name, left)
                    Color.clear.frame(width: island.width)
                    pair(s.text.isEmpty ? "Niyyah" : s.text, store.countdown(to: s.end))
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
            .frame(width: island.width + Island.wing * 2 - 24)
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
            Text(title).font(.system(size: 9.5, weight: .semibold, design: .rounded)).foregroundStyle(.white.opacity(0.95))
                .minimumScaleFactor(0.85)
            Text(time).font(.system(size: 9, weight: .medium, design: .rounded)).monospacedDigit()
                .foregroundStyle(.white.opacity(0.7)).contentTransition(.numericText(countsDown: true))
        }
        .lineLimit(1)
        .truncationMode(.tail)
        .animation(Motion.standard, value: time)
        .padding(.leading, 5).padding(.trailing, 4)
        .frame(width: Island.wing)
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
                let outer = island.insetBy(dx: -(gap + 2.25), dy: -(gap + 2.25))
                ZStack {
                    IslandTrace().trim(from: 0, to: p)
                        .stroke(Palette.lavaRim, style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
                        .shadow(color: Palette.niyyah.accentColor.opacity(0.8), radius: 2.5)
                        .shadow(color: Palette.niyyah.accentColor.opacity(0.6), radius: 7)
                    IslandTrace().trim(from: 0, to: p)
                        .stroke(Palette.lavaCore, style: StrokeStyle(lineWidth: 0.5, lineCap: .round))
                }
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

/// Tiny: one capsule of light 5 pt right of the island, two thirds its height, filling from the
/// bottom; it breathes in the last ten minutes.
struct TinyClosed: View {
    @EnvironmentObject var store: PhoneStore
    @EnvironmentObject var niyyah: NiyyahModel
    let palette: Palette
    let island: CGRect

    var body: some View {
        let window = store.window(at: store.now)
        let h = island.height * 2 / 3
        ZStack(alignment: .topLeading) {
            LightCapsule(progress: window?.progress(at: store.now) ?? 0, color: palette.light(for: window),
                         width: Island.capsuleWidth, breathing: store.isApproaching, pulse: store.pulse, rise: store.pulseRise)
                .frame(height: h)
                .position(x: island.maxX + Island.capsuleGap + Island.capsuleWidth / 2, y: island.midY)
            if let p = niyyah.progress(at: store.now) {
                LightCapsule(progress: p, color: Palette.niyyah.accentColor, width: 2.4, pulse: niyyah.pulse, core: true)
                    .frame(height: h)
                    .position(x: island.maxX + Island.capsuleGap * 2 + Island.capsuleWidth + 1.2, y: island.midY)
                    .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
    }
}
