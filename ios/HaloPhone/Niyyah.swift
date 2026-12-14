import SwiftUI
import UserNotifications

/// A length of time set aside for one intention. It runs alongside the prayer times.
struct NiyyahSession: Codable, Equatable {
    var start: Date
    var length: TimeInterval
    var text: String

    var end: Date { start.addingTimeInterval(length) }
    /// What was written, or a plain word for it where nothing was.
    var title: String { text.isEmpty ? "Intention" : text }
    func progress(at t: Date) -> Double { min(1, max(0, t.timeIntervalSince(start) / max(1, length))) }
}

/// Niyyah, as on the Mac: setting one up, holding to begin, the one that's running, and its end.
@MainActor
final class NiyyahModel: ObservableObject {
    @Published var text = ""
    @Published var isEditing = false
    @Published private(set) var step = 0
    @Published private(set) var session: NiyyahSession? {
        didSet {
            save()
            if session != oldValue { NextPrayerActivity.niyyahChanged(session); scheduleEnd() }
        }
    }
    /// One that has run its course and waits for "Done" or "+15 min".
    @Published private(set) var finished: NiyyahSession?
    /// When the last one finished, so the notch can open for it.
    @Published private(set) var finishedAt: Date?

    /// How full the card is with light, 0 to 1.
    @Published private(set) var level = 0.0
    @Published private(set) var isFlowing = false
    @Published private(set) var isHolding = false
    /// The moment after it begins: the card says Bismillah.
    @Published private(set) var isBlessing = false
    @Published private(set) var burstAt: Date?
    @Published private(set) var pulse = 0.0
    /// The hold lights a new one (rather than ending the one that's running).
    @Published private(set) var holdBegins = true

    /// Where the bar and the card are in the panel: the embers fly between them.
    var barFrame: CGRect = .zero
    var cardFrame: CGRect = .zero

    /// Every 5 min to 1 h, every 15 to 3 h, every 30 to 8 h.
    static let steps: [Int] = Array(stride(from: 15, through: 60, by: 5)) + Array(stride(from: 75, through: 180, by: 15))
        + Array(stride(from: 210, through: 480, by: 30))

    var minutes: Int { Self.steps[step] }
    var reach: Double { Double(step) / Double(Self.steps.count - 1) }

    init() { restore() }

    func sun(at now: Date) -> Double { finished != nil ? 1 : session?.progress(at: now) ?? reach }

    /// The city asleep (0) or lit by an intention (1).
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

    static func label(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        return h == 0 ? "\(m)m" : m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }

    func progress(at now: Date) -> Double? { session?.progress(at: now) }

    // MARK: Keeping it

    private let defaults = UserDefaults.standard
    private static let key = "niyyah.session"

    private func restore() {
        guard let data = defaults.data(forKey: Self.key),
              let saved = try? JSONDecoder().decode(NiyyahSession.self, from: data) else { return }
        if Date().timeIntervalSince(saved.end) > 3600 { defaults.removeObject(forKey: Self.key) }
        else { session = saved; level = 1 }
    }

    private func save() {
        if let session, let data = try? JSONEncoder().encode(session) { defaults.set(data, forKey: Self.key) }
        else { defaults.removeObject(forKey: Self.key) }
    }

    /// A quiet notification for its end, in case Halo isn't open then.
    private func scheduleEnd() {
        let id = "niyyah.end"
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
        guard let s = session, s.end > Date() else { return }
        let content = UNMutableNotificationContent()
        content.title = s.title
        content.body = "The time you gave it is complete."
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, s.end.timeIntervalSinceNow), repeats: false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    // MARK: Running

    func tick(_ now: Date) {
        if let s = session, now >= s.end, !isFinishing { finish(s) }
    }

    private func begin() {
        session = NiyyahSession(start: Date(), length: Double(minutes) * 60,
                                text: text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private var isFinishing = false

    private func finish(_ s: NiyyahSession) {
        swell()
        Haptics.signal(strong: true)
        isFinishing = true
        isHolding = false
        holdBegins = true
        flow()
        DispatchQueue.main.asyncAfter(deadline: .now() + Motion.slowTime + Motion.fadeTime) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                withAnimation(Motion.standard) {
                    self.finished = s
                    self.session = nil
                    self.isFinishing = false
                }
                self.finishedAt = Date()
            }
        }
    }

    func done() {
        Haptics.flip()
        withAnimation(Motion.standard) { finished = nil; reset() }
    }

    private func reset() { text = ""; step = 0 }

    func extend() {
        guard let f = finished else { return }
        Haptics.flip()
        let now = Date()
        withAnimation(Motion.standard) {
            finished = nil
            session = NiyyahSession(start: f.start, length: now.timeIntervalSince(f.start) + 15 * 60, text: f.text)
        }
        flow()
    }

    /// `-HaloNiyyah <minutes elapsed>` on launch: one already under way, for checking.
    func preview(elapsed: Double, length: Double, text: String) {
        session = NiyyahSession(start: Date().addingTimeInterval(-elapsed), length: length, text: text)
        defaults.removeObject(forKey: Self.key)      // only for this launch
        level = 1
    }

    private func swell() {
        withAnimation(Motion.slow) { pulse = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + Motion.slowTime) { [weak self] in
            MainActor.assumeIsolated { withAnimation(Motion.fade) { self?.pulse = 0 } }
        }
    }

    // MARK: Press and hold

    private var timer: Timer?
    private var lastStep: TimeInterval = 0
    private var speed = 0.0

    nonisolated static let beginTime = 3.0
    private var holdTime: Double { holdBegins ? Self.beginTime : 1.5 }
    private var held: Double { holdBegins ? level : 1 - level }

    func press() {
        guard !isHolding, !isBlessing, finished == nil, !isFinishing else { return }
        isEditing = false
        isHolding = true
        holdBegins = session == nil
        // Pressed again before the light has settled, it carries on from there.
        Haptics.hold(holdBegins ? Haptics.kindling : Haptics.embers, from: held * holdTime, rising: holdBegins)
        flow()
    }

    func release() {
        if isHolding { Haptics.letGo() }
        isHolding = false
    }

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
        let now = ProcessInfo.processInfo.systemUptime, dt = min(0.05, now - lastStep)
        lastStep = now
        if isHolding {
            speed = (holdBegins ? 1 : -1) / holdTime
            level = min(1, max(0, level + speed * dt))
            if held >= 1 { complete() }
        } else {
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
        isHolding = false
        speed = 0
        guard holdBegins else {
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

// MARK: - The Niyyah tab

/// Niyyah: write what this time is for, give it a length, and hold to begin. The city sleeps until
/// the intention lights it, then the sun crosses it in the time you gave.
struct NiyyahScreen: View {
    @EnvironmentObject var store: PhoneStore
    @EnvironmentObject var niyyah: NiyyahModel

    var body: some View {
        GeometryReader { g in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    Group {
                        if let s = niyyah.session ?? niyyah.finished { running(s) } else { setup }
                    }
                    .overlay(alignment: .topTrailing) { SettingsButton(tab: .niyyah, size: 48) }
                    .padding(.horizontal, 20)
                    .transition(.opacity)
                    if let today = store.today {
                        scene(today, width: g.size.width)
                            .frame(minHeight: 170, maxHeight: .infinity)
                            .padding(.top, 8)
                    } else {
                        Spacer(minLength: 0)
                    }
                    controls
                        .padding(.horizontal, 20)
                        .padding(.bottom, 20)
                }
                .padding(.top, 14)
                .frame(minHeight: g.size.height)
                .overlay(Embers())
                .coordinateSpace(name: "panel")
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.immediately)
        }
        // The field is near the top: the keyboard covers the city and moves nothing.
        .ignoresSafeArea(.keyboard)
        .background(sky)
    }

    /// The hour's stars, warming to candlelight as the intention catches.
    private var sky: some View {
        let warm = Palette.niyyah.skyBottom.color
        return ZStack {
            HaloSky()
            // Brightest behind the city, where the candle is, and gone again by the foot of the screen.
            LinearGradient(stops: [.init(color: warm.opacity(0), location: 0), .init(color: warm.opacity(0.1), location: 0.3),
                                   .init(color: warm.opacity(0.5), location: 0.7), .init(color: warm.opacity(0.12), location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .opacity(niyyah.warmth)
        }
        .ignoresSafeArea()
    }

    private func title(_ small: String, _ large: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(small)
                .font(.fit(12, .semibold))
                .foregroundStyle(.white.opacity(0.6))
            Text(large)
                .font(.fit(30, .bold))
                .foregroundStyle(.white)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.trailing, 60)      // clear of the gear
        .accessibilityElement(children: .combine)
    }

    /// The length, as large as Today sets its countdown.
    private func length(_ big: String, _ small: String, steady: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(big)
                .font(.system(size: 64, weight: .light, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(small)
                .font(.fit(20, .regular))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.6))
                .contentTransition(.numericText())
                .lineLimit(1)
                // Set from the right, so it stays put as the length beside it grows.
                .frame(maxWidth: .infinity, alignment: steady ? .trailing : .leading)
        }
        .animation(Motion.quick, value: big + small)
        .accessibilityElement(children: .combine)
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 0) {
            title("NIYYAH", "Set an intention")
            IntentionField()
                .padding(.top, 18)
            length(NiyyahModel.label(niyyah.minutes),
                   "until \(store.localTimeString(store.now.addingTimeInterval(Double(niyyah.minutes) * 60)))", steady: true)
                .padding(.top, 18)
        }
    }

    private func running(_ s: NiyyahSession) -> some View {
        let ended = niyyah.finished != nil
        return VStack(alignment: .leading, spacing: 0) {
            title(ended ? "COMPLETE" : "NIYYAH", s.title)
            length(ended ? NiyyahModel.label(Int((s.length / 60).rounded())) : store.countdown(to: s.end), ended ? "kept" : "left")
                .padding(.top, 14)
            CandleBar(progress: ended ? 1 : niyyah.progress(at: store.now) ?? 0, height: 3, pulse: niyyah.pulse)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("panel")) } action: { niyyah.barFrame = $0 }
                .padding(.top, 10)
            Text("\(ended ? "Ended" : "Ends") at \(store.localTimeString(s.end))")
                .font(.fit(13, .medium))
                .foregroundStyle(.white.opacity(0.6))
                .padding(.top, 10)
        }
    }

    @ViewBuilder private var controls: some View {
        if niyyah.finished != nil {
            HStack(spacing: 10) {
                EndButton(title: "+15 min", tinted: false) { niyyah.extend() }
                EndButton(title: "Done", tinted: true) { niyyah.done() }
            }
            .transition(.opacity)
        } else if niyyah.session != nil && !niyyah.isBlessing {
            HoldToEnd()
                .frame(maxWidth: .infinity)
                .transition(.opacity)
        } else {
            VStack(spacing: 14) {
                HoldToBegin()
                Text("“Actions are only by intentions.”  Bukhari 1")
                    .font(.fit(13, .medium))
                    .foregroundStyle(.white.opacity(0.6))
                    .opacity(niyyah.isBlessing ? 0 : 1)
            }
            .transition(.opacity)
        }
    }

    /// The candle's arc over the sleeping city, standing low in the room.
    private func scene(_ today: DaySchedule, width: CGFloat) -> some View {
        GeometryReader { geo in
            // Today's own proportions: a low arc, wide and calm, with the sky left open above it.
            let size = CGSize(width: geo.size.width - 24, height: 158)
            let heat = niyyah.heat
            ZStack(alignment: .top) {
                RadialGradient(colors: [Color(hex: 0xFFC068), Color(hex: 0xFF7A22).opacity(0.55),
                                        Color(hex: 0xD04A14).opacity(0.22), .clear],
                               center: .center, startRadius: 0, endRadius: 220)
                    .frame(width: 460, height: 460)
                    .scaleEffect(x: 1.15, y: 0.5 + 0.25 * heat)
                    .offset(y: size.height * SunPath.horizonRatio - 230)
                    .opacity(heat)
                    .blendMode(.plusLighter)
                    .frame(width: size.width, height: size.height, alignment: .top)
                    .allowsHitTesting(false)
                SceneGround(palette: store.steadyPalette, schedule: today, size: size,
                            orbX: NiyyahArc.point(niyyah.sun(at: store.now), size).x, orbAbove: true,
                            candle: niyyah.warmth, warmth: niyyah.warmth, sleeps: true)
                    .mask {
                        // Wider than the scene: the city runs past both screen edges, so only its foot fades.
                        LinearGradient(stops: [.init(color: .white, location: 0), .init(color: .white, location: 0.72),
                                               .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
                            .padding(.horizontal, -60)
                    }
                NiyyahScene()
            }
            .frame(width: size.width, height: size.height)
            .padding(.horizontal, 12)
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }
}

private struct EndButton: View {
    let title: String
    let tinted: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.fit(17, .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 60)
                .background(GlassSurface(shape: RoundedRectangle(cornerRadius: HaloCorner.large, style: .continuous),
                                         tint: tinted ? Palette.niyyah.accentColor : nil))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressDim())
    }
}

/// Where the intention is written: a sheet of glass with room for a few lines. Return, or a tap
/// outside, puts the keyboard away.
private struct IntentionField: View {
    @EnvironmentObject var niyyah: NiyyahModel
    @FocusState private var focused: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: HaloCorner.large, style: .continuous)
        TextField("", text: $niyyah.text, prompt: Text("What is this time for?").foregroundColor(.white.opacity(0.5)), axis: .vertical)
            .font(.fit(20, .medium))
            .foregroundStyle(.white)
            .tint(Palette.niyyah.accentColor)
            .lineLimit(3, reservesSpace: true)
            .submitLabel(.done)
            .focused($focused)
            .padding(18)
            .background(GlassSurface(shape: shape))
            .contentShape(shape)
            .onTapGesture { focused = true }
            .onChange(of: niyyah.text) { _, new in
                if new.contains("\n") { niyyah.text = new.replacingOccurrences(of: "\n", with: ""); focused = false }
                else if new.count > 120 { niyyah.text = String(new.prefix(120)) }
            }
            .onChange(of: focused) { _, f in if f { Haptics.open() }; niyyah.isEditing = f }
            .onChange(of: niyyah.isEditing) { _, e in if !e { focused = false } }
            .accessibilityLabel("Your intention")
    }
}

private extension View {
    /// Held while a finger is down on it.
    func holds(_ niyyah: NiyyahModel, armed: Binding<Bool>) -> some View {
        contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard armed.wrappedValue, !niyyah.isHolding else { return }
                    armed.wrappedValue = false
                    niyyah.press()
                }
                .onEnded { _ in armed.wrappedValue = true; niyyah.release() })
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits([.isButton, .allowsDirectInteraction])
    }
}

/// Press and hold: the bar fills with molten light, and full, it begins.
private struct HoldToBegin: View {
    @EnvironmentObject var niyyah: NiyyahModel
    @State private var armed = true

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: HaloCorner.large, style: .continuous)
        ZStack {
            GlassSurface(shape: shape)
            if niyyah.level > 0 {
                TimelineView(.animation(paused: !niyyah.isFlowing)) { tl in
                    let time = tl.date.timeIntervalSinceReferenceDate
                    Canvas { ctx, size in Molten.draw(&ctx, size, level: niyyah.level, time: time) }
                }
                .clipShape(shape)
            }
            Text(niyyah.isBlessing ? "Bismillah" : "Hold to begin")
                .font(.fit(17, .semibold))
                .foregroundStyle(.white)
                .contentTransition(.opacity)
                .animation(Motion.standard, value: niyyah.isBlessing)
                .shadow(color: Color(hex: 0x6A2204).opacity(0.35), radius: 2.5)
        }
        .frame(height: 64)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("panel")) } action: { niyyah.cardFrame = $0 }
        .holds(niyyah, armed: $armed)
        .accessibilityHint("Touch and hold to begin")
    }
}

/// Ending is the quiet one: a small capsule whose light burns down as it's held, and is out when it ends.
private struct HoldToEnd: View {
    @EnvironmentObject var niyyah: NiyyahModel
    @State private var armed = true

    var body: some View {
        let ending = niyyah.isFlowing && !niyyah.holdBegins
        Text("Hold to end")
            .font(.fit(15, .semibold))
            .foregroundStyle(.white.opacity(0.8))
            .padding(.horizontal, 26)
            .frame(minHeight: 48)
            .background(alignment: .leading) {
                // Embers, with no edge: the light draws back to one side and dies there.
                let l = niyyah.level, ember = Palette.niyyah.accentColor
                LinearGradient(stops: [.init(color: ember.opacity(0.6 * min(1, l * 1.6)), location: 0),
                                       .init(color: ember.opacity(0.42 * l), location: max(0.01, l * 0.7)),
                                       .init(color: ember.opacity(0), location: min(1, max(0.02, l * 1.25)))],
                               startPoint: .leading, endPoint: .trailing)
                    .opacity(ending ? 1 : 0)
                    .animation(Motion.quick, value: ending)
                    .clipShape(Capsule())
            }
            .background(GlassCapsule())
            .holds(niyyah, armed: $armed)
            .accessibilityHint("Touch and hold to end")
    }
}

// MARK: - Scene

/// The city by candlelight under a single arc. Setting up, the arc as far as the sun is the
/// length chosen (drag the sun to set it); running, the whole arc is, and the sun crosses it.
struct NiyyahScene: View {
    @EnvironmentObject var store: PhoneStore
    @EnvironmentObject var niyyah: NiyyahModel
    @State private var dragging = false
    /// Said until the sun has been dragged once, ever.
    @AppStorage("niyyah.knowsSun") private var knowsSun = false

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
                ZStack {
                    NiyyahArc(to: sun).stroke(Palette.lavaRim, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                    NiyyahArc(to: sun).stroke(Palette.lavaCore, style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
                }
                .shadow(color: amber.opacity(0.8), radius: 4)
                .opacity(sun > 0.001 ? 1 : 0)
                .frame(width: geo.size.width, height: geo.size.height)
                ForEach(reach > 0 ? store.prayers(from: start, to: start.addingTimeInterval(length)) : [], id: \.time) { p in
                    let into = p.time.timeIntervalSince(start)
                    let at = NiyyahArc.point(reach * into / length, geo.size)
                    Capsule().fill(.white.opacity(0.9)).frame(width: 1.5, height: 9).position(at)
                    Text("\(p.kind.title) in \(NiyyahModel.label(Int((into / 60).rounded())))")
                        .font(.fit(12, .semibold))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.3), radius: 1.5)
                        .fixedSize()
                        // Under the arc, towards its middle, clear of the line.
                        .position(x: at.x + max(-62, min(62, (geo.size.width / 2 - at.x) * 0.6)), y: at.y + 24)
                }
                if running == nil && !dragging && !knowsSun {
                    Text("Drag the sun to set the length")
                        .font(.fit(13, .medium))
                        .foregroundStyle(.white.opacity(0.7))
                        .fixedSize()
                        .position(x: geo.size.width / 2, y: geo.size.height * SunPath.horizonRatio * 0.55)
                        .transition(.opacity)
                }
                CelestialOrb(rise: 1, palette: .niyyah(warmth: niyyah.warmth), moonPhase: 0, grabbed: dragging,
                             snapped: false, size: 14)
                    .modifier(OnNiyyahArc(fraction: sun, size: geo.size))
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .animation(dragging ? Motion.quick : Motion.slow, value: sun)
            .animation(Motion.standard, value: dragging)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { g in
                    guard running == nil, !niyyah.isHolding else { return }
                    if !dragging { dragging = true; niyyah.isEditing = false; Haptics.grab() }
                    niyyah.choose(reach: NiyyahArc.fraction(x: g.location.x, geo.size))
                }
                .onEnded { _ in dragging = false; if niyyah.step > 0 { withAnimation(Motion.standard) { knowsSun = true } } })
            .accessibilityElement()
            .accessibilityLabel("Length")
            .accessibilityValue(NiyyahModel.label(niyyah.minutes))
            .accessibilityAdjustableAction { d in
                let f = niyyah.reach + (d == .increment ? 1 : -1) / Double(NiyyahModel.steps.count - 1)
                niyyah.choose(reach: f)
            }
        }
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
                       y: horizon - (horizon - 14) * CGFloat(sin(.pi * min(1, max(0, f)))))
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

private struct OnNiyyahArc: ViewModifier, Animatable {
    var fraction: Double
    let size: CGSize
    var animatableData: Double { get { fraction } set { fraction = newValue } }
    func body(content: Content) -> some View { content.position(NiyyahArc.point(fraction, size)) }
}

// MARK: - Fire

/// The light in the held card: a smooth, glowing liquid, deep orange and warm at its surface.
enum Molten {
    static func surface(_ x: CGFloat, _ size: CGSize, level: Double, time: Double) -> CGFloat {
        let u = Double(x / max(1, size.width))
        let swell = sin(.pi * min(1, max(0, level)))
        let wave: Double = 2.6 * sin(u * 5.5 - time * 1.3) + 1.1 * sin(u * 9 + time * 0.9 + 1)
        let lean: Double = (0.5 - u) * 30 * swell * (1 - level)
        let edge = Double(min(x, size.width - x)), cling: Double = 4 * exp(-edge / 7) * min(1, level * 6)
        let depth: Double = level * (Double(size.height) + 10)
        let roll: Double = wave * (0.25 + 0.75 * swell) * min(1, level * 5)
        return size.height + 3 - CGFloat(depth + roll + lean + cling)
    }

    static func line(_ size: CGSize, level: Double, time: Double) -> Path {
        var p = Path()
        for x in stride(from: CGFloat(0), through: size.width + 4, by: 4) {
            let pt = CGPoint(x: min(x, size.width), y: surface(min(x, size.width), size, level: level, time: time))
            if x == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        return p
    }

    static func draw(_ ctx: inout GraphicsContext, _ size: CGSize, level: Double, time: Double) {
        var body = line(size, level: level, time: time)
        body.addLine(to: CGPoint(x: size.width, y: size.height + 4))
        body.addLine(to: CGPoint(x: 0, y: size.height + 4))
        body.closeSubpath()
        let edge = line(size, level: level, time: time)
        let top = max(-4, surface(size.width / 2, size, level: level, time: time))
        ctx.drawLayer { c in
            c.addFilter(.blur(radius: 10))
            c.opacity = 0.7
            c.fill(body, with: .color(Color(hex: 0xFF8226)))
        }
        ctx.fill(body, with: .linearGradient(
            Gradient(stops: [.init(color: Color(hex: 0xFFB347), location: 0), .init(color: Color(hex: 0xFF9430), location: 0.3),
                             .init(color: Color(hex: 0xFF7A1A), location: 0.66), .init(color: Color(hex: 0xF56A18), location: 1)]),
            startPoint: CGPoint(x: 0, y: top - 3), endPoint: CGPoint(x: 0, y: max(top + 20, size.height))))
        ctx.clip(to: body)
        ctx.drawLayer { c in
            c.addFilter(.blur(radius: 4))
            c.stroke(edge, with: .color(Color(hex: 0xFFC978).opacity(0.9)), lineWidth: 6)
        }
        ctx.stroke(edge, with: .color(Color(hex: 0xFFE3B0).opacity(0.7)), lineWidth: 1)
    }
}

/// Fire over the panel while an intention is held: soft heat off the liquid and embers rising
/// from it; when it catches, they rush up into the niyyah's line. Drawn only then.
struct Embers: View {
    @EnvironmentObject var niyyah: NiyyahModel

    private struct Mote { let from, size, sway, along, phase: Double }
    private static let motes: [Mote] = {
        var r = SeededRandom(seed: 11)
        return (0..<48).map { _ in
            Mote(from: r.next() * 0.8, size: 0.9 + 1.5 * r.next(), sway: r.next() * 2 - 1, along: r.next(),
                 phase: r.next() * 2 * .pi)
        }
    }()

    var body: some View {
        let active = niyyah.level > 0 && niyyah.session == nil && niyyah.finished == nil || niyyah.burstAt != nil
        if active {
            TimelineView(.animation) { tl in
                Canvas { ctx, _ in
                    let card = niyyah.cardFrame
                    let time = tl.date.timeIntervalSinceReferenceDate
                    let burst = niyyah.burstAt.map { tl.date.timeIntervalSince($0) }
                    flames(&ctx, card: card, time: time, burst: burst)
                    ctx.blendMode = .plusLighter
                    embers(&ctx, card: card, time: time, burst: burst)
                    if let burst { rush(&ctx, card: card, bar: niyyah.barFrame, time: time, burst: burst) }
                }
            }
            .allowsHitTesting(false)
        }
    }

    private static func fire(_ heat: Double) -> Color {
        let stops = [RGB(0xA83A10), RGB(0xEE5F18), RGB(0xFF8426), RGB(0xFFBE58), RGB(0xFFEFC4)]
        let x = min(0.999, max(0, heat)) * Double(stops.count - 1), i = Int(x)
        return stops[i].mix(stops[i + 1], x - Double(i)).color
    }

    private static func curl(_ y: Double, _ t: Double, _ phase: Double) -> Double {
        sin(y * 0.045 + t * 1.9 + phase) * 0.6 + sin(y * 0.1 - t * 2.7 + phase * 2.3) * 0.3
            + sin(y * 0.021 + t * 0.8 + phase) * 0.5
    }

    private func strength(_ burst: Double?) -> Double { burst.map { max(0, 1 - $0 / 0.9) } ?? niyyah.level }

    private func flames(_ ctx: inout GraphicsContext, card: CGRect, time: Double, burst: Double?) {
        let p = min(1, max(0, (strength(burst) - 0.45) / 0.5)), power = p * p * (3 - 2 * p)
        guard power > 0.02 else { return }
        let width = Double(card.width), count = 18
        ctx.drawLayer { c in
            c.addFilter(.blur(radius: 8))
            for (i, m) in Self.motes.prefix(count).enumerated() {
                let x = (Double(i) + 0.5 + 0.5 * m.sway) / Double(count) * width
                let beat = sin(time * (1.7 + 1.2 * m.along) + m.phase)
                let tall = (16 + 30 * power * (0.4 + 0.6 * m.along)) * (1 + 0.22 * beat)
                let foot = Double(card.minY) + max(0, Double(Molten.surface(x, card.size, level: niyyah.level, time: time))) + 4
                let lean = Self.curl(foot - tall, time, m.phase) * 6
                let cx = Double(card.minX) + x, half = 14.0
                var flame = Path()
                flame.move(to: CGPoint(x: cx - half, y: foot))
                flame.addQuadCurve(to: CGPoint(x: cx + lean, y: foot - tall), control: CGPoint(x: cx - half * 0.7, y: foot - tall * 0.5))
                flame.addQuadCurve(to: CGPoint(x: cx + half, y: foot), control: CGPoint(x: cx + half * 0.7, y: foot - tall * 0.5))
                flame.closeSubpath()
                c.fill(flame, with: .linearGradient(
                    Gradient(colors: [Self.fire(0.55).opacity(0.5 * power), Self.fire(0.3).opacity(0)]),
                    startPoint: CGPoint(x: 0, y: foot), endPoint: CGPoint(x: 0, y: foot - tall)))
            }
        }
    }

    private func embers(_ ctx: inout GraphicsContext, card: CGRect, time: Double, burst: Double?) {
        let power = strength(burst)
        for m in Self.motes.prefix(Int(26 * min(1, power * 1.3))) {
            let life = 1.1 + 1.1 * m.along
            let turn = time / life + m.phase
            let p = turn - floor(turn)
            let x = (m.from * 1.25 + floor(turn) * 0.618).truncatingRemainder(dividingBy: 1) * Double(card.width)
            let base = Double(card.minY + max(0, Molten.surface(x, card.size, level: niyyah.level, time: time)))
            let climb = (50 + 90 * m.along) * (0.5 + 0.5 * power)
            func at(_ q: Double) -> CGPoint {
                let y = base - climb * (1 - pow(1 - q, 1.6))
                return CGPoint(x: Double(card.minX) + x + Self.curl(y, time, m.phase) * 20 * q + m.sway * 12 * q, y: y)
            }
            let flicker = 0.85 + 0.15 * sin(time * (6 + 4 * m.along) + m.phase * 5)
            spark(&ctx, trail: (0..<6).map { at(max(0, p - 0.018 * Double($0))) }, size: m.size * (1 - 0.5 * p),
                  heat: 0.72 - 0.62 * p, alpha: min(1, p * 12) * pow(1 - p, 0.8) * flicker * min(1, power * 2))
        }
    }

    /// As it catches: every ember rushes from the card up into the line.
    private func rush(_ ctx: inout GraphicsContext, card: CGRect, bar: CGRect, time: Double, burst: Double) {
        let origin = CGPoint(x: card.midX, y: card.midY)
        for m in Self.motes {
            func at(_ b: Double) -> CGPoint {
                let q = min(1, max(0, (b - m.from * 0.3) / 0.85))
                let e = q * q * (3 - 2 * q), target = CGPoint(x: bar.minX + bar.width * m.along, y: bar.midY)
                let y = origin.y + (target.y - origin.y) * e
                let loose = sin(.pi * e)
                return CGPoint(x: origin.x + (target.x - origin.x) * pow(e, 0.8) + loose * (46 * m.sway + 14 * Self.curl(y, time, m.phase)),
                               y: y)
            }
            let fade = burst < 0.95 ? 1 : max(0, 1 - (burst - 0.95) / 0.55)
            spark(&ctx, trail: (0..<6).map { at(burst - 0.016 * Double($0)) }, size: m.size, heat: 0.62, alpha: fade)
        }
    }

    private func spark(_ ctx: inout GraphicsContext, trail: [CGPoint], size s: Double, heat: Double, alpha: Double) {
        guard alpha > 0.02, let p = trail.first, let last = trail.last else { return }
        let color = Self.fire(heat), r = s * 4.5, alpha = alpha * 0.8
        ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                 with: .radialGradient(Gradient(colors: [color.opacity(0.45 * alpha), color.opacity(0)]), center: p,
                                       startRadius: 0, endRadius: r))
        var tail = Path()
        tail.addLines(trail)
        ctx.stroke(tail, with: .linearGradient(Gradient(colors: [color.opacity(0.5 * alpha), color.opacity(0)]),
                                               startPoint: p, endPoint: last),
                   style: StrokeStyle(lineWidth: s * 0.7, lineCap: .round, lineJoin: .round))
        ctx.fill(Path(ellipseIn: CGRect(x: p.x - s / 2, y: p.y - s / 2, width: s, height: s)),
                 with: .color(Self.fire(min(1, heat + 0.22)).opacity(alpha)))
    }
}
