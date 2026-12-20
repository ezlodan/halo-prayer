import AppKit
import SwiftUI
import ServiceManagement
import Adhan

/// The welcome: a seven-second intro in which the sun crosses the user's own skyline once,
/// sunrise to sunset, then settles on now under a three-step setup card. Done shrinks the window up into the notch.
@MainActor
final class OnboardingWindow: NSObject, NSWindowDelegate {
    static let doneKey = "onboarded.v1"

    /// True on first run, or when launched with `--onboarding`.
    static var needed: Bool {
        !UserDefaults.standard.bool(forKey: doneKey) || CommandLine.arguments.contains("--onboarding")
    }

    private var window: WelcomeWindow?

    func show(store: PrayerStore, notch: NotchController) {
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let size = OnboardingView.size
        let view = OnboardingView(store: store, state: notch.state) { [weak self] openAtLogin in
            self?.finish(openAtLogin: openAtLogin, notch: notch)
        }
        let w = WelcomeWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.isMovableByWindowBackground = true
        w.appearance = NSAppearance(named: .darkAqua)
        w.backgroundColor = .black
        w.isReleasedWhenClosed = false
        w.minSize = NSSize(width: 1, height: 1)
        // A clean, full-bleed scene: only the close button, and it stays quiet.
        w.standardWindowButton(.miniaturizeButton)?.isHidden = true
        w.standardWindowButton(.zoomButton)?.isHidden = true
        w.delegate = self
        let host = NSHostingView(rootView: view)
        host.sizingOptions = []
        w.contentView = host
        // With a full-size content view the frame is the whole window, title bar included.
        w.setFrame(NSRect(origin: .zero, size: size), display: false)
        w.center()
        window = w
        Haptics.isMuted = true
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Tear the SwiftUI tree down with the window so no timeline keeps running.
    func windowWillClose(_ notification: Notification) {
        guard let w = notification.object as? NSWindow, w === window else { return }
        w.contentView = nil
        window = nil
        HapticLog.zero = nil
        Haptics.isMuted = false
        IntroSound.shared.stop()
    }

    private func finish(openAtLogin: Bool, notch: NotchController) {
        UserDefaults.standard.set(true, forKey: Self.doneKey)
        do {
            if openAtLogin {
                if SMAppService.mainApp.status != .enabled { try SMAppService.mainApp.register() }
            } else if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            NSLog("Open at login: \(error)")
        }
        guard let w = window else { notch.peek(); return }
        shrinkIntoNotch(w) {
            w.close()
            notch.peek(quietly: true)
        }
    }

    /// Animates the window up into the notch: its frame eases toward a notch-sized rect at the
    /// top centre of the notch screen, fading out over the last part.
    private func shrinkIntoNotch(_ w: WelcomeWindow, completion: @escaping @MainActor () -> Void) {
        let screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? w.screen
        guard let screen else { completion(); return }
        let f = screen.frame
        var notch = CGSize(width: 185, height: max(24, f.maxY - screen.visibleFrame.maxY))
        if screen.safeAreaInsets.top > 0, let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea {
            notch = CGSize(width: f.width - l.width - r.width, height: screen.safeAreaInsets.top)
        }
        let target = NSRect(x: f.midX - notch.width / 2, y: f.maxY - notch.height,
                            width: notch.width, height: notch.height)
        w.freeFrame = true
        w.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 4)
        w.hasShadow = false
        // Stepped by hand (eased in and out) rather than through the window's
        // animator: the animator resizes the window without laying the SwiftUI content out
        // again, so the scene was cropped instead of shrinking with it.
        let from = w.frame
        let duration = Motion.slowTime
        let began = CACurrentMediaTime()
        func lerp(_ a: CGFloat, _ b: CGFloat, _ x: CGFloat) -> CGFloat { a + (b - a) * x }
        let timer = Timer(timeInterval: 1.0 / 120.0, repeats: true) { timer in
            MainActor.assumeIsolated {
                let p = min(1, (CACurrentMediaTime() - began) / duration)
                let e = CGFloat(p * p * (3 - 2 * p))
                w.setFrame(NSRect(x: lerp(from.minX, target.minX, e), y: lerp(from.minY, target.minY, e),
                                  width: lerp(from.width, target.width, e), height: lerp(from.height, target.height, e)),
                           display: true)
                // Fades out over the last half, easing in.
                let fade = max(0, (p - 0.5) / 0.5)
                w.alphaValue = 1 - fade * fade
                if p >= 1 {
                    timer.invalidate()
                    completion()
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
    }
}

/// Lets the Done animation move the window over the menu bar, into the notch.
final class WelcomeWindow: NSWindow {
    var freeFrame = false
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        freeFrame ? frameRect : super.constrainFrameRect(frameRect, to: screen)
    }
}

// MARK: - Haptics

/// The intro's haptics: the sun turns a dial. One identical click for every equal step it takes
/// from horizon to horizon, and nothing else. The steps are even in distance, so the clicks
/// gather speed and slow down again exactly as the sun does.
@MainActor
enum IntroHapticTrack {
    /// Steps from horizon to horizon: at the sun's fastest, one about every 0.15 s. Kept light.
    static let steps = 16

    /// When click `k` is due, in seconds into the intro.
    private static func time(_ k: Int, _ day: IntroDay) -> Double {
        let up = day.set.timeIntervalSince(day.rise)
        let at = day.rise.timeIntervalSince(day.from) + up * Double(k) / Double(steps)
        return Beat.time(sweep: at / day.to.timeIntervalSince(day.from))
    }

    static func play(start: () -> Date, skipping: () -> Bool, schedule: () -> DaySchedule?) async {
        for k in 0...steps {
            while !Task.isCancelled && !skipping() {
                var wait = 5.0
                if let d = schedule() {
                    wait = (time(k, IntroDay(schedule: d)) - Date().timeIntervalSince(start())) * 1000
                    if wait <= 0 { break }
                }
                try? await Task.sleep(for: .milliseconds(min(5, max(1, wait))))
            }
            guard !Task.isCancelled, !skipping() else { return }
            IntroHaptics.click(k + 1)
        }
    }

    /// The choir for this day: it follows the sun.
    static func score(_ schedule: DaySchedule?) -> IntroSound.Score? {
        schedule.map(IntroDay.init).map { day in
            IntroSound.Score(length: Beat.cardDone, rise: day.sunrise, peak: Beat.noon, fade: Beat.cardIn) { day.voice($0) }
        }
    }

    /// `--sound-test`: the intro's sound alone, with no window or haptics, twice: as on a first
    /// run and then a replay.
    static func soundTest() async {
        setvbuf(stdout, nil, _IOLBF, 0)
        guard let score = score(OnboardingView.fallbackSchedule) else { return }
        for _ in 1...2 {
            await IntroSound.shared.prepare(score) { print($0) }
            IntroSound.shared.play(zero: ProcessInfo.processInfo.systemUptime + 0.1) { print($0) }
            try? await Task.sleep(for: .seconds(IntroSound.isOn ? score.length + 1 : 0.1))
        }
    }

    /// `--haptic-test`: the intro's haptics and sound, with no window, printing each actuation.
    static func test() async {
        setvbuf(stdout, nil, _IOLBF, 0)
        print("Rest a finger on the trackpad.",
              TrackpadActuator.shared.isAvailable ? "Trackpad actuator: active." : "Trackpad actuator: unavailable, using the public API.")
        let store = PrayerStore()
        store.start(requestLocation: false)
        try? await Task.sleep(for: .seconds(1))
        if let score = score(store.today ?? OnboardingView.fallbackSchedule) {
            await IntroSound.shared.prepare(score) { print($0) }
        }
        let start = Date(), zero = ProcessInfo.processInfo.systemUptime
        IntroHaptics.log = { print(String(format: "%.3fs ", $0 - zero), $1) }
        IntroSound.shared.play(zero: zero) { print($0) }
        await play(start: { start }, skipping: { false },
                   schedule: { store.today ?? OnboardingView.fallbackSchedule })
        try? await Task.sleep(for: .milliseconds(300))
    }
}

// MARK: - Root

struct OnboardingView: View {
    static let size = CGSize(width: 560, height: 400)

    @ObservedObject var store: PrayerStore
    @ObservedObject var state: NotchState
    let onFinish: (Bool) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    /// The intro's time zero, for the picture, the sound and the haptics alike. Nil, with the
    /// window black, for the moment it takes to get the sound ready.
    @ViewState private var start: Date?
    @ViewState private var finished = false
    @ViewState private var veil = 0.0
    @ViewState private var skipping = false

    var body: some View {
        // The design is laid out at a fixed size and scaled to the window, so the Done
        // animation shrinks it as a whole instead of reflowing it.
        GeometryReader { g in
            Group {
                if reduceMotion { calm } else { intro }
            }
            .frame(width: Self.size.width, height: Self.size.height)
            .scaleEffect(x: g.size.width / Self.size.width, y: g.size.height / Self.size.height,
                         anchor: .topLeading)
        }
        .ignoresSafeArea()
        .background(Color.black)
        .environment(\.colorScheme, .dark)
    }

    // MARK: Intro

    private var intro: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: finished)) { tl in
            let t = finished ? Beat.end : max(0, start.map(tl.date.timeIntervalSince) ?? 0)
            frame(at: t)
                .onChange(of: Self.moments.lastIndex { t >= $0.1 }) { _, i in
                    guard let i, !skipping, !finished else { return }
                    IntroSound.shared.compare(Self.moments[i].0, frame: t, due: tl.date)
                }
        }
        .overlay(Color.black.opacity(veil).allowsHitTesting(false))
        .task(id: start) {
            // Stop the 60 fps timeline once the intro has played; after that only the store's
            // once-a-second tick redraws the scene.
            guard let start else { return }
            try? await Task.sleep(for: .seconds(Beat.end + 0.05 - Date().timeIntervalSince(start)))
            if !Task.isCancelled { finished = true }
        }
        .task { await begin() }
    }

    /// When to note how well the sound keeps to the picture.
    private static let moments = [("Sun moving", Beat.sweepStart), ("Sun highest", Beat.noon), ("Card arriving", Beat.cardIn)]

    /// Starts everything from one moment, once the sound is ready to play on cue.
    private func begin() async {
        if let score = IntroHapticTrack.score(store.today ?? Self.fallbackSchedule) {
            await IntroSound.shared.prepare(score)
        }
        guard !Task.isCancelled else { IntroSound.shared.stop(); return }
        if !skipping {
            let lead = 0.1
            start = Date().addingTimeInterval(lead)
            HapticLog.zero = ProcessInfo.processInfo.systemUptime + lead
            if IntroSound.isOn { IntroSound.shared.play(zero: ProcessInfo.processInfo.systemUptime + lead) }
        }
        await IntroHapticTrack.play(start: { start ?? .distantFuture }, skipping: { skipping },
                                    schedule: { store.today ?? Self.fallbackSchedule })
    }

    /// Reduce Motion: a plain cross-fade from black to the scene as it is now, with the card.
    private var calm: some View {
        frame(at: Beat.end)
            .overlay(Color.black.opacity(veil).allowsHitTesting(false))
            .onAppear {
                veil = 1
                withAnimation(Motion.slow) { veil = 0 }
            }
    }

    private func frame(at t: Double) -> some View {
        let schedule = store.today ?? Self.fallbackSchedule
        let day = schedule.map(IntroDay.init)
        let virtual = day?.time(Beat.sweep(t)) ?? store.now
        let palette: Palette = schedule.map { d in
            let day = Palette.intro(Beat.sweep(t))
            return t < Beat.sweepEnd ? day : day.mix(PrayerStore.palette(at: store.now, schedule: d), Beat.toNow(t))
        } ?? .isha

        return ZStack(alignment: .topLeading) {
            Color.black
            if let schedule, let day {
                IntroScene(t: t, time: virtual, now: store.now, schedule: schedule, day: day,
                           palette: palette, city: SkylineChoice.city(UserDefaults.standard.string(forKey: "style.skyline"), here: store.city), reduceTransparency: reduceTransparency,
                           highContrast: contrast == .increased)
            }
            titleBlock(at: t)
            card(at: t)
            skip(at: t)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipped()
    }

    /// Before a location is set: a schedule for this time zone's longitude, so the intro still
    /// shows a believable day.
    fileprivate static let fallbackSchedule: DaySchedule? = {
        let lon = Double(TimeZone.current.secondsFromGMT()) / 3600 * 15
        return DaySchedule(day: Calendar.current.startOfDay(for: Date()),
                           coordinates: Coordinates(latitude: 30, longitude: lon),
                           params: CalculationMethod.muslimWorldLeague.params)
    }()

    // MARK: Words

    private static let skyTextY: CGFloat = 104

    /// "Halo" fades in as the day settles, then drifts up and shrinks for the card.
    private func titleBlock(at t: Double) -> some View {
        let appear = Beat.ease(t, Beat.titleIn, Beat.titleIn + 0.8)
        let sub = Beat.ease(t, Beat.titleIn + 0.3, Beat.titleIn + 1.1)
        let drift = Beat.ease(t, Beat.cardIn - 0.2, Beat.cardDone)
        let y = Self.skyTextY + (60 - Self.skyTextY) * drift
        return VStack(spacing: 6) {
            Text("Halo")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(.white)
            Text("Prayer times, in your notch.")
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.65))
                .opacity(sub)
        }
        .shadow(color: .black.opacity(0.25), radius: 9)
        .scaleEffect(1 - 0.14 * drift)
        .opacity(appear)
        .offset(y: 5 * (1 - appear))
        .frame(width: Self.size.width)
        .position(x: Self.size.width / 2, y: y + 10)
        .allowsHitTesting(false)
    }

    private static let cardHeight: CGFloat = 250

    private func card(at t: Double) -> some View {
        let a = Beat.card(t)
        return SetupCard(store: store, state: state, onFinish: onFinish)
            .frame(width: Self.size.width - 32, height: Self.cardHeight)
            .offset(x: 16, y: Self.size.height - 16 - Self.cardHeight + 36 * (1 - a))
            .opacity(a)
            .allowsHitTesting(a > 0.9)
    }

    @ViewBuilder private func skip(at t: Double) -> some View {
        let a = Beat.ease(t, 0.33, 0.74) * (1 - Beat.ease(t, Beat.sweepEnd - 0.6, Beat.sweepEnd))
        if a > 0.001 && !skipping {
            Button("Skip") { skipIntro() }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .contentShape(Rectangle())
                .opacity(a)
                .position(x: Self.size.width - 34, y: 20)
        }
    }

    /// A short dip to black, then straight to the card arriving over the scene as it is now.
    private func skipIntro() {
        skipping = true
        IntroSound.shared.stop()
        withAnimation(Motion.quick) { veil = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + Motion.quickTime + 0.02) {
            start = Date().addingTimeInterval(-Beat.skipTo)
            withAnimation(Motion.standard) { veil = 0 }
        }
    }
}

// MARK: - Scene

/// The app's own sky at a given moment: the open notch's background and stars, the sun
/// crossing it once with no path drawn, and the city in depth, filling the window. After the
/// pass the sky cross-fades from dusk to now, bringing back the sun at its place, or the moon.
private struct IntroScene: View {
    let t: Double
    let time: Date
    let now: Date
    let schedule: DaySchedule
    let day: IntroDay
    let palette: Palette
    let city: City?
    let reduceTransparency: Bool
    let highContrast: Bool

    static let skySize = CGSize(width: 560, height: 340)
    static let horizonY = skySize.height * SunPath.horizonRatio

    var body: some View {
        let size = OnboardingView.size
        let path = SunPath(size: Self.skySize, schedule: schedule)
        let horizonY = path.horizonY
        let toNow = Beat.toNow(t)
        let sweeping = t < Beat.sweepEnd
        let sunTime = sweeping ? time : now
        let sun = day.point(sunTime, width: size.width, horizonY: horizonY)
        let moon = path.point(fraction: (path.fraction(now) + 0.5).truncatingRemainder(dividingBy: 1))
        // How far each body is above the horizon, faded over its last few points so it
        // slips behind the skyline rather than popping.
        let sunShown = sweeping ? 1 : (day.isDay(now) ? toNow : 0)
        let sunUp = smoothstep(-14, 10, horizonY - sun.y) * sunShown
        let moonUp = sweeping || day.isDay(now) ? 0 : smoothstep(-4, 34, horizonY - moon.y) * toNow
        let headroom: CGFloat = 110
        let iris = Beat.ease(t, 0, Beat.irisDone)
        let reveal = Beat.ease(t, 0, 0.8)
        let warm = Beat.ease(t, 0.4, 1.5) * (1 - Beat.ease(t, 1.7, Beat.noon))

        ZStack(alignment: .topLeading) {
            SkyBackground(palette: palette, notchHeight: 0, reduceTransparency: reduceTransparency,
                          highContrast: highContrast)
                .frame(width: size.width, height: size.height)

            // The horizon begins to warm before the sun comes up.
            EllipticalGradient(colors: [Palette.fajr.glow.color.opacity(0.32 * warm), .clear],
                               center: UnitPoint(x: 0.5, y: horizonY / size.height),
                               startRadiusFraction: 0, endRadiusFraction: 0.75)
                .frame(width: size.width, height: size.height)

            // The sun and moon: soft glows with no path, behind the skyline.
            if moonUp > 0 {
                IntroMoon(phase: MoonPhase.fraction(at: now))
                    .position(moon)
                    .opacity(moonUp)
            }
            if sunUp > 0 {
                IntroSun(glow: palette.glowColor)
                    .position(sun)
                    .opacity(sunUp)
            }

            Landscape(palette: palette, seed: daySeed, horizon: headroom, city: city,
                      orbX: (sunUp >= moonUp ? sun.x : moon.x) + 20, orbAbove: sunUp > 0 || moonUp > 0,
                      waterfront: false, rise: layerRise)
                .frame(width: size.width + 40, height: headroom + size.height - horizonY)
                .offset(x: -20, y: horizonY - headroom)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .opacity(reveal)
        // The iris: a soft circle of night sky opening from the centre.
        .mask {
            if iris < 1 {
                RadialGradient(stops: [.init(color: .white, location: 0),
                                       .init(color: .white, location: 0.55),
                                       .init(color: .clear, location: 1)],
                               center: UnitPoint(x: 0.5, y: 0.4), startRadius: 0,
                               endRadius: 70 + (520 - 70) * iris)
            } else {
                Color.white
            }
        }
        .allowsHitTesting(false)
    }

    /// Far haze city first, then the skyline, then the near rooftops, up before the sun rises.
    private var layerRise: Landscape.LayerRise {
        let a = Beat.cityIn, b = Beat.cityDone
        let far = Beat.ease(t, a, b - 0.2), mid = Beat.ease(t, a + 0.1, b - 0.1), near = Beat.ease(t, a + 0.2, b)
        return .init(far: 36 * (1 - far), mid: 26 * (1 - mid), near: 16 * (1 - near),
                     farAlpha: far, midAlpha: mid, nearAlpha: near)
    }

    private var daySeed: UInt64 {
        UInt64(max(0, Int(schedule.day.timeIntervalSince1970 / 86_400)))
    }
}

/// The intro's sun: a small warm core inside a wide, faint bloom.
private struct IntroSun: View {
    let glow: Color

    var body: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [glow.opacity(0.35), glow.opacity(0.1), .clear],
                                     center: .center, startRadius: 0, endRadius: 70))
                .frame(width: 140, height: 140)
            Circle()
                .fill(Color(hex: 0xFFF6E2))
                .frame(width: 11, height: 11)
                .blur(radius: 0.8)
                .shadow(color: glow.opacity(0.8), radius: 8)
        }
        .allowsHitTesting(false)
    }
}

/// The intro's moon: its real phase, a little dimmed, with a cool halo.
private struct IntroMoon: View {
    let phase: Double

    var body: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [Color(hex: 0xDDE4FF).opacity(0.16), .clear],
                                     center: .center, startRadius: 0, endRadius: 40))
                .frame(width: 80, height: 80)
            MoonDisc(phase: phase)
                .frame(width: 12, height: 12)
                .opacity(0.85)
                .shadow(color: Color(hex: 0xDDE4FF).opacity(0.4), radius: 5)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Setup card

private struct SetupCard: View {
    @ObservedObject var store: PrayerStore
    @ObservedObject var state: NotchState
    let onFinish: (Bool) -> Void

    /// `-setup.step 1` opens on the second step, for checking it.
    @ViewState private var step = UserDefaults.standard.integer(forKey: "setup.step")
    @ViewState private var city = ""
    @ViewState private var cityFailed = false
    @ViewState private var openAtLogin = true
    @ViewState private var showMethod = false
    @ViewState private var nudge = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                Group {
                    switch step { case 0: whereStep; case 1: styleStep; default: menuStep }
                }
                .id(step)
                .transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: 14)),
                                        removal: .opacity.combined(with: .offset(x: -14))))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            footer
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 16)
        .background(cardBackground)
        .environment(\.colorScheme, .dark)
    }

    private var cardBackground: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return ZStack {
            shape.fill(.ultraThinMaterial)
            shape.fill(Color.black.opacity(0.42))
            shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.06)],
                                              startPoint: .top, endPoint: .bottom), lineWidth: 0.75)
        }
        .shadow(color: .black.opacity(0.35), radius: 20, y: 8)
    }

    private func heading(_ t: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(t)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
            Text(sub)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.6))
        }
    }

    // MARK: Step 1

    private var whereStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading("Where are you?", "Prayer times depend on where you are. It stays on this Mac.")
            HStack(spacing: 8) {
                Button {
                    cityFailed = false
                    store.useCurrentLocation()
                } label: {
                    Label("Use my location", systemImage: "location.fill")
                }
                .controlSize(.large)
                TextField("Or type a city", text: $city)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.large)
                    .onSubmit(setCity)
                Button("Set", action: setCity)
                    .controlSize(.large)
                    .disabled(city.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.top, 14)
            status
                .padding(.top, 10)
            methodLine
                .padding(.top, 8)
        }
    }

    private func setCity() {
        let q = city.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        cityFailed = false
        store.setCity(q) { ok in cityFailed = !ok }
    }

    @ViewBuilder private var status: some View {
        Group {
            if cityFailed {
                Label("Couldn't find that place. Try adding the country.", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            } else if store.locationDenied && !store.hasLocation {
                Label("Location is off for Halo. Type your city instead.", systemImage: "location.slash")
                    .foregroundStyle(.white.opacity(0.6))
            } else if store.hasLocation {
                Label {
                    Text(store.placeName).foregroundStyle(.white)
                } icon: {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                }
            } else {
                Text("Locating…").foregroundStyle(.white.opacity(0.5))
            }
        }
        .font(.system(size: 12.5))
        .lineLimit(1)
        .transition(.opacity)
        .animation(Motion.standard, value: [cityFailed, store.locationDenied, store.hasLocation])
        .animation(Motion.standard, value: store.placeName)
    }

    private var methodLabel: String {
        if store.method == .auto { return MethodChoice.shortLabel(store.regionalMethod) }
        return store.method.adhan.map(MethodChoice.shortLabel) ?? store.method.label
    }

    private var methodLine: some View {
        HStack(spacing: 5) {
            Text("\(methodLabel) · \(store.madhab == .hanafi ? "Hanafi" : "Standard") Asr ·")
                .foregroundStyle(.white.opacity(0.5))
            Button("Change") { showMethod = true }
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(0.85))
                .popover(isPresented: $showMethod, arrowEdge: .bottom) { methodPopover }
        }
        .font(.system(size: 11.5))
    }

    private var methodPopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text("METHOD").font(.system(size: 10, weight: .semibold)).tracking(0.8)
                    .foregroundStyle(.secondary)
                Picker("", selection: $store.method) {
                    ForEach(MethodChoice.allCases) { choice in
                        Text(choice == .auto
                             ? "Automatic (\(MethodChoice.shortLabel(store.regionalMethod)))"
                             : choice.label)
                            .tag(choice)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
            }
            VStack(alignment: .leading, spacing: 5) {
                Text("ASR").font(.system(size: 10, weight: .semibold)).tracking(0.8)
                    .foregroundStyle(.secondary)
                Picker("", selection: $store.madhab) {
                    Text("Standard").tag(Madhab.shafi)
                    Text("Hanafi").tag(Madhab.hanafi)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Text("Standard: Shafiʿi, Maliki, Hanbali. Hanafi: later Asr.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(width: 290)
    }

    // MARK: Step 2

    private var styleStep: some View {
        let palette = store.palette(at: store.now)
        return VStack(alignment: .leading, spacing: 0) {
            heading("Make it yours", "How the notch looks when it's closed.")
            HStack(spacing: 10) {
                ForEach(ClosedStyle.allCases, id: \.self) { style in
                    StyleTile(title: style.title, selected: state.closedStyle == style) {
                        MiniNotch(store: store, style: style, accent: palette.accentColor)
                            .scaleEffect(0.8, anchor: .top)
                            .frame(minWidth: 0, maxWidth: .infinity)
                    } action: { withAnimation(Motion.standard) { state.closedStyle = style } }
                }
            }
            .padding(.top, 12)
            HStack {
                Text("Open at login")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.white)
                Spacer()
                Toggle("Open at login", isOn: $openAtLogin)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
            }
            .padding(.top, 10)
        }
    }

    // MARK: Step 3

    /// Where the settings live: one look at the menu, so nobody has to hunt for it.
    private var menuStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                heading("Your menu", "Click the moon in the menu bar for Halo's settings.")
                Spacer(minLength: 8)
                HStack(spacing: 4) {
                    Image(systemName: "moon.stars")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white)
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.6))
                        .offset(x: nudge ? 2 : 0, y: nudge ? -2 : 0)
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Capsule().fill(.white.opacity(0.1)))
                .onAppear { withAnimation(Motion.slow.repeatForever(autoreverses: true)) { nudge = true } }
            }
            VStack(alignment: .leading, spacing: 9) {
                menuRow("location", "Prayer Times", "Your location, calculation method and Asr.")
                menuRow("paintpalette", "Style", "How the notch looks, and which city stands in it.")
                menuRow("switch.2", "Options", "Reminders, sound, full screen and open at login.")
            }
            .padding(.top, 14)
            Label("Hover the notch anytime. Slide along the sun's path to see the whole day.",
                  systemImage: "hand.point.up.left")
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.5))
                .lineLimit(1)
                .minimumScaleFactor(0.9)
                .padding(.top, 12)
        }
    }

    private func menuRow(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.75))
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(.white)
                Text(detail).font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
            }
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                ForEach(0..<3, id: \.self) { i in
                    Circle()
                        .fill(.white.opacity(i == step ? 0.9 : 0.22))
                        .frame(width: 6, height: 6)
                }
            }
            Spacer()
            if step > 0 {
                Button("Back") { withAnimation(Motion.standard) { step -= 1 } }
                    .buttonStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.65))
                    .padding(.horizontal, 6)
            }
            Button(action: next) {
                Text(step < 2 ? "Continue" : "Done")
                    .contentTransition(.opacity)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(.white.opacity(canContinue ? 1 : 0.35)))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.defaultAction)
            .disabled(!canContinue)
            .animation(Motion.quick, value: canContinue)
        }
    }

    private var canContinue: Bool { step != 0 || store.hasLocation }

    private func next() {
        guard canContinue else { return }
        if step == 2 {
            onFinish(openAtLogin)
        } else {
            withAnimation(Motion.standard) { step += 1 }
        }
    }
}

/// A choice with a small live picture of the closed notch above its name.
private struct StyleTile<Preview: View>: View {
    let title: String
    let selected: Bool
    @ViewBuilder let preview: () -> Preview
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                ZStack(alignment: .top) {
                    // A strip of menu bar for the notch to hang from.
                    LinearGradient(colors: [Color(white: 0.22), Color(white: 0.12)],
                                   startPoint: .top, endPoint: .bottom)
                    preview()
                }
                .frame(height: 34)
                // Concentric with the option card around it: 12 - 8 padding.
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                HStack {
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                    Spacer()
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(selected ? 0.95 : 0.3))
                }
            }
            .padding(8)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(.white.opacity(selected ? 0.12 : 0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(.white.opacity(selected ? 0.5 : 0.1), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 12))
            .animation(Motion.quick, value: selected)
        }
        .buttonStyle(.plain)
    }
}

/// The closed notch at about 60% size, live, in each of the closed styles.
private struct MiniNotch: View {
    @ObservedObject var store: PrayerStore
    let style: ClosedStyle
    let accent: Color

    private let notch = CGSize(width: 96, height: 19)
    private let wing: CGFloat = 36

    var body: some View {
        let window = store.window(at: store.now)
        let progress = window?.progress(at: store.now) ?? 0
        if style == .tiny {
            ZStack(alignment: .top) {
                NotchShape(topRadius: 0, bottomRadius: 7)
                    .fill(Color.black)
                LightCapsule(progress: progress, color: accent, width: 2, still: true)
                    .frame(height: notch.height * 2 / 3)
                    .frame(width: notch.width, height: notch.height, alignment: .trailing)
                    .offset(x: 6)
            }
            .frame(width: notch.width, height: notch.height)
        } else if style == .minimal {
            ZStack(alignment: .top) {
                NotchShape(topRadius: 0, bottomRadius: 7)
                    .fill(Color.black)
                NotchTrace(bottomRadius: 8)
                    .trim(from: 0, to: progress)
                    .stroke(accent, style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
                    .shadow(color: accent.opacity(0.75), radius: 2)
                    .padding(.horizontal, -1)
                    .padding(.bottom, -1)
            }
            .frame(width: notch.width, height: notch.height)
        } else {
            ZStack(alignment: .top) {
                NotchShape(topRadius: 4, bottomRadius: 6)
                    .fill(Color.black)
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        Text(window?.title ?? "Asr")
                            .frame(width: wing)
                        Color.clear.frame(width: notch.width)
                        Text(window.map { store.countdown(to: $0.end) } ?? "1h 20m")
                            .monospacedDigit()
                            .frame(width: wing)
                    }
                    .font(.system(size: 7.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(height: notch.height)
                    GlowBar(progress: progress, color: accent, height: 1.4, animated: false, drop: 1, bloom: 0.6)
                        .padding(.horizontal, 10)
                        .frame(height: 3.5, alignment: .bottom)
                }
                .padding(.horizontal, 4)
            }
            .frame(width: notch.width + wing * 2 + 8, height: notch.height + 3.5)
        }
    }
}
