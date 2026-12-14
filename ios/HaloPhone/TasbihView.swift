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

    var target: Int { self == .allahuAkbar ? 34 : 33 }

    var water: RGB {
        switch self {
        case .subhanallah: RGB(0x7FD3EA)
        case .alhamdulillah: RGB(0x9BE3B9)
        case .allahuAkbar: RGB(0xF4BE8C)
        }
    }
}

/// The count and every drop still in the air or rippling, with the times they land. The view
/// draws straight from it each frame; nothing here needs to publish per frame.
@MainActor
final class TasbihModel: ObservableObject {
    struct Drop { let id: Int; let x: CGFloat; let y0: CGFloat; let tapped: Double; let lands: Double; let round: Int
        /// Which of the hundred it is, from 0.
        let n: Int
    }

    enum Mode: String { case afterSalah, free }

    @Published private(set) var count = 0
    @Published private(set) var round = 0
    @Published private(set) var finished = false
    @Published var mode: Mode = .afterSalah { didSet { reset() } }
    /// How each count feels: a drop landing, a tree growing, or the moon brightening.
    enum Feel { case drop, rustle, glow }
    var feel: Feel = .drop

    private(set) var drops: [Drop] = []
    /// When each round filled, so its water can drain while the next begins.
    private(set) var filledAt: [Int: Double] = [:]
    private var nextID = 0

    static let gravity: CGFloat = 2600          // pt/s²

    var dhikr: Dhikr { mode == .free ? .subhanallah : Dhikr(rawValue: min(round, 2))! }
    var target: Int { mode == .free ? 100 : dhikr.target }

    /// One tap: a drop falls from `x, y0` to the water's surface at `surface`.
    func tap(x: CGFloat, y0: CGFloat, surface: CGFloat, now: Double) {
        if finished { reset(); return }
        let fall = Double(sqrt(2 * max(20, surface - y0) / Self.gravity))
        drops.append(Drop(id: nextID, x: x, y0: y0, tapped: now, lands: now + fall, round: round, n: counted))
        nextID += 1
        count += 1
        let progress = Double(count) / Double(target)
        let fills = count >= target
        let r = round
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(fall * 1_000_000_000))
            switch self?.feel ?? .drop {
            case .drop: Haptics.droplet(progress: progress)
            case .rustle: Haptics.rustle(progress: progress)
            case .glow: Haptics.glow(progress: progress)
            }
            if fills {
                self?.filledAt[r] = Date().timeIntervalSinceReferenceDate
                Haptics.roundDone()
            }
        }
        if fills {
            if mode == .free || round == 2 {
                if mode == .free { count = 0; round += 1 } else { finished = true }
            } else {
                round += 1
                count = 0
            }
        }
        drops.removeAll { now - $0.lands > 3 && $0.round < round - 1 }
    }

    /// How many of this hundred have been counted.
    private var counted: Int {
        mode == .free ? count : count + Dhikr.allCases.prefix(round).reduce(0) { $0 + $1.target }
    }

    func reset() {
        let now = Date().timeIntervalSinceReferenceDate
        shrinks = (growth(at: now), now)
        let from = level(at: now).shown
        count = 0; round = 0; finished = false
        drops = []; filledAt = [:]
        drained = from > 0.001 ? (from, now) : nil
    }

    /// The water left when you started again, and when: it drains rather than vanishing.
    private var drained: (Double, Double)?
    /// How far it had grown when you started again, so what grew draws back rather than vanishing.
    private(set) var shrinks: (from: Double, at: Double)?

    /// How full the pool is (0…1) at a moment. `level` is the current round alone: each landed
    /// drop adds its share as it settles. `shown` is what the liquid draws: when a round fills, its
    /// water finishes rising, rests a breath, then eases down until it meets the next round rising,
    /// so the surface never jumps. Starting again drains the same way.
    func level(at t: Double) -> (level: Double, shown: Double) {
        func settled(_ d: Drop) -> Double {
            let x = min(1, max(0, (t - d.lands) / 0.45))
            return x * x * (3 - 2 * x)
        }
        func ease(_ x: Double) -> Double { let x = min(1, max(0, x)); return x * x * (3 - 2 * x) }
        func fill(_ r: Int, _ target: Int) -> Double {
            min(1, drops.filter { $0.round == r }.reduce(0) { $0 + settled($1) } / Double(target))
        }
        let current = fill(round, target)
        var shown = current
        if round > 0 {
            let prevTarget = mode == .free ? 100 : Dhikr(rawValue: min(round - 1, 2))!.target
            let prev = fill(round - 1, prevTarget)
            let drain = filledAt[round - 1].map { ease((t - $0 - 0.7) / 1.8) } ?? 0
            shown = max(shown, prev * (1 - drain))
        }
        if let (from, at) = drained {
            shown = max(shown, from * (1 - ease((t - at) / 1.4)))
        }
        return (current, shown)
    }
}

/// Tasbih, full screen: tap anywhere and a drop falls where you touched. The liquid rises
/// under the words as you count, leans and sloshes as you tilt the phone, and every drop sends
/// real ripples across it. Or a tree grows, wheat ripens, the moon waxes.
struct TasbihScreen: View {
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
                Color.black
                TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !visible)) { tl in
                    let t = tl.date.timeIntervalSinceReferenceDate
                    art(t: t, size: size)
                }
                .ignoresSafeArea()

                header
                    .padding(.horizontal, 20)
                    .padding(.top, safeTop + 14)

                // A quiet shade under the count, so it reads over the brightest water.
                if style.isLiquid {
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
        let fluid = Fluid(model: model, sim: sim, t: t, size: size, lean: style.isLiquid ? tilt.angle(at: t) : 0, style: style.fluid)
        let _ = sim.step(to: t, drops: model.drops, width: size.width)
        switch style {
        case .water, .frosted, .ember:
            FluidLayer(fluid: fluid)
        case .olive, .palm, .sidr:
            TreeLayer(model: model, style: style, t: t)
        case .wheat:
            WheatLayer(model: model, t: t)
        case .moon:
            MoonLayer(model: model, t: t)
        }
    }

    private func apply(_ s: TasbihStyle) {
        tilt.haptics = s.isLiquid
        model.feel = s.isLiquid ? .drop : s == .moon ? .glow : .rustle
    }

    /// `-HaloDemoTaps 21` on launch pours that many drops in (for screenshots).
    private func demo(_ size: CGSize) {
        if let s = UserDefaults.standard.string(forKey: "HaloTasbih").flatMap(TasbihStyle.init) { style = s }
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

    /// As Find My: a small label, the phrase as the title, and the style control in glass.
    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.mode == .free ? "TASBIH" : "TASBIH · ROUND \(min(3, model.round + 1)) OF 3")
                    .font(.fit(12, .semibold))
                    .foregroundStyle(.white.opacity(0.6))
                    .contentTransition(.numericText())
                Text(model.finished ? "Complete" : model.dhikr.latin)
                    .font(.fit(30, .bold))
                    .foregroundStyle(.white)
                    .contentTransition(.opacity)
            }
            Spacer()
            controls
        }
        .shadow(color: .black.opacity(0.4), radius: 6)
        .animation(Motion.standard, value: model.dhikr)
        .animation(Motion.standard, value: model.finished)
    }

    private var controls: some View {
        Menu {
            Picker("Style", selection: Binding(get: { style }, set: { s in
                Haptics.flip(); withAnimation(Motion.standard) { style = s }
            })) {
                Section("Light that fills") {
                    ForEach([TasbihStyle.water, .frosted, .ember]) { Label($0.title, systemImage: $0.symbol).tag($0) }
                }
                Section("Things that grow") {
                    ForEach([TasbihStyle.olive, .palm, .sidr, .wheat]) { Label($0.title, systemImage: $0.symbol).tag($0) }
                }
                Section("The night") {
                    Label(TasbihStyle.moon.title, systemImage: TasbihStyle.moon.symbol).tag(TasbihStyle.moon)
                }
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

    /// As on Qibla: the count large and centred, what it's out of beneath, then the words. Every
    /// line keeps its height, so nothing above or below moves as they change.
    private var counter: some View {
        VStack(spacing: 0) {
            Text(model.finished ? "100" : "\(model.count)")
                .font(.system(size: 76, weight: .regular))
                .monospacedDigit()
                .foregroundStyle(.white)
                .contentTransition(.numericText(value: Double(model.count)))
            Text(model.finished ? "complete" : "of \(model.target)")
                .font(.fit(22, .regular))
                .foregroundStyle(.white.opacity(0.6))
                .contentTransition(.opacity)
            Text(model.finished ? "ٱلْحَمْدُ لِلَّٰهِ" : model.dhikr.arabic)
                .font(.fit(32, .regular))
                .foregroundStyle(.white.opacity(0.95))
                .frame(minHeight: 48)
                .id(model.dhikr)
                .transition(.opacity)
                .padding(.top, 6)
            VStack(spacing: 2) {
                Text(style.note.text)
                    .font(.fit(13, .medium))
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 8)
                Text(style.note.source)
                    .font(.fit(12, .regular))
                    .foregroundStyle(.white.opacity(0.6))
            }
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
        .shadow(color: .black.opacity(0.45), radius: 3, y: 1)
        .shadow(color: .black.opacity(0.3), radius: 12)
        .animation(Motion.standard, value: model.dhikr)
        .animation(Motion.standard, value: style)
    }
}
