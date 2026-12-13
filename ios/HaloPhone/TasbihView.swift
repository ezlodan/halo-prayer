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
    struct Drop { let id: Int; let x: CGFloat; let y0: CGFloat; let tapped: Double; let lands: Double; let round: Int }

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
        drops.append(Drop(id: nextID, x: x, y0: y0, tapped: now, lands: now + fall, round: round))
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

    func reset() {
        count = 0; round = 0; finished = false
        drops = []; filledAt = [:]
    }

    /// How full the pool is (0…1) at a moment: each landed drop of the current round adds its
    /// share as it settles; a filled round drains away after a breath.
    func level(at t: Double) -> (level: Double, draining: Double) {
        func settled(_ d: Drop) -> Double {
            let x = min(1, max(0, (t - d.lands) / 0.45))
            return x * x * (3 - 2 * x)
        }
        let showing = round
        let current = drops.filter { $0.round == showing }.reduce(0) { $0 + settled($1) } / Double(target)
        var draining = 0.0
        if showing > 0, let filled = filledAt[showing - 1] {
            let x = min(1, max(0, (t - filled - 0.8) / 1.3))
            draining = 1 - x * x * (3 - 2 * x)
        } else if showing > 0 {
            draining = 1                       // the last drop of the round is still falling
        }
        return (min(1, current), draining)
    }
}

/// Tasbih as liquid, in a card of its own. Each tap lets a drop fall where you touched; the
/// liquid rises, frosting the count behind it like glass, and leans as you tilt the phone.
/// Classic water walks through the colours of the day as the hundred fill; Ember is the
/// niyyah's molten light.
struct TasbihCard: View {
    @EnvironmentObject var store: PhoneStore
    @EnvironmentObject var model: TasbihModel
    @StateObject private var tilt = Tilt()
    @AppStorage("tasbih.style") private var style: TasbihStyle = .classic
    @State private var visible = false
    static let height: CGFloat = 340
    private static let spawnY: CGFloat = 64

    var body: some View {
        let accent = store.steadyPalette.accentColor
        GeometryReader { g in
            let size = g.size
            ZStack(alignment: .top) {
                TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !visible)) { tl in
                    let t = tl.date.timeIntervalSinceReferenceDate
                    let fluid = Fluid(model: model, t: t, size: size, lean: style.isLiquid ? tilt.angle(at: t) : 0,
                                      style: style.fluid)
                    let c = fluid.colours(level: model.level(at: t).level)
                    switch style {
                    case .classic, .ember: FluidLayer(fluid: fluid)
                    case .olive, .palm, .sidr: TreeLayer(model: model, style: style, t: t, colour: c.surface, glow: c.glow)
                    case .wheat: WheatLayer(model: model, t: t, colour: c.surface, glow: c.glow)
                    case .moon: MoonLayer(model: model, t: t, glow: c.glow)
                    }
                }

                if style.isLiquid {
                    // The count floats over the liquid, lit from below as it rises.
                    counter
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.top, 30)
                        .shadow(color: .black.opacity(0.55), radius: 3, y: 1)
                        .shadow(color: .black.opacity(0.35), radius: 10)
                        .allowsHitTesting(false)
                } else {
                    VStack(spacing: 0) {
                        Spacer()
                        compactCounter
                    }
                    .padding(.bottom, 16)
                }

                SectionTitle(symbol: style.symbol, title: "Tasbih", trailing: nil,
                             accent: style == .ember ? Palette.niyyah.accentColor : accent) {
                    controls
                }
                .padding(16)
            }
            .contentShape(Rectangle())
            .onAppear { demo(size) }
            .gesture(SpatialTapGesture().onEnded { e in
                let now = Date().timeIntervalSinceReferenceDate
                let surface = Fluid.surfaceY(level: model.level(at: now).level, height: size.height)
                withAnimation(Motion.quick) {
                    model.tap(x: min(size.width - 20, max(20, e.location.x)), y0: min(Self.spawnY, e.location.y),
                              surface: surface, now: now)
                }
            })
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Tap to count")
            .accessibilityAction {
                let now = Date().timeIntervalSinceReferenceDate
                model.tap(x: size.width / 2, y0: Self.spawnY, surface: size.height * 0.9, now: now)
            }
        }
        .frame(height: Self.height)
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .card()
        .onAppear { visible = true; tilt.start(); apply(style) }
        .onChange(of: style) { _, s in apply(s) }
        .onDisappear { visible = false; tilt.stop() }
    }

    private func apply(_ s: TasbihStyle) {
        tilt.haptics = s.isLiquid
        model.feel = s.isLiquid ? .drop : s == .moon || s == .ember ? .glow : .rustle
    }

    /// `-HaloDemoTaps 21` on launch pours that many drops in (for screenshots).
    private func demo(_ size: CGSize) {
        let n = UserDefaults.standard.integer(forKey: "HaloDemoTaps")
        guard n > 0, model.count == 0, model.round == 0 else { return }
        if let s = UserDefaults.standard.string(forKey: "HaloTasbih").flatMap(TasbihStyle.init) { style = s }
        for i in 0..<n {
            let now = Date().timeIntervalSinceReferenceDate - 0.6 + Double(i) * 0.05
            model.tap(x: size.width * (0.2 + 0.6 * Double((i * 37) % 10) / 10), y0: Self.spawnY,
                      surface: size.height * 0.8, now: now)
        }
    }

    private var controls: some View {
        HStack(spacing: 10) {
            if model.mode == .afterSalah {
                HStack(spacing: 5) {
                    ForEach(0..<3) { i in
                        let lit = i < model.round || model.finished
                        Circle()
                            .fill(.white.opacity(lit ? 0.95 : 0.2))
                            .frame(width: 5, height: 5)
                            .shadow(color: lit ? .white.opacity(0.8) : .clear, radius: 3)
                    }
                }
                .accessibilityElement()
                .accessibilityLabel("Round \(min(3, model.round + 1)) of 3")
            }
            Menu {
                Picker("Style", selection: Binding(get: { style }, set: { s in
                    Haptics.flip(); withAnimation(Motion.standard) { style = s }
                })) {
                    Section("Light that fills") {
                        ForEach([TasbihStyle.classic, .ember]) { Label($0.title, systemImage: $0.symbol).tag($0) }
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
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 32, height: 26)
                    .background(GlassCapsule(interactive: true))
            }
            .accessibilityLabel("Tasbih options")
        }
    }

    /// Under a tree or the moon: the phrase and the count on one quiet line, and the verse.
    private var compactCounter: some View {
        VStack(spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(model.finished ? "ٱلْحَمْدُ لِلَّٰهِ" : model.dhikr.arabic)
                    .font(.system(size: 20))
                    .foregroundStyle(.white.opacity(0.95))
                Text(model.finished ? "Complete" : "\(model.count)")
                    .font(.system(size: 28, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .contentTransition(.numericText(value: Double(model.count)))
            }
            Text(style.note)
                .font(HaloType.caption)
                .foregroundStyle(.white.opacity(0.5))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .padding(.horizontal, 24)
                .id(style)
                .transition(.opacity)
        }
        .animation(Motion.standard, value: model.dhikr)
        .animation(Motion.standard, value: style)
    }

    private var counter: some View {
        VStack(spacing: 4) {
            if model.finished {
                Text("ٱلْحَمْدُ لِلَّٰهِ").font(.system(size: 26)).foregroundStyle(.white)
                Text("Complete").font(.system(size: 40, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                Text("Tap to begin again").font(HaloType.body).foregroundStyle(.white.opacity(0.65))
            } else {
                Text(model.dhikr.arabic)
                    .font(.system(size: 26))
                    .foregroundStyle(.white.opacity(0.95))
                    .id(model.dhikr)
                    .transition(.opacity.combined(with: .offset(y: 6)))
                Text("\(model.count)")
                    .font(.system(size: 64, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .contentTransition(.numericText(value: Double(model.count)))
                Text(model.mode == .free ? "Round \(model.round + 1)" : "\(model.dhikr.latin) · \(model.target)")
                    .font(HaloType.body)
                    .foregroundStyle(.white.opacity(0.65))
            }
        }
        .animation(Motion.standard, value: model.dhikr)
        .animation(Motion.standard, value: model.finished)
    }
}
