import SwiftUI

/// The three phrases said after each prayer, and the colour each one's water takes.
enum Dhikr: Int, CaseIterable {
    case subhanallah, alhamdulillah, allahuAkbar

    var arabic: String {
        switch self {
        case .subhanallah: "سُبْحَانَ ٱللَّٰهِ"
        case .alhamdulillah: "ٱلْحَمْدُ لِلَّٰهِ"
        case .allahuAkbar: "ٱللَّٰهُ أَكْبَرُ"
        }
    }

    var latin: String {
        switch self {
        case .subhanallah: "SubhanAllah"
        case .alhamdulillah: "Alhamdulillah"
        case .allahuAkbar: "Allahu Akbar"
        }
    }

    /// How the Arabic is said, sound by sound.
    var transliteration: String {
        switch self {
        case .subhanallah: "Subḥāna-llāh"
        case .alhamdulillah: "Al-ḥamdu li-llāh"
        case .allahuAkbar: "Allāhu akbar"
        }
    }

    var target: Int { self == .allahuAkbar ? 34 : 33 }
}

/// The count and every drop still in the air or rippling, with the times they land. The view
/// draws straight from it each frame; nothing here needs to publish per frame.
@MainActor
final class TasbihModel: ObservableObject {
    struct Drop { let id: Int; let x: CGFloat; let y0: CGFloat; let tapped: Double; let lands: Double; let round: Int }

    enum Mode: String { case afterSalah, free }

    @Published private(set) var count = 0
    @Published private(set) var round = 0
    @Published private(set) var finished = false
    @Published var mode: Mode = .afterSalah { didSet { reset() } }
    /// How each count feels: a drop landing, or the moon brightening.
    enum Feel { case drop, glow }
    var feel: Feel = .drop

    private(set) var drops: [Drop] = []
    /// Drops settled long ago, by round: only their number matters now, so a free count can run on forever.
    private var settled: [Int: Int] = [:]
    /// When each round filled, so its water can drain while the next begins.
    private var filledAt: [Int: Double] = [:]
    private var nextID = 0
    /// A full round rests a moment, so its last count is seen, before the next phrase fades in.
    private var resting = false

    static let gravity: CGFloat = 2600          // pt/s²
    private static let rest = 1.1

    var dhikr: Dhikr { Dhikr(rawValue: min(round, 2))! }
    var target: Int { dhikr.target }

    /// One tap: a drop falls from `x, y0` to the water's surface at `surface`.
    func tap(x: CGFloat, y0: CGFloat, surface: CGFloat, now: Double) {
        if finished { reset(); return }
        if resting { advance(); if finished { return } }
        let fall = Double(sqrt(2 * max(20, surface - y0) / Self.gravity))
        drops.append(Drop(id: nextID, x: x, y0: y0, tapped: now, lands: now + fall, round: round))
        nextID += 1
        count += 1
        let free = mode == .free, r = round
        let progress = min(1, Double(count) / (free ? 100 : Double(target)))
        let fills = !free && count >= target
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(fall * 1_000_000_000))
            switch self?.feel ?? .drop {
            case .drop: Haptics.droplet(progress: progress)
            case .glow: Haptics.glow(progress: progress)
            }
            guard fills else { return }
            self?.filledAt[r] = Date().timeIntervalSinceReferenceDate
            Haptics.roundDone()
        }
        if fills {
            resting = true
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(Self.rest * 1_000_000_000))
                guard let self, self.resting, self.round == r else { return }
                self.advance()
            }
        }
        for d in drops where now - d.lands > 3 { settled[d.round, default: 0] += 1 }
        drops.removeAll { now - $0.lands > 3 }
    }

    private func advance() {
        resting = false
        withAnimation(Motion.slow) {
            if round == 2 { finished = true } else { round += 1; count = 0 }
        }
    }

    func reset() {
        let now = Date().timeIntervalSinceReferenceDate
        shrinks = (growth(at: now), now)
        let from = level(at: now).shown
        count = 0; round = 0; finished = false; resting = false
        drops = []; settled = [:]; filledAt = [:]
        drained = from > 0.001 ? (from, now) : nil
    }

    /// The water left when you started again, and when: it drains rather than vanishing.
    private var drained: (Double, Double)?
    /// How far the moon had waxed when you started again, so it draws back rather than vanishing.
    private var shrinks: (from: Double, at: Double)?

    private func ease(_ x: Double) -> Double { let x = min(1, max(0, x)); return x * x * (3 - 2 * x) }

    /// How full the pool is (0…1) at a moment. `level` is the current round alone: each landed
    /// drop adds its share as it settles. `shown` is what the water draws: when a round fills, its
    /// water finishes rising, rests a breath, then eases down until it meets the next round rising,
    /// so the surface never jumps. Starting again drains the same way. A free count has no end, so
    /// its water rises ever more slowly and never fills.
    func level(at t: Double) -> (level: Double, shown: Double) {
        func fill(_ r: Int) -> Double {
            let n = drops.filter { $0.round == r }.reduce(Double(settled[r] ?? 0)) { $0 + ease((t - $1.lands) / 0.45) }
            return mode == .free ? 1 - exp(-n / 90) : min(1, n / Double(Dhikr(rawValue: min(r, 2))!.target))
        }
        let current = fill(round)
        var shown = current
        if round > 0 {
            let drain = filledAt[round - 1].map { ease((t - $0 - 0.7) / 1.8) } ?? 0
            shown = max(shown, fill(round - 1) * (1 - drain))
        }
        if let (from, at) = drained { shown = max(shown, from * (1 - ease((t - at) / 1.4))) }
        return (current, shown)
    }

    /// How far through the hundred, counting drops as they settle: the three rounds make one whole.
    func growth(at t: Double) -> Double {
        let level = level(at: t).level
        let before = Dhikr.allCases.prefix(round).reduce(0) { $0 + $1.target }
        var g = mode == .free ? level : min(1, (Double(before) + level * Double(target)) / 100)
        if let s = shrinks { g = max(g, s.from * (1 - ease((t - s.at) / 1.4))) }
        return g
    }
}

/// Tasbih, full screen: tap anywhere and a drop falls where you touched. The liquid rises
/// under the words as you count, leans and sloshes as you tilt the phone, and every drop sends
/// real ripples across it. Or the moon waxes.
struct TasbihScreen: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @EnvironmentObject var store: PhoneStore
    @EnvironmentObject var model: TasbihModel
    @StateObject private var tilt = Tilt()
    @StateObject private var sim = WaveSim()
    @AppStorage("tasbih.style") private var style: TasbihStyle = .water
    @State private var visible = false

    var body: some View {
        // The insets come from an outer reader that keeps the safe area; the screen itself runs edge to edge.
        GeometryReader { outer in
        let insets = outer.safeAreaInsets
        GeometryReader { g in
            let size = g.size
            let safeTop = insets.top
            ZStack(alignment: .topLeading) {
                TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !visible)) { tl in
                    let t = tl.date.timeIntervalSinceReferenceDate
                    art(t: t, size: size)
                }
                .ignoresSafeArea()

                header
                    .padding(.horizontal, 20)
                    .padding(.top, safeTop + 14)

                // A quiet shade under the count, so it reads over the brightest water.
                if style == .water {
                    LinearGradient(colors: [.black.opacity(0), .black.opacity(0.42)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 300)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .allowsHitTesting(false)
                }
                counter
                    .padding(.horizontal, 20)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, insets.bottom + 26)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .onAppear { demo(size) }
            .gesture(SpatialTapGesture().onEnded { e in
                let now = Date().timeIntervalSinceReferenceDate
                let surface = Fluid.surfaceY(level: model.level(at: now).shown, height: size.height)
                withAnimation(Motion.quick) {
                    model.tap(x: min(size.width - 24, max(24, e.location.x)), y0: min(surface - 60, e.location.y),
                              surface: surface, now: now)
                }
            })
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Tap anywhere to count")
            .accessibilityAction {
                let now = Date().timeIntervalSinceReferenceDate
                model.tap(x: size.width / 2, y0: size.height * 0.3, surface: size.height * 0.9, now: now)
            }
        }
        .ignoresSafeArea()
        }
        .onAppear { visible = true; tilt.start(); apply(style) }
        .onDisappear { visible = false; tilt.stop() }
        .onChange(of: style) { _, s in apply(s) }
    }

    @ViewBuilder private func art(t: Double, size: CGSize) -> some View {
        let palette = store.steadyPalette
        switch style {
        case .water:
            let _ = sim.step(to: t, drops: model.drops, width: size.width)
            FluidLayer(fluid: Fluid(model: model, sim: sim, t: t, size: size, lean: tilt.angle(at: t)), palette: palette)
        case .moon:
            MoonLayer(model: model, t: t, palette: palette)
        }
    }

    private func apply(_ s: TasbihStyle) {
        tilt.haptics = s == .water
        model.feel = s == .water ? .drop : .glow
    }

    /// `-HaloDemoTaps 21` on launch pours that many drops in (for screenshots).
    private func demo(_ size: CGSize) {
        if let s = UserDefaults.standard.string(forKey: "HaloTasbih").flatMap(TasbihStyle.init) { style = s }
        if UserDefaults.standard.bool(forKey: "HaloFree") { model.mode = .free }
        let n = UserDefaults.standard.integer(forKey: "HaloDemoTaps")
        guard n > 0, model.count == 0, model.round == 0 else { return }
        for i in 0..<n {
            let now = Date().timeIntervalSinceReferenceDate - 0.6 + Double(i) * 0.05
            model.tap(x: size.width * (0.2 + 0.6 * Double((i * 37) % 10) / 10), y0: size.height * 0.3,
                      surface: size.height * 0.8, now: now)
        }
        autoTap(size)
    }

    /// `-HaloAutoTap 8` then counts that many more, one every 0.45 s (for recording the motion).
    private func autoTap(_ size: CGSize) {
        let n = UserDefaults.standard.integer(forKey: "HaloAutoTap")
        guard n > 0 else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            for i in 0..<n {
                let now = Date().timeIntervalSinceReferenceDate
                let surface = Fluid.surfaceY(level: model.level(at: now).shown, height: size.height)
                withAnimation(Motion.quick) {
                    model.tap(x: size.width * (0.3 + 0.4 * Double((i * 37) % 10) / 10), y0: min(surface - 60, size.height * 0.28),
                              surface: surface, now: now)
                }
                try? await Task.sleep(nanoseconds: 450_000_000)
            }
        }
    }

    /// A small label, the phrase as the title, and the style control in glass.
    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.mode == .free ? "TASBIH" : "TASBIH · \(min(3, model.round + 1)) OF 3")
                    .font(.fit(12, .semibold))
                    .foregroundStyle(.white.opacity(0.6))
                    .contentTransition(.numericText())
                Phrase(id: title, alignment: .leading) {
                    Text(title).font(.fit(30, .bold)).foregroundStyle(.white)
                }
            }
            Spacer()
            controls
        }
    }

    private var title: String { model.mode == .free ? "Free count" : model.finished ? "Complete" : model.dhikr.latin }

    private var controls: some View {
        Menu {
            Picker("Style", selection: Binding(get: { style }, set: { s in
                Haptics.flip(); withAnimation(Motion.standard) { style = s }
            })) {
                ForEach(TasbihStyle.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
            Picker("Count", selection: Binding(get: { model.mode }, set: { m in
                Haptics.flip(); withAnimation(Motion.standard) { model.mode = m }
            })) {
                Text("After salah · 33 33 34").tag(TasbihModel.Mode.afterSalah)
                Text("Free count").tag(TasbihModel.Mode.free)
            }
            Button("Start again", systemImage: "arrow.counterclockwise") {
                Haptics.flip(); withAnimation(Motion.standard) { model.reset() }
            }
        } label: {
            Image(systemName: style.symbol)
                .font(.fit(17, .semibold))
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(GlassSurface(shape: Circle(), interactive: true))
                .contentTransition(.symbolEffect(.replace))
        }
        .accessibilityLabel("Tasbih style")
    }

    /// The phrase, the count large beneath it, and what it's out of. A free count is only its number.
    /// Every line keeps its height, so nothing moves as they change.
    private var counter: some View {
        VStack(spacing: 0) {
            if model.mode == .afterSalah {
                Phrase(id: model.dhikr, alignment: .center) {
                    // Apple's own Arabic, with the room above and below that its marks need.
                    VStack(spacing: 0) {
                        Text(model.dhikr.arabic)
                            .font(.fit(34, .medium, design: .default))
                            .foregroundStyle(.white)
                            .padding(.vertical, 6)
                        Text(model.dhikr.transliteration)
                            .font(.fit(17, .medium))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }
            }
            Text(model.finished ? "100" : "\(model.count)")
                .font(.system(size: 76, weight: .regular, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .contentTransition(.numericText(value: Double(model.count)))
                .minimumScaleFactor(0.5)
                .lineLimit(1)
            if model.mode == .afterSalah {
                Text(model.finished ? "complete" : "of \(model.target)")
                    .font(.fit(20, .regular))
                    .foregroundStyle(.white.opacity(0.6))
                    .contentTransition(.opacity)
                    .padding(.top, -4)
            }
            // At the largest text sizes the count needs the room.
            if typeSize < .xxLarge {
                Phrase(id: style, alignment: .center) {
                    VStack(spacing: 3) {
                        Text(style.note.text)
                            .font(.fit(13, .medium))
                            .foregroundStyle(.white.opacity(0.7))
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(style.note.source)
                            .font(.fit(12, .regular))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
                .padding(.top, 20)
            }
        }
        .frame(maxWidth: .infinity)
        .shadow(color: .black.opacity(0.3), radius: 6)
        .animation(Motion.standard, value: model.mode)
    }
}

/// Words that give way to others in place: the old fade as the new come up, and the space between
/// never moves.
private struct Phrase<ID: Hashable, Content: View>: View {
    let id: ID
    let alignment: Alignment
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack(alignment: alignment) { content().id(id).transition(.blurReplace) }
            .animation(Motion.slow, value: id)
    }
}
