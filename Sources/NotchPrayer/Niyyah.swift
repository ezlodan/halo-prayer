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
    @Published private(set) var step = 0
    @Published private(set) var session: NiyyahSession? { didSet { save() } }
    /// One that has run its course and waits for "Done" or "+15 min".
    @Published private(set) var finished: NiyyahSession?

    /// How full the card is with light, 0 to 1. Holding fills it, and it stays full while the
    /// niyyah runs; holding to end empties it, and so does its completion.
    @Published private(set) var level = 0.0
    /// The light is rising, falling or settling (otherwise nothing needs to be redrawn).
    @Published private(set) var isFlowing = false
    @Published private(set) var isHolding = false
    /// The moment after it begins: the card says Bismillah.
    @Published private(set) var isBlessing = false
    @Published private(set) var burstAt: Date?
    @Published private(set) var pulse = 0.0
    @Published private(set) var pulseRise = 0.0

    /// Where the bar is in the open view (canvas coordinates): the motes fly into it.
    var barFrame: CGRect = .zero
    /// The card, whose liquid the embers rise from.
    var cardFrame: CGRect = .zero
    /// Asks the notch to open for the ending.
    var onFinish: (() -> Void)?

    /// Every 5 min to 1 h, every 15 to 3 h, every 30 to 8 h.
    static let steps: [Int] = Array(stride(from: 15, through: 60, by: 5)) + Array(stride(from: 75, through: 180, by: 15))
        + Array(stride(from: 210, through: 480, by: 30))

    var minutes: Int { Self.steps[step] }
    /// How far along the arc the chosen length puts the sun. It starts at the arc's foot, with
    /// nothing traced yet.
    var reach: Double { Double(step) / Double(Self.steps.count - 1) }

    /// Where the sun is on the arc: at the length chosen, then crossing it.
    func sun(at now: Date) -> Double {
        finished != nil ? 1 : session?.progress(at: now) ?? reach
    }

    /// The city asleep (0) or lit by an intention (1). Holding wakes it, and ending one early
    /// puts it back to sleep.
    var warmth: Double { finished != nil || (session != nil && holdBegins) ? 1 : level }
    /// The fire's light on the sky: grows with the hold, flares as it catches, then settles.
    var heat: Double {
        session != nil || finished != nil ? warmth * (0.16 + 0.6 * pulse) : 0.75 * level * level
    }

    func choose(reach f: Double) {
        let i = Int((f * Double(Self.steps.count - 1)).rounded())
        let new = min(Self.steps.count - 1, max(0, i))
        guard new != step else { return }
        step = new
        Haptics.tick()
    }

    // MARK: Running

    private let defaults = UserDefaults.standard
    private static var key: String { UserDefaults.standard.string(forKey: "niyyah.store") ?? "niyyah.session" }

    /// Picks up the one that was running when Halo last quit.
    func restore() {
        guard let data = defaults.data(forKey: Self.key),
              let saved = try? JSONDecoder().decode(NiyyahSession.self, from: data) else { return }
        // Ended long ago while Halo was closed: nothing left to say.
        if Clock.now.timeIntervalSince(saved.end) > 3600 { session = nil } else { session = saved; isShowing = true; level = 1 }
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
        // The card empties with the pulse.
        letGo()
        holdBegins = true
        flow()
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
        withAnimation(Motion.standard) { finished = nil; reset(); isShowing = false }
    }

    /// The next one starts fresh: no words, and the sun back at the foot of the arc.
    private func reset() { text = ""; step = 0 }

    func extend() {
        guard let f = finished else { return }
        let now = Clock.now
        withAnimation(Motion.standard) {
            finished = nil
            session = NiyyahSession(start: f.start, length: now.timeIntervalSince(f.start) + 15 * 60, text: f.text)
        }
        flow()
    }

    /// `--niyyah-minutes <n>`: sets the sun to a length, for checking.
    func preset(minutes: Int) { step = Self.steps.lastIndex { $0 <= minutes } ?? 0 }

    /// `--niyyah <elapsed> <length> <text>`: one already under way, for checking.
    func preview(elapsed: Double, length: Double, text: String) {
        session = NiyyahSession(start: Clock.now.addingTimeInterval(-elapsed), length: length, text: text)
        level = 1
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

    nonisolated static let beginTime = 3.0
    private var holdTime: Double { holdBegins ? Self.beginTime : 1.5 }
    /// The hold lights a new one (rather than ending the one that's running).
    @Published private(set) var holdBegins = true

    func press() {
        guard !isHolding, !isBlessing, finished == nil, !isFinishing else { return }
        isEditing = false
        isHolding = true
        holdBegins = session == nil
        // Pressed again before the light has settled, it carries on from there.
        Haptics.startHold(holdBegins ? Haptics.kindling : Haptics.embers, from: held * holdTime)
        flow()
    }

    func release() { letGo() }

    private func letGo() {
        isHolding = false
        Haptics.stopHold()
    }

    /// How far along the hold is: towards full when it begins one, towards empty when it ends one.
    private var held: Double { holdBegins ? level : 1 - level }
    private var speed = 0.0

    private func flow() {
        guard timer == nil else { return }
        isFlowing = true
        speed = 0
        lastStep = ProcessInfo.processInfo.systemUptime
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.advance() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func advance() {
        let now = ProcessInfo.processInfo.systemUptime, passed = now - lastStep, dt = min(0.05, passed)
        lastStep = now
        if isHolding {
            speed = (holdBegins ? 1 : -1) / holdTime
            // By the clock even if a frame was late, so it fills on the taps' beat.
            level = min(1, max(0, level + speed * passed))
            if held >= 1 { complete() }
        } else {
            // Let go, it settles where it belongs in a little under a second: full while a
            // niyyah runs, empty otherwise. Critically damped, so it eases out of the hold.
            let rest: Double = session != nil && !isFinishing ? 1 : 0
            let w = 6.0, gap = level - rest, push = (speed + w * gap) * dt, decay = exp(-w * dt)
            speed = (speed - w * push) * decay
            level = min(1, max(0, rest + (gap + push) * decay))
            if abs(level - rest) < 0.004 && abs(speed) < 0.05 {
                level = rest
                holdBegins = true
                stopTimer()
            }
        }
    }

    private func stopTimer() { timer?.invalidate(); timer = nil; isFlowing = false }

    private func complete() {
        letGo()
        speed = 0
        guard holdBegins else {
            // The card is empty and the city asleep again.
            withAnimation(Motion.slow) { session = nil; reset() }
            return
        }
        Haptics.ignite()
        burstAt = Date()
        isBlessing = true
        withAnimation(Motion.slow) { begin() }
        swell()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
            MainActor.assumeIsolated {
                withAnimation(Motion.slow) { self?.isBlessing = false }
                self?.burstAt = nil
            }
        }
    }
}

extension Palette {
    /// The niyyah's own light: the glowing orange of a lava lamp, the same at every hour.
    static let niyyah = Palette(
        skyTop: RGB(0x260D08), skyBottom: RGB(0x98431A), glow: RGB(0xFFB05A), accent: RGB(0xFF8024),
        hills: [RGB(0x5E2A17), RGB(0x451D10), RGB(0x2F140C), RGB(0x1D0C08)],
        haze: RGB(0x7F3B1C), stars: 0.1, dust: 0)
    /// The same city before an intention is set: asleep, only embers of warmth in the dark.
    private static let asleep = Palette(
        skyTop: RGB(0x0B0708), skyBottom: RGB(0x2E1C19), glow: RGB(0x98522E), accent: RGB(0xFF8024),
        hills: [RGB(0x291A17), RGB(0x1D1210), RGB(0x150D0B), RGB(0x0E0807)],
        haze: RGB(0x35211B), stars: 0.5, dust: 0)
    static func niyyah(warmth: Double) -> Palette { asleep.mix(.niyyah, warmth) }
    static let lavaRim = Color(hex: 0xFFB347), lavaCore = Color(hex: 0xFF7216)
}

// MARK: - Lights

/// The niyyah's progress line: thinner than the prayer's, deep orange with a warm rim.
struct CandleBar: View {
    let progress: Double
    var height: CGFloat = 1.9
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
                    Capsule().fill(Palette.lavaRim)
                    Capsule().fill(Palette.lavaCore).frame(height: height * 0.44).padding(.horizontal, height * 0.28)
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
            line.stroke(Palette.lavaRim, style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                .shadow(color: amber.opacity(0.8), radius: 2.5)
                .shadow(color: amber.opacity(0.6), radius: 7)
            line.stroke(Palette.lavaCore, style: StrokeStyle(lineWidth: 0.5, lineCap: .round, lineJoin: .round))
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

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if let s = niyyah.session ?? niyyah.finished { running(s) } else { setup }
            }
            .transition(.opacity)
            .frame(height: ExpandedView.header, alignment: .top)
            .padding(.horizontal, 22)
            .padding(.top, 8)
            NiyyahScene()
                .frame(height: ExpandedView.scene)
                .padding(.horizontal, 12)
                .padding(.top, 4)
            Group {
                if niyyah.finished != nil { endCards } else { HoldCard() }
            }
            .transition(.opacity)
            .frame(height: ExpandedView.cards)
            .padding(.horizontal, NotchState.openInset)
            .padding(.top, 8)
        }
    }

    private var setup: some View {
        // The field stops short of the whole readout, so its line never runs into "until".
        HStack(alignment: .top, spacing: 14) {
            IntentionField()
                .frame(height: 28)
            VStack(alignment: .trailing, spacing: 1) {
                Text(TimeSpan.text(Double(niyyah.minutes) * 60))
                    .font(.system(size: 23, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .contentTransition(.numericText(value: Double(niyyah.minutes)))
                    .animation(Motion.quick, value: niyyah.minutes)
                    .frame(height: 28)
                Text("until \(store.timeString(store.now.addingTimeInterval(Double(niyyah.minutes) * 60)))")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.65))
                    .contentTransition(.numericText())
                    .animation(Motion.quick, value: niyyah.minutes)
            }
            .fixedSize()
        }
    }

    private func running(_ s: NiyyahSession) -> some View {
        let ended = niyyah.finished != nil
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(s.text.isEmpty ? "Niyyah" : s.text)
                    .font(.system(size: s.text.count > 22 ? 16 : 21, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 8)
                Text(ended ? "Complete" : "\(store.countdown(to: s.end)) left")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.7))
                    .contentTransition(.numericText(countsDown: true))
                    .animation(Motion.standard, value: ended ? "" : store.countdown(to: s.end))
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
        let shape = RoundedRectangle(cornerRadius: NotchState.cardRadius, style: .continuous), amber = Palette.niyyah.accentColor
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
                .animation(Motion.quick, value: niyyah.isEditing)
        }
    }
}

/// Press and hold: the card fills with molten light, and at the end it begins (or ends).
private struct HoldCard: View {
    @EnvironmentObject var niyyah: NiyyahModel

    var body: some View {
        let isRunning = niyyah.session != nil && !niyyah.isBlessing
        ZStack {
            NiyyahCard()
            if niyyah.level > 0 {
                // Redrawn only while the light moves; full, it's a still picture.
                TimelineView(.animation(paused: !niyyah.isFlowing)) { tl in
                    let time = tl.date.timeIntervalSinceReferenceDate
                    Canvas { ctx, size in Molten.draw(&ctx, size, level: niyyah.level, time: time) }
                }
                .clipShape(RoundedRectangle(cornerRadius: NotchState.cardRadius, style: .continuous))
            }
            label(isRunning, .white)
                .shadow(color: Color(hex: 0x6A2204).opacity(0.35), radius: 2.5)
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("canvas")) } action: { niyyah.cardFrame = $0 }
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
                .foregroundStyle(color)
            if !isRunning && !niyyah.isBlessing {
                Text("Hold to begin")
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(color.opacity(0.85))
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
    @EnvironmentObject var niyyah: NiyyahModel

    var body: some View {
        let running = niyyah.session ?? niyyah.finished
        let start = running?.start ?? store.now
        let length = running?.length ?? Double(niyyah.minutes) * 60
        let reach = running == nil ? niyyah.reach : 1
        let sun = niyyah.sun(at: store.now)
        GeometryReader { geo in
            let amber = Palette.niyyah.accentColor
            ZStack(alignment: .topLeading) {
                NiyyahArc(to: 1)
                    .stroke(.white.opacity(0.22), style: StrokeStyle(lineWidth: 1, lineCap: .round))
                    .frame(width: geo.size.width, height: geo.size.height)
                // Nothing traced while the sun is still at the arc's foot.
                ZStack {
                    NiyyahArc(to: sun).stroke(Palette.lavaRim, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                    NiyyahArc(to: sun).stroke(Palette.lavaCore, style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
                }
                    .shadow(color: amber.opacity(0.8), radius: 4)
                    .opacity(sun > 0.001 ? 1 : 0)
                    .frame(width: geo.size.width, height: geo.size.height)
                PrayerStops(stops: stops(start: start, length: length, reach: reach, size: geo.size), size: geo.size)
                // A quiet hint until the sun is first moved: that's how a length is chosen.
                Label("Move the sun to set a time", systemImage: "hand.draw")
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.5))
                    .fixedSize()
                    .position(x: geo.size.width / 2, y: geo.size.height * 0.4)
                    .opacity(running == nil && !moved && !niyyah.isHolding ? 1 : 0)
                    .animation(Motion.standard, value: moved)
                    .animation(Motion.quick, value: niyyah.isHolding)
                    .allowsHitTesting(false)
                CelestialOrb(rise: 1, palette: .niyyah(warmth: niyyah.warmth), moonPhase: 0, grabbed: dragging, snapped: false)
                    .modifier(OnNiyyahArc(fraction: sun, size: geo.size))
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .animation(dragging ? Motion.quick : Motion.slow, value: sun)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { g in
                    guard running == nil, !niyyah.isHolding else { return }
                    if !dragging { dragging = true; moved = true; niyyah.isEditing = false; Haptics.grab() }
                    niyyah.choose(reach: NiyyahArc.fraction(x: g.location.x, geo.size))
                }
                .onEnded { _ in dragging = false })
        }
    }

    /// The prayers inside the length, and where each belongs on the arc.
    private func stops(start: Date, length: Double, reach: Double, size: CGSize) -> [PrayerStops.Stop] {
        guard reach > 0 else { return [] }
        return store.prayers(from: start, to: start.addingTimeInterval(length)).map { p in
            .init(title: p.kind.title, time: store.shortTimeString(p.time),
                  at: NiyyahArc.point(reach * p.time.timeIntervalSince(start) / length, size))
        }
    }

    @ViewState private var dragging = false
    @ViewState private var moved = false
}

/// The prayers along the arc: a mark on it for each, and its name and time in one row under the
/// skyline, clear of the arc, the sun and the city. Names too close together are eased apart,
/// and a fine line still leads from each to its mark.
struct PrayerStops: View {
    struct Stop: Identifiable { let title, time: String; let at: CGPoint; var id: String { title } }
    let stops: [Stop]
    let size: CGSize
    /// Room for "Maghrib", the longest name, with space between neighbours.
    private static let room: CGFloat = 46

    /// Where each name is centred: over its mark if it can be, never overlapping or cut off.
    private var centres: [CGFloat] {
        var x = stops.map { min(max($0.at.x, Self.room / 2), size.width - Self.room / 2) }
        for i in x.indices.dropFirst() { x[i] = max(x[i], x[i - 1] + Self.room) }
        // Any that were pushed past the edge push back.
        if let last = x.indices.last { x[last] = min(x[last], size.width - Self.room / 2) }
        for i in x.indices.dropLast().reversed() { x[i] = min(x[i], x[i + 1] - Self.room) }
        return x
    }

    var body: some View {
        let centres = centres, row = size.height * SunPath.horizonRatio + 13
        ZStack(alignment: .topLeading) {
            ForEach(Array(stops.enumerated()), id: \.element.id) { i, stop in
                Path { p in
                    p.move(to: CGPoint(x: stop.at.x, y: stop.at.y + 5))
                    p.addLine(to: CGPoint(x: stop.at.x, y: max(stop.at.y + 5, row - 8)))
                    p.addLine(to: CGPoint(x: centres[i], y: row - 1))
                }
                .stroke(.white.opacity(0.3), style: StrokeStyle(lineWidth: 0.75, lineJoin: .round))
                Capsule().fill(.white.opacity(0.95)).frame(width: 1.5, height: 9).position(stop.at)
                VStack(spacing: 0) {
                    Text(stop.title).font(.system(size: 9.5, weight: .semibold, design: .rounded))
                    Text(stop.time).font(.system(size: 9.5, weight: .medium, design: .rounded)).monospacedDigit()
                        .foregroundStyle(.white.opacity(0.75))
                }
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.3), radius: 1.5)
                .fixedSize()
                .position(x: centres[i], y: row + 12)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }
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

