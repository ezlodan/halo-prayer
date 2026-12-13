import AppKit
import SwiftUI

/// A length of time set aside for one intention. It runs alongside the prayer times.
struct NiyyahSession: Codable, Equatable {
    var start: Date
    var length: TimeInterval
    var text: String

    var end: Date { start.addingTimeInterval(length) }
    func progress(at t: Date) -> Double { min(1, max(0, t.timeIntervalSince(start) / max(1, length))) }
}

/// Niyyah mode: setting one up, holding to begin, the one that's running, and its end.
@MainActor
final class NiyyahModel: ObservableObject {
    /// The open notch shows the Niyyah side rather than the prayers.
    @Published var isShowing = false {
        didSet { if !isShowing { isEditing = false } }
    }
    @Published var text = ""
    /// The intention is being typed: the panel takes the keyboard until it's done.
    @Published var isEditing = false
    @Published private(set) var step = NiyyahModel.steps.firstIndex(of: 60)!
    @Published private(set) var session: NiyyahSession? { didSet { save() } }
    /// One that has run its course and waits for "Done" or "+15 min".
    @Published private(set) var finished: NiyyahSession?

    /// The press-and-hold's light, 0 to 1. It drains back when let go early.
    @Published private(set) var hold = 0.0
    @Published private(set) var isHolding = false
    /// The moment after it begins: the card says Bismillah.
    @Published private(set) var isBlessing = false
    @Published private(set) var burstAt: Date?
    @Published private(set) var pulse = 0.0
    @Published private(set) var pulseRise = 0.0

    /// Where the bar is in the open view (canvas coordinates): the motes fly into it.
    var barFrame: CGRect = .zero
    /// Asks the notch to open for the ending.
    var onFinish: (() -> Void)?

    /// Every 5 min to 1 h, every 15 to 3 h, every 30 to 8 h.
    static let steps: [Int] = Array(stride(from: 15, through: 60, by: 5)) + Array(stride(from: 75, through: 180, by: 15))
        + Array(stride(from: 210, through: 480, by: 30))

    var minutes: Int { Self.steps[step] }
    /// How far along the arc the chosen length puts the sun. Never quite at its start, so
    /// there's always an arc to see.
    var reach: Double { 0.08 + 0.92 * Double(step) / Double(Self.steps.count - 1) }

    func choose(reach f: Double) {
        let i = Int(((f - 0.08) / 0.92 * Double(Self.steps.count - 1)).rounded())
        let new = min(Self.steps.count - 1, max(0, i))
        guard new != step else { return }
        step = new
        Haptics.tick()
    }

    static func label(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        return h == 0 ? "\(m)m" : m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }

    // MARK: Running

    private let defaults = UserDefaults.standard
    private static var key: String { UserDefaults.standard.string(forKey: "niyyah.store") ?? "niyyah.session" }

    /// Picks up the one that was running when Halo last quit.
    func restore() {
        guard let data = defaults.data(forKey: Self.key),
              let saved = try? JSONDecoder().decode(NiyyahSession.self, from: data) else { return }
        text = saved.text
        // Ended long ago while Halo was closed: nothing left to say.
        if Clock.now.timeIntervalSince(saved.end) > 3600 { session = nil } else { session = saved; isShowing = true }
    }

    private func save() {
        if let session, let data = try? JSONEncoder().encode(session) { defaults.set(data, forKey: Self.key) }
        else { defaults.removeObject(forKey: Self.key) }
    }

    func tick(_ now: Date) {
        if let s = session, now >= s.end, !isFinishing { finish(s) }
    }

    private func begin() {
        session = NiyyahSession(start: Clock.now, length: Double(minutes) * 60,
                                text: text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private func finish(_ s: NiyyahSession) {
        swell()
        HaloSignal.niyyah.play()
        // The light stays up, full, until its pulse has faded; then the notch opens.
        isFinishing = true
        DispatchQueue.main.asyncAfter(deadline: .now() + Motion.slowTime + Motion.fadeTime) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                withAnimation(Motion.standard) {
                    self.finished = s
                    self.session = nil
                    self.isFinishing = false
                    self.isShowing = true
                }
                self.onFinish?()
            }
        }
    }
    private var isFinishing = false

    func progress(at now: Date) -> Double? { session?.progress(at: now) }

    func done() {
        withAnimation(Motion.standard) { finished = nil; text = ""; isShowing = false }
    }

    func extend() {
        guard let f = finished else { return }
        let now = Clock.now
        withAnimation(Motion.standard) {
            finished = nil
            session = NiyyahSession(start: f.start, length: now.timeIntervalSince(f.start) + 15 * 60, text: f.text)
        }
    }

    /// `--niyyah <elapsed> <length> <text>`: one already under way, for checking.
    func preview(elapsed: Double, length: Double, text: String) {
        self.text = text
        session = NiyyahSession(start: Clock.now.addingTimeInterval(-elapsed), length: length, text: text)
    }

    private func swell() {
        HapticLog.note("niyyah pulse", "swells")
        pulseRise = 0
        withAnimation(Motion.slow) { pulse = 1; pulseRise = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + Motion.slowTime) { [weak self] in
            MainActor.assumeIsolated { withAnimation(Motion.fade) { self?.pulse = 0 } }
        }
    }

    // MARK: Press and hold

    private var timer: Timer?
    private var lastStep: TimeInterval = 0
    private var nextTap = 0.0

    private var holdTime: Double { session == nil ? 3 : 1.5 }

    func press() {
        guard !isHolding, !isBlessing, finished == nil, !isFinishing else { return }
        isEditing = false
        isHolding = true
        nextTap = hold
        guard timer == nil else { return }
        lastStep = ProcessInfo.processInfo.systemUptime
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.advance() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func release() { isHolding = false }

    private func advance() {
        let now = ProcessInfo.processInfo.systemUptime, dt = min(0.05, now - lastStep)
        lastStep = now
        if isHolding {
            hold = min(1, hold + dt / holdTime)
            // The taps gather and grow with the light.
            if hold >= nextTap {
                let h = hold
                Haptics.gather(Float(h))
                nextTap = hold + (0.2 - 0.14 * h) / holdTime
            }
            if hold >= 1 { complete() }
        } else {
            hold *= exp(-dt / 0.14)
            if hold < 0.004 { hold = 0; stopTimer() }
        }
    }

    private func stopTimer() { timer?.invalidate(); timer = nil }

    private func complete() {
        stopTimer()
        isHolding = false
        Haptics.complete()
        guard session == nil else {
            withAnimation(Motion.standard) { session = nil; hold = 0 }
            return
        }
        burstAt = Date()
        isBlessing = true
        withAnimation(Motion.slow) { begin() }
        swell()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
            MainActor.assumeIsolated {
                withAnimation(Motion.slow) { self?.isBlessing = false; self?.hold = 0 }
                self?.burstAt = nil
            }
        }
    }
}

extension Palette {
    /// The niyyah's own light: a candle, the same at every hour.
    static let niyyah = Palette(
        skyTop: RGB(0x1D0F0C), skyBottom: RGB(0x8A4A1E), glow: RGB(0xFFC46B), accent: RGB(0xFFA52E),
        hills: [RGB(0x5C3018), RGB(0x472412), RGB(0x32190D), RGB(0x1F0F08)],
        haze: RGB(0x74401F), stars: 0.25, dust: 0)
    static let candleCore = Color(hex: 0xFFF3D6)
}

// MARK: - Lights

/// The niyyah's progress line: thinner than the prayer's, with a bright core.
struct CandleBar: View {
    let progress: Double
    var height: CGFloat = 1.6
    var drop: CGFloat = 0
    var pulse = 0.0
    @ViewState private var shown: Double = -1

    var body: some View {
        let amber = Palette.niyyah.accentColor
        GeometryReader { g in
            let w = max(height, g.size.width * (shown < 0 ? progress : shown))
            ZStack(alignment: .leading) {
                Capsule().fill(amber.opacity(0.2))
                ZStack {
                    Capsule().fill(amber)
                    Capsule().fill(Palette.candleCore).frame(height: height * 0.5).padding(.horizontal, height * 0.25)
                }
                .frame(width: w)
                .shadow(color: amber.opacity(0.9), radius: 2.5, y: drop)
                .shadow(color: amber.opacity(0.7), radius: 8, y: drop * 2)
                PulseLight(shape: Capsule(), color: amber, pulse: pulse)
            }
            .frame(height: height)
            .frame(maxHeight: .infinity, alignment: .center)
        }
        .frame(height: 6)
        .onAppear { shown = progress }
        .onChange(of: progress) { _, new in GlowBar.advance(from: shown, to: new, animated: true) { shown = $0 } }
    }
}

/// The niyyah's line around the notch, just outside the prayer's.
struct CandleTrace: View {
    let progress: Double
    let pulse: Double
    @ViewState private var shown: Double = -1
    static let gap: CGFloat = NotchState.traceGap + 2.25

    var body: some View {
        let amber = Palette.niyyah.accentColor
        let line = NotchTrace(bottomRadius: 10 + Self.gap).trim(from: 0, to: shown < 0 ? progress : shown)
        ZStack {
            line.stroke(amber, style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
                .shadow(color: amber.opacity(0.8), radius: 2.5)
                .shadow(color: amber.opacity(0.6), radius: 7)
            line.stroke(Palette.candleCore, style: StrokeStyle(lineWidth: 0.5, lineCap: .round, lineJoin: .round))
            PulseLight(shape: NotchTrace(bottomRadius: 10 + Self.gap).stroke(style: StrokeStyle(lineWidth: 1.2, lineCap: .round)),
                       color: amber, pulse: pulse)
        }
        .padding(.horizontal, -Self.gap)
        .padding(.bottom, -Self.gap)
        .onAppear { shown = progress }
        .onChange(of: progress) { _, new in GlowBar.advance(from: shown, to: new, animated: true) { shown = $0 } }
        .allowsHitTesting(false)
    }
}

// MARK: - Open view

/// Prayer | Niyyah, beside the notch.
struct SideToggle: View {
    @EnvironmentObject var niyyah: NiyyahModel
    let showsNiyyah: Bool
    let choose: (Bool) -> Void

    var body: some View {
        HStack(spacing: 0) {
            half("Prayer", on: !showsNiyyah) { choose(false) }
            half("Niyyah", on: showsNiyyah) { choose(true) }
        }
        .padding(2)
        .background(GlassCapsule())
        .fixedSize()
    }

    private func half(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Text(title)
            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
            .foregroundStyle(.white.opacity(on ? 1 : 0.6))
            .padding(.horizontal, 7)
            .padding(.vertical, 3.5)
            .background { if on { Capsule().fill(.white.opacity(0.2)).transition(.opacity) } }
            .contentShape(Capsule())
            .onTapGesture {
                guard !on else { return }
                Haptics.flip()
                action()
            }
            .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

/// The Niyyah side: set a length and an intention, hold to begin, and watch it fill.
struct NiyyahView: View {
    @EnvironmentObject var store: PrayerStore
    @EnvironmentObject var niyyah: NiyyahModel
    let schedule: DaySchedule
    var glassFade = false

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if let s = niyyah.session ?? niyyah.finished { running(s) } else { setup }
            }
            .transition(.opacity)
            .frame(height: 45, alignment: .top)
            .padding(.horizontal, 22)
            .padding(.top, 8)
            NiyyahScene(schedule: schedule, glassFade: glassFade)
                .frame(height: 108)
                .padding(.horizontal, 12)
                .padding(.top, 4)
            Group {
                if niyyah.finished != nil { endCards } else { HoldCard() }
            }
            .transition(.opacity)
            .frame(height: 57)
            .padding(.horizontal, 12)
            .padding(.top, 8)
        }
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                IntentionField()
                Text(NiyyahModel.label(niyyah.minutes))
                    .font(.system(size: 23, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .contentTransition(.numericText(value: Double(niyyah.minutes)))
                    .animation(Motion.quick, value: niyyah.minutes)
            }
            .frame(height: 28)
            Text("until \(store.timeString(store.now.addingTimeInterval(Double(niyyah.minutes) * 60)))")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.65))
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private func running(_ s: NiyyahSession) -> some View {
        let ended = niyyah.finished != nil
        return VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(s.text.isEmpty ? "Niyyah" : s.text)
                    .font(.system(size: s.text.count > 22 ? 16 : 21, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 8)
                Text(ended ? "Complete" : "\(store.countdown(to: s.end, compact: false)) left")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.7))
                    .fixedSize()
            }
            .frame(height: 28)
            CandleBar(progress: ended ? 1 : niyyah.progress(at: store.now) ?? 0, height: 2.4, pulse: niyyah.pulse)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("canvas")) } action: { niyyah.barFrame = $0 }
        }
    }

    private var endCards: some View {
        HStack(spacing: 6) {
            EndButton(title: "Done", tinted: true) { niyyah.done() }
            EndButton(title: "+15 min", tinted: false) { niyyah.extend() }
        }
    }
}

private struct EndButton: View {
    let title: String
    let tinted: Bool
    let action: () -> Void
    @ViewState private var hovered = false

    var body: some View {
        Text(title)
            .font(.system(size: 14, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(NiyyahCard(lit: tinted || hovered))
            .contentShape(Rectangle())
            .pointerHover { over in withAnimation(Motion.quick) { hovered = over } }
            .onTapGesture { Haptics.flip(); action() }
            .accessibilityAddTraits(.isButton)
    }
}

private struct NiyyahCard: View {
    var lit = false
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous), amber = Palette.niyyah.accentColor
        ZStack {
            shape.fill(.black.opacity(0.22))
            GlassSurface(shape: shape, tint: lit ? amber : nil)
            shape.strokeBorder(amber.opacity(lit ? 0.6 : 0.3), lineWidth: 1)
        }
    }
}

/// "What is this time for?" One optional line. Shown as text until clicked, so the notch only
/// takes the keyboard while it's being typed in.
private struct IntentionField: View {
    @EnvironmentObject var niyyah: NiyyahModel
    @FocusState private var focused: Bool
    private static let prompt = "What is this time for?"

    var body: some View {
        ZStack(alignment: .leading) {
            if niyyah.isEditing {
                TextField("", text: $niyyah.text, prompt: Text(Self.prompt).foregroundStyle(.white.opacity(0.4)))
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .onAppear { focused = true }
                    .onSubmit { niyyah.isEditing = false }
                    .onChange(of: niyyah.text) { _, new in if new.count > 60 { niyyah.text = String(new.prefix(60)) } }
            } else {
                Text(niyyah.text.isEmpty ? Self.prompt : niyyah.text)
                    .foregroundStyle(.white.opacity(niyyah.text.isEmpty ? 0.55 : 1))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { niyyah.isEditing = true }
            }
        }
        .font(.system(size: 15, weight: .medium, design: .rounded))
        .overlay(alignment: .bottom) {
            Rectangle().fill(.white.opacity(niyyah.isEditing ? 0.5 : 0.18)).frame(height: 0.75).offset(y: 4)
        }
    }
}

/// Press and hold: light fills the card from the left, and at the end it begins (or ends).
private struct HoldCard: View {
    @EnvironmentObject var niyyah: NiyyahModel

    var body: some View {
        let isRunning = niyyah.session != nil && !niyyah.isBlessing
        let amber = Palette.niyyah.accentColor
        GeometryReader { g in
            ZStack {
                NiyyahCard()
                // The light.
                Rectangle()
                    .fill(LinearGradient(stops: [.init(color: amber.opacity(0.7), location: 0), .init(color: amber, location: 0.85),
                                                 .init(color: Palette.candleCore, location: 1)],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: g.size.width * niyyah.hold)
                    .shadow(color: amber, radius: 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .opacity(niyyah.hold > 0 ? 0.85 : 0)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                // White on the card, dark where the light has reached it.
                label(isRunning, .white).shadow(color: .black.opacity(0.45), radius: 3)
                    .frame(width: g.size.width, height: g.size.height)
                    .mask(alignment: .trailing) { Rectangle().frame(width: g.size.width * (1 - niyyah.hold)) }
                label(isRunning, Color(hex: 0x3A1C08))
                    .frame(width: g.size.width, height: g.size.height)
                    .background(amber.mask(label(isRunning, .white).blur(radius: 3)))
                    .mask(alignment: .leading) { Rectangle().frame(width: g.size.width * niyyah.hold) }
            }
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in if !niyyah.isHolding { pressed() } }
            .onEnded { _ in armed = true; niyyah.release() })
        .accessibilityAddTraits(.isButton)
    }

    private func label(_ isRunning: Bool, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text(niyyah.isBlessing ? "Bismillah" : isRunning ? "Hold to end" : "Set your intention")
                .font(.system(size: isRunning ? 13 : 15, weight: .semibold, design: .rounded))
                .foregroundStyle(color.opacity(isRunning ? 0.85 : 1))
            if !isRunning && !niyyah.isBlessing {
                Text("Hold to begin")
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(color.opacity(0.7))
            }
        }
        .contentTransition(.opacity)
        .animation(Motion.standard, value: niyyah.isBlessing)
    }

    /// One press, one hold: still holding after it completes doesn't start the next.
    @ViewState private var armed = true
    private func pressed() {
        guard armed else { return }
        armed = false
        niyyah.press()
    }
}

// MARK: - Scene

/// The city by candlelight under a single arc. Setting up, the arc as far as the sun is the
/// length chosen; running, the whole arc is, and the sun crosses it.
struct NiyyahScene: View {
    @EnvironmentObject var store: PrayerStore
    @EnvironmentObject var state: NotchState
    @EnvironmentObject var niyyah: NiyyahModel
    let schedule: DaySchedule
    var glassFade = false

    var body: some View {
        let running = niyyah.session ?? niyyah.finished
        let start = running?.start ?? store.now
        let length = running?.length ?? Double(niyyah.minutes) * 60
        let reach = running == nil ? niyyah.reach : 1
        let sun = running == nil ? niyyah.reach : (niyyah.finished != nil ? 1 : niyyah.progress(at: store.now) ?? 0)
        GeometryReader { geo in
            let horizon = geo.size.height * SunPath.horizonRatio
            let amber = Palette.niyyah.accentColor
            ZStack(alignment: .topLeading) {
                SceneGround(palette: .niyyah, schedule: schedule, size: geo.size, horizonY: horizon,
                            orbX: NiyyahArc.point(sun, geo.size).x, orbAbove: true, glassFade: glassFade)
                NiyyahArc(to: 1)
                    .stroke(.white.opacity(0.22), style: StrokeStyle(lineWidth: 1, lineCap: .round))
                    .frame(width: geo.size.width, height: geo.size.height)
                NiyyahArc(to: sun)
                    .stroke(amber, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .shadow(color: amber.opacity(0.8), radius: 4)
                    .frame(width: geo.size.width, height: geo.size.height)
                ForEach(store.prayers(from: start, to: start.addingTimeInterval(length)), id: \.time) { p in
                    let into = p.time.timeIntervalSince(start)
                    let at = NiyyahArc.point(reach * into / length, geo.size)
                    Capsule().fill(.white.opacity(0.9)).frame(width: 1.5, height: 9).position(at)
                    Text("\(p.kind.title) · \(NiyyahModel.label(Int((into / 60).rounded()))) in")
                        .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.6), radius: 2)
                        .fixedSize()
                        .position(x: min(max(at.x, 36), geo.size.width - 36), y: at.y + 14)
                }
                CelestialOrb(rise: 1, palette: .niyyah, moonPhase: 0, grabbed: dragging, snapped: false)
                    .modifier(OnNiyyahArc(fraction: sun, size: geo.size))
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .animation(dragging ? Motion.quick : Motion.slow, value: sun)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { g in
                    guard running == nil, !niyyah.isHolding else { return }
                    if !dragging { dragging = true; niyyah.isEditing = false; Haptics.grab() }
                    niyyah.choose(reach: NiyyahArc.fraction(x: g.location.x, geo.size))
                }
                .onEnded { _ in dragging = false })
        }
    }

    @ViewState private var dragging = false
}

/// From horizon to horizon, up to a fraction of the way across.
struct NiyyahArc: Shape {
    var to: Double
    var animatableData: Double { get { to } set { to = newValue } }
    private static let inset: CGFloat = 16

    static func point(_ f: Double, _ size: CGSize) -> CGPoint {
        let horizon = size.height * SunPath.horizonRatio
        return CGPoint(x: inset + (size.width - inset * 2) * CGFloat(f),
                       y: horizon - (horizon - 12) * CGFloat(sin(.pi * min(1, max(0, f)))))
    }

    static func fraction(x: CGFloat, _ size: CGSize) -> Double {
        Double(min(1, max(0, (x - inset) / max(1, size.width - inset * 2))))
    }

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let n = max(1, Int(90 * to))
        for i in 0...n {
            let pt = Self.point(to * Double(i) / Double(n), rect.size)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        return p
    }
}

/// Keeps the sun on the arc while it glides.
private struct OnNiyyahArc: ViewModifier, Animatable {
    var fraction: Double
    let size: CGSize
    var animatableData: Double { get { fraction } set { fraction = newValue } }
    func body(content: Content) -> some View { content.position(NiyyahArc.point(fraction, size)) }
}

// MARK: - Motes

/// Motes of light that drift in from the edges and gather at the cursor while the card is held,
/// then burst into the bar. Where each one is depends only on how full the hold is, so letting
/// go sends them back the way they came.
struct Motes: View {
    @EnvironmentObject var niyyah: NiyyahModel
    @EnvironmentObject var pointer: PointerModel

    private struct Mote { let edge: CGPoint; let from, size, sway, along: Double }
    private static let motes: [Mote] = {
        var r = SeededRandom(seed: 11)
        func unit() -> Double { r.next() }
        return (0..<90).map { i in
            let side = i % 3, u = unit()
            // From the left, the right and the bottom: the top is the notch.
            let edge = side == 0 ? CGPoint(x: -0.02, y: 0.15 + 0.85 * u) : side == 1 ? CGPoint(x: 1.02, y: 0.15 + 0.85 * u)
                : CGPoint(x: u, y: 1.02)
            return Mote(edge: edge, from: unit() * 0.8, size: 1 + 1.8 * unit(), sway: unit() * 2 - 1, along: unit())
        }
    }()

    var body: some View {
        let active = niyyah.hold > 0 && niyyah.session == nil || niyyah.burstAt != nil
        GeometryReader { g in
            if active {
                let origin = g.frame(in: .named("canvas")).origin
                TimelineView(.animation) { tl in
                    Canvas { ctx, size in
                        // At the cursor, or the card's middle if it isn't over the notch.
                        let middle = CGPoint(x: size.width / 2, y: size.height - 40)
                        let cursor = pointer.location.map { CGPoint(x: $0.x - origin.x, y: $0.y - origin.y) }
                            .flatMap { CGRect(origin: .zero, size: size).contains($0) ? $0 : nil } ?? middle
                        draw(&ctx, size, cursor: cursor,
                             bar: niyyah.barFrame.offsetBy(dx: -origin.x, dy: -origin.y),
                             burst: niyyah.burstAt.map { tl.date.timeIntervalSince($0) })
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize, cursor: CGPoint, bar: CGRect, burst: Double?) {
        ctx.blendMode = .plusLighter
        let amber = Palette.niyyah.accentColor
        for m in Self.motes {
            var at: CGPoint, alpha: Double, scale = 1.0
            if let burst {
                let q = min(1, max(0, (burst - m.from * 0.25) / 0.7))
                let e = 1 - pow(1 - q, 3)
                let target = CGPoint(x: bar.minX + bar.width * m.along, y: bar.midY)
                at = CGPoint(x: cursor.x + (target.x - cursor.x) * e + 50 * m.sway * sin(.pi * e),
                             y: cursor.y + (target.y - cursor.y) * e)
                alpha = burst < 0.9 ? 1 : max(0, 1 - (burst - 0.9) / 0.5)
            } else {
                // Later ones travel faster, so the stream quickens toward the end.
                let travel = 0.42 - 0.24 * m.from
                let q = min(1, max(0, (niyyah.hold - m.from) / travel))
                guard q > 0 else { continue }
                let e = q * q * (3 - 2 * q)
                let start = CGPoint(x: m.edge.x * size.width, y: m.edge.y * size.height)
                let dx = cursor.x - start.x, dy = cursor.y - start.y
                let curl = 0.22 * m.sway * sin(.pi * e)
                at = CGPoint(x: start.x + dx * e - dy * curl, y: start.y + dy * e + dx * curl)
                // Each one gives most of its light up on arrival, so the gathering glows, not glares.
                alpha = min(1, q * 4) * (1 - 0.8 * pow(q, 6))
                scale = 1 + 0.4 * q
                // At the cursor they hover as a small swarm.
                at.x += 9 * m.sway * q * q; at.y += 9 * (m.along * 2 - 1) * q * q
            }
            let r = m.size * scale
            ctx.fill(Path(ellipseIn: CGRect(x: at.x - r * 3, y: at.y - r * 3, width: r * 6, height: r * 6)),
                     with: .radialGradient(Gradient(colors: [amber.opacity(0.55 * alpha), amber.opacity(0)]),
                                           center: at, startRadius: 0, endRadius: r * 3))
            ctx.fill(Path(ellipseIn: CGRect(x: at.x - r / 2, y: at.y - r / 2, width: r, height: r)),
                     with: .color(Palette.candleCore.opacity(alpha)))
        }
    }
}
