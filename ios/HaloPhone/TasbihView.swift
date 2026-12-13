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
            Haptics.droplet(progress: progress)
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

/// Tasbih as water: each tap lets a drop fall into a pool of light that rises over the city.
/// A full round glows, drains, and the next phrase's water begins.
struct TasbihView: View {
    @EnvironmentObject var store: PhoneStore
    @EnvironmentObject var model: TasbihModel

    var body: some View {
        GeometryReader { g in
            let size = g.size
            // The pool runs on under the tab bar to the bottom of the screen.
            let water = CGSize(width: size.width, height: size.height + g.safeAreaInsets.bottom)
            let spawnY = size.height * 0.30
            ZStack {
                TimelineView(.animation) { tl in
                    let t = tl.date.timeIntervalSinceReferenceDate
                    WaterCanvas(model: model, t: t, size: water, palette: store.palette)
                }
                .frame(width: water.width, height: water.height)
                .position(x: water.width / 2, y: water.height / 2)
                .allowsHitTesting(false)

                VStack(spacing: 0) {
                    controls
                    Spacer()
                    counter
                    Spacer()
                    Spacer()
                }
                .padding(.horizontal, 18)
                .allowsHitTesting(true)
            }
            .contentShape(Rectangle())
            .onAppear { demo(water) }
            .gesture(SpatialTapGesture().onEnded { e in
                let now = Date().timeIntervalSinceReferenceDate
                let level = model.level(at: now).level
                let surface = WaterCanvas.surfaceY(level: level, height: water.height)
                withAnimation(Motion.quick) {
                    model.tap(x: min(size.width - 30, max(30, e.location.x)), y0: spawnY, surface: surface, now: now)
                }
            })
            .accessibilityAction(named: "Count") {
                let now = Date().timeIntervalSinceReferenceDate
                model.tap(x: size.width / 2, y0: spawnY, surface: water.height * 0.9, now: now)
            }
        }
    }

    /// `-HaloDemoTaps 21` on launch pours that many drops in (for screenshots).
    private func demo(_ size: CGSize) {
        let n = UserDefaults.standard.integer(forKey: "HaloDemoTaps")
        guard n > 0, model.count == 0, model.round == 0 else { return }
        for i in 0..<n {
            let now = Date().timeIntervalSinceReferenceDate - 0.6 + Double(i) * 0.12
            model.tap(x: size.width * (0.2 + 0.6 * Double((i * 37) % 10) / 10), y0: size.height * 0.3,
                      surface: size.height * 0.8, now: now)
        }
    }

    private var controls: some View {
        HStack {
            GlassPill(label: "Reset", symbol: "arrow.counterclockwise") { withAnimation(Motion.standard) { model.reset() } }
            Spacer()
            if model.mode == .afterSalah {
                HStack(spacing: 7) {
                    ForEach(0..<3) { i in
                        Circle()
                            .fill(i < model.round || model.finished ? Dhikr(rawValue: i)!.water.color : .white.opacity(0.18))
                            .frame(width: 6, height: 6)
                            .shadow(color: i < model.round ? Dhikr(rawValue: i)!.water.color : .clear, radius: 4)
                    }
                }
            }
            Spacer()
            GlassPill(label: model.mode == .afterSalah ? "33 · 33 · 34" : "Free") {
                withAnimation(Motion.standard) { model.mode = model.mode == .afterSalah ? .free : .afterSalah }
            }
        }
        .padding(.top, 8)
    }

    private var counter: some View {
        VStack(spacing: 8) {
            if model.finished {
                Text("ٱلْحَمْدُ لِلَّٰهِ").font(.system(size: 34, weight: .regular)).foregroundStyle(.white)
                Text("Complete").font(.system(size: 64, weight: .thin, design: .rounded)).foregroundStyle(.white)
                Text("Tap to begin again").modifier(Quiet(size: 14))
            } else {
                Text(model.dhikr.arabic)
                    .font(.system(size: 34, weight: .regular))
                    .foregroundStyle(.white)
                    .id(model.dhikr)
                    .transition(.opacity.combined(with: .offset(y: 6)))
                Text("\(model.count)")
                    .font(.system(size: 96, weight: .thin, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .contentTransition(.numericText(value: Double(model.count)))
                    .shadow(color: model.dhikr.water.color.opacity(0.5), radius: 20)
                Text(model.mode == .free ? "Round \(model.round + 1)" : "\(model.dhikr.latin) · of \(model.target)")
                    .modifier(Quiet(size: 14))
            }
        }
        .animation(Motion.standard, value: model.dhikr)
        .animation(Motion.standard, value: model.finished)
    }
}

/// The falling drops, the pool and its ripples, splashes and rising bubbles, drawn each frame.
struct WaterCanvas: View {
    let model: TasbihModel
    let t: Double
    let size: CGSize
    let palette: Palette

    static func surfaceY(level: Double, height: CGFloat) -> CGFloat {
        // An empty pool still shows a thin line of water at the bottom.
        height - 28 - CGFloat(level) * height * 0.56
    }

    private func color(round: Int) -> RGB {
        let d = model.mode == .free ? Dhikr(rawValue: round % 3)! : Dhikr(rawValue: min(2, round))!
        return d.water.mix(palette.accent, 0.25)
    }

    var body: some View {
        Canvas { ctx, size in
            let (level, draining) = model.level(at: t)
            let round = model.round
            let current = color(round: round)
            // The previous round's water, draining, under the new.
            if draining > 0.001 {
                drawPool(&ctx, level: draining, color: color(round: max(0, round - 1)), seed: 3, alpha: 0.75)
            }
            let surface = drawPool(&ctx, level: level, color: current, seed: 0, alpha: 1)

            // Drops in flight: a teardrop stretched by its speed.
            for d in model.drops where t >= d.tapped && t < d.lands {
                let a = t - d.tapped
                let y = d.y0 + 0.5 * TasbihModel.gravity * CGFloat(a * a)
                // The water may have risen to meet it before it was due to land.
                guard y < surface(d.x) else { continue }
                let v = TasbihModel.gravity * CGFloat(a)
                let stretch = min(14, 4 + v / 120)
                let c = color(round: d.round)
                var drop = Path()
                drop.move(to: CGPoint(x: d.x, y: y - stretch - 5))
                drop.addQuadCurve(to: CGPoint(x: d.x + 5, y: y), control: CGPoint(x: d.x + 4.5, y: y - stretch * 0.5))
                drop.addArc(center: CGPoint(x: d.x, y: y), radius: 5, startAngle: .zero, endAngle: .degrees(180), clockwise: false)
                drop.addQuadCurve(to: CGPoint(x: d.x, y: y - stretch - 5), control: CGPoint(x: d.x - 4.5, y: y - stretch * 0.5))
                ctx.drawLayer { l in
                    l.addFilter(.shadow(color: c.color.opacity(0.9), radius: 6))
                    l.fill(drop, with: .linearGradient(Gradient(colors: [c.color.opacity(0.35), c.color, .white]),
                                                       startPoint: CGPoint(x: d.x, y: y - stretch - 5), endPoint: CGPoint(x: d.x, y: y + 5)))
                }
            }

            // Splashes: a few beads thrown up where each drop lands.
            for d in model.drops {
                let a = t - d.lands
                guard a > 0 && a < 0.55 else { continue }
                var rng = SeededRandom(seed: UInt64(d.id) &* 7919)
                let base = surface(d.x)
                let c = color(round: d.round)
                for _ in 0..<5 {
                    let vx = CGFloat(rng.range(-90, 90)), vy = CGFloat(rng.range(-260, -150))
                    let x = d.x + vx * CGFloat(a)
                    let y = base + vy * CGFloat(a) + 0.5 * 1400 * CGFloat(a * a)
                    guard y < base + 2 else { continue }
                    let r = CGFloat(rng.range(1, 2.2)) * CGFloat(1 - a / 0.55)
                    ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                             with: .color(c.mix(.white, 0.4).color.opacity(0.9)))
                }
                // A ring that opens on the surface.
                let ring = CGFloat(a) * 70
                ctx.stroke(Path(ellipseIn: CGRect(x: d.x - ring, y: base - ring * 0.12, width: ring * 2, height: ring * 0.24)),
                           with: .color(.white.opacity(0.5 * (1 - a / 0.55))), lineWidth: 0.8)
            }
        }
    }

    /// The pool at `level`, returning its surface height at any x.
    @discardableResult
    private func drawPool(_ ctx: inout GraphicsContext, level: Double, color c: RGB, seed: Int, alpha: Double) -> (CGFloat) -> CGFloat {
        let w = size.width, h = size.height
        let base = Self.surfaceY(level: level, height: h)
        let ripples = model.drops.filter { t > $0.lands && t - $0.lands < 2.6 }
        let phase = Double(seed)
        let surface: (CGFloat) -> CGFloat = { x in
            var y = base + 2.2 * CGFloat(sin(Double(x) * 0.018 + t * 1.1 + phase))
                + 1.3 * CGFloat(sin(Double(x) * 0.043 - t * 1.6 + phase * 2))
            for d in ripples {
                let a = t - d.lands
                let dx = abs(x - d.x)
                let front = CGFloat(a) * 240
                guard dx < front else { continue }
                let amp = 6 * exp(-a * 2.2) * exp(-Double(dx) * 0.01)
                y += CGFloat(amp * cos(Double(dx) * 0.08 - a * 10))
            }
            return y
        }

        var water = Path()
        water.move(to: CGPoint(x: 0, y: h + 40))
        var x: CGFloat = 0
        while x <= w + 6 {
            water.addLine(to: CGPoint(x: x, y: surface(x)))
            x += 6
        }
        water.addLine(to: CGPoint(x: w, y: h + 40))
        water.closeSubpath()

        ctx.drawLayer { l in
            l.opacity = alpha
            // Clear, glassy water: light at the surface, deeper below, the city still showing through.
            l.fill(water, with: .linearGradient(
                Gradient(stops: [.init(color: c.color.opacity(0.42), location: 0),
                                 .init(color: c.mix(palette.skyTop, 0.5).color.opacity(0.62), location: 0.6),
                                 .init(color: c.mix(palette.skyTop, 0.75).color.opacity(0.8), location: 1)]),
                startPoint: CGPoint(x: 0, y: base - 10), endPoint: CGPoint(x: 0, y: h)))

            // Light dancing below the surface.
            l.clip(to: water)
            for i in 0..<4 {
                var band = Path()
                let y0 = base + 26 + CGFloat(i) * 38
                var bx: CGFloat = -12
                band.move(to: CGPoint(x: bx, y: y0))
                while bx <= w + 12 {
                    band.addLine(to: CGPoint(x: bx, y: y0 + 5 * CGFloat(sin(Double(bx) * 0.03 + t * (0.7 + Double(i) * 0.2) + Double(i)))))
                    bx += 8
                }
                l.stroke(band, with: .color(.white.opacity(0.07)), lineWidth: 6)
            }
            // Bubbles rising.
            var rng = SeededRandom(seed: 41 + UInt64(seed))
            for _ in 0..<14 {
                let bx = CGFloat(rng.next()) * w
                let speed = rng.range(18, 40)
                let r = CGFloat(rng.range(1, 2.6))
                let span = Double(h - base + 40)
                let y = h + 20 - CGFloat((t * speed + rng.next() * span).truncatingRemainder(dividingBy: max(1, span)))
                let wob = CGFloat(sin(t * 2 + Double(bx))) * 3
                l.stroke(Path(ellipseIn: CGRect(x: bx + wob - r, y: y - r, width: r * 2, height: r * 2)),
                         with: .color(.white.opacity(0.35)), lineWidth: 0.7)
            }
        }

        // The surface's bright edge and its glow.
        var edge = Path()
        x = 0
        edge.move(to: CGPoint(x: 0, y: surface(0)))
        while x <= w + 6 { edge.addLine(to: CGPoint(x: x, y: surface(x))); x += 6 }
        ctx.drawLayer { l in
            l.opacity = alpha
            l.addFilter(.shadow(color: c.color, radius: 8))
            l.stroke(edge, with: .color(.white.opacity(0.65)), lineWidth: 1)
        }
        return surface
    }
}

private extension RGB {
    static let white = RGB(0xFFFFFF)
}
