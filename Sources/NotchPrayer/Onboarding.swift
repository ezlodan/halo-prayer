import AppKit
import SwiftUI
import ServiceManagement
import Adhan

/// The welcome: a seven-second intro in which the sun crosses the user's own skyline once,
/// sunrise to sunset, then settles on now under a two-step setup card. Done shrinks the window up into the notch.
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
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Tear the SwiftUI tree down with the window so no timeline keeps running.
    func windowWillClose(_ notification: Notification) {
        guard let w = notification.object as? NSWindow, w === window else { return }
        w.contentView = nil
        window = nil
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
            notch.peek()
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
        // Stepped by hand (about 0.5 s, eased in and out) rather than through the window's
        // animator: the animator resizes the window without laying the SwiftUI content out
        // again, so the scene was cropped instead of shrinking with it.
        let from = w.frame
        let duration = 0.5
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

// MARK: - Intro timing

/// Every beat of the intro, as a function of seconds since the window opened.
private enum Beat {
    static let end: Double = 5.5

    /// 0 → 1 between `a` and `b`, eased in and out.
    static func ease(_ t: Double, _ a: Double, _ b: Double) -> Double {
        let x = min(1, max(0, (t - a) / (b - a)))
        return x * x * (3 - 2 * x)
    }

    // The day: one pass of the sun from left to right, just before sunrise to just after
    // sunset, then a short cross-fade from dusk to the sky as it is now.
    static let sweepStart: Double = 0.9
    static let sweepEnd: Double = 4.1
    static let landed: Double = 4.9
    static let cardTick: Double = 5.3
    /// Where Skip jumps to: just before the landing, with the card on its way.
    static let skipTo: Double = 4.8

    /// Steepness of the sweep's ramp: its peak speed, as a multiple of the average.
    static let ramp: Double = 2.4

    /// Sweep progress (0 → 1): u^k / (u^k + (1 − u)^k), a strong, symmetric ease in and out.
    /// The sun starts from rest and lingers just after rising, whips through midday at
    /// `ramp` times the average speed, then brakes smoothly into sunset.
    static func sweep(_ t: Double) -> Double {
        let u = min(1, max(0, (t - sweepStart) / (sweepEnd - sweepStart)))
        let a = pow(u, ramp), b = pow(1 - u, ramp)
        return a + b > 0 ? a / (a + b) : u
    }

    /// Relative speed of the sweep at `t` (1 = average).
    static func speed(_ t: Double) -> Double {
        let u = min(1, max(0, (t - sweepStart) / (sweepEnd - sweepStart)))
        guard u > 0, u < 1 else { return 0 }
        let f = sweep(t)
        return ramp * f * (1 - f) / (u * (1 - u))
    }

    /// Dusk to now, as the title appears.
    static func toNow(_ t: Double) -> Double { ease(t, sweepEnd, landed) }
}

/// The intro's day: the sun crosses the window once, from the far left before sunrise to the
/// far right after sunset, low behind the skyline at both ends.
struct IntroDay {
    let rise: Date
    let set: Date
    let from: Date
    let to: Date

    static let margin: TimeInterval = 35 * 60
    /// Elevation (in points) at which the sun clears the skyline.
    static let clearance: CGFloat = 34

    init(schedule d: DaySchedule) {
        rise = d[.sunrise]
        set = max(d[.maghrib], rise.addingTimeInterval(3600))
        from = rise.addingTimeInterval(-Self.margin)
        to = set.addingTimeInterval(Self.margin)
    }

    /// The virtual clock for sweep progress `p` (0 → 1).
    func time(_ p: Double) -> Date { from.addingTimeInterval(to.timeIntervalSince(from) * p) }

    func isDay(_ date: Date) -> Bool { date > rise && date < set }

    /// Height above the horizon, 0 at sunrise and sunset and 1 at its highest; negative
    /// (behind the ground) in the margins.
    func elevation(_ date: Date) -> Double {
        sin(.pi * date.timeIntervalSince(rise) / set.timeIntervalSince(rise))
    }

    static func peak(horizonY: CGFloat) -> CGFloat { horizonY - 40 }

    func point(_ date: Date, width: CGFloat, horizonY: CGFloat) -> CGPoint {
        let q = date.timeIntervalSince(from) / to.timeIntervalSince(from)
        return CGPoint(x: 18 + (width - 36) * CGFloat(q),
                       y: horizonY - Self.peak(horizonY: horizonY) * CGFloat(elevation(date)))
    }
}

// MARK: - Haptics

/// The intro's haptics, scored to the choir: strong single taps that gather as the sun speeds
/// up, closest together at the music's peak, and thin out into dusk; a double tap at each chord
/// change, as the sun clears the skyline and sets behind it; the heaviest one with the bell as
/// the sky lands on now; and a medium one as the card settles. After Skip, only the landing.
@MainActor
enum IntroHapticTrack {
    /// Sweep taps per second: 6 while the sun is slow, 18 at its fastest (one every 55 ms).
    private static func rate(_ t: Double) -> Double { 6 + 12 * Beat.speed(t) / Beat.ramp }

    static func play(start: () -> Date, skipping: () -> Bool, schedule: () -> DaySchedule?) async {
        let clear = Double(IntroDay.clearance / IntroDay.peak(horizonY: IntroScene.horizonY))
        var beat = 0.0, lastT: Double?
        var lastElevation: Double?
        var landed = false, carded = false
        while !Task.isCancelled && !carded {
            let t = Date().timeIntervalSince(start())
            if !skipping(), let d = schedule(),
               t > Beat.sweepStart, t < Beat.sweepEnd {
                let day = IntroDay(schedule: d)
                let v = day.time(Beat.sweep(t))
                beat += rate(t) * (t - (lastT ?? t))
                lastT = t
                let e = day.elevation(v)
                if let le = lastElevation, (le < clear) != (e < clear) {
                    IntroHaptics.pulse()
                    beat = 0
                } else if beat >= 1 {
                    beat -= 1
                    // Leave a breath before a chord's taps, so the two don't stutter.
                    let soon = day.elevation(day.time(Beat.sweep(t + 0.08)))
                    if (soon < clear) == (e < clear) { IntroHaptics.tick() }
                }
                lastElevation = e
            }
            if !landed && t >= Beat.landed {
                landed = true
                IntroHaptics.land()
            }
            if landed && t >= Beat.cardTick {
                carded = true
                if !skipping() { IntroHaptics.card() }
            }
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    /// The moments the intro's sound is shaped to, the sun's two pulses among them.
    static func cues(_ schedule: DaySchedule?) -> IntroSound.Cues {
        var clear = 1.8, set = 3.2
        if let schedule {
            let day = IntroDay(schedule: schedule)
            let height = Double(IntroDay.clearance / IntroDay.peak(horizonY: IntroScene.horizonY))
            let up = stride(from: Beat.sweepStart, to: Beat.sweepEnd, by: 0.005)
                .filter { day.elevation(day.time(Beat.sweep($0))) >= height }
            clear = up.first ?? clear
            set = up.last ?? set
        }
        return IntroSound.Cues(start: Beat.sweepStart, clear: clear,
                               peak: (Beat.sweepStart + Beat.sweepEnd) / 2, set: set,
                               end: Beat.sweepEnd, landed: Beat.landed,
                               speed: { Beat.speed($0) / Beat.ramp })
    }

    /// `--sound-test`: the intro's sound alone, with no window or haptics.
    static func soundTest() async {
        setvbuf(stdout, nil, _IOLBF, 0)
        let store = PrayerStore()
        store.start(requestLocation: false)
        try? await Task.sleep(for: .seconds(1))
        let cues = cues(store.today ?? OnboardingView.fallbackSchedule)
        print(String(format: "Sun clears the skyline at %.2f s, fastest at %.2f s, sets at %.2f s, lands at %.2f s.",
                     cues.clear, cues.peak, cues.set, cues.landed))
        IntroSound.shared.play(cues, zero: ProcessInfo.processInfo.systemUptime) { print($0) }
        guard IntroSound.isOn else { try? await Task.sleep(for: .milliseconds(200)); return }
        try? await Task.sleep(for: .seconds(IntroSound.length + 0.3))
    }

    /// `--haptic-test`: the intro's haptics and sound, with no window, printing each actuation.
    static func test() async {
        setvbuf(stdout, nil, _IOLBF, 0)
        print("Rest a finger on the trackpad.",
              TrackpadActuator.shared.isAvailable ? "Trackpad actuator: active." : "Trackpad actuator: unavailable, using the public API.")
        let store = PrayerStore()
        store.start(requestLocation: false)
        try? await Task.sleep(for: .seconds(1))
        let start = Date(), zero = ProcessInfo.processInfo.systemUptime
        IntroHaptics.log = { print(String(format: "%.3fs ", $0 - zero), $1) }
        IntroSound.shared.play(cues(store.today ?? OnboardingView.fallbackSchedule), zero: zero) { print($0) }
        await play(start: { start }, skipping: { false },
                   schedule: { store.today ?? OnboardingView.fallbackSchedule })
        // Let the sound ring out.
        try? await Task.sleep(for: .seconds(IntroSound.isOn ? IntroSound.length - Beat.cardTick + 0.3 : 0.2))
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

    @ViewState private var start = Date()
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
            let t = finished ? Beat.end : tl.date.timeIntervalSince(start)
            frame(at: t)
        }
        .overlay(Color.black.opacity(veil).allowsHitTesting(false))
        .task {
            // Stop the 60 fps timeline once the intro has played; after that only the store's
            // once-a-second tick redraws the scene.
            try? await Task.sleep(for: .seconds(Beat.end + 0.05))
            finished = true
        }
        .task { await playHaptics() }
    }

    /// System uptime at the intro's time zero, the clock the sound is played against.
    private var zero: TimeInterval {
        ProcessInfo.processInfo.systemUptime - Date().timeIntervalSince(start)
    }

    private func playHaptics() async {
        IntroSound.shared.play(IntroHapticTrack.cues(store.today ?? Self.fallbackSchedule), zero: zero)
        await IntroHapticTrack.play(start: { start }, skipping: { skipping },
                                    schedule: { store.today ?? Self.fallbackSchedule })
    }

    /// Reduce Motion: a plain cross-fade from black to the scene as it is now, with the card.
    private var calm: some View {
        frame(at: Beat.end)
            .overlay(Color.black.opacity(veil).allowsHitTesting(false))
            .onAppear {
                veil = 1
                withAnimation(.easeInOut(duration: 0.6)) { veil = 0 }
            }
    }

    private func frame(at t: Double) -> some View {
        let schedule = store.today ?? Self.fallbackSchedule
        let day = schedule.map(IntroDay.init)
        let virtual = day?.time(Beat.sweep(t)) ?? store.now
        let palette: Palette = schedule.map { d in
            guard let day, t >= Beat.sweepEnd else { return PrayerStore.palette(at: virtual, schedule: d) }
            let dusk = PrayerStore.palette(at: day.to, schedule: d)
            return dusk.mix(PrayerStore.palette(at: store.now, schedule: d), Beat.toNow(t))
        } ?? .isha

        return ZStack(alignment: .topLeading) {
            Color.black
            if let schedule, let day {
                IntroScene(t: t, time: virtual, now: store.now, schedule: schedule, day: day,
                           palette: palette, city: store.city, reduceTransparency: reduceTransparency,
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
        let appear = Beat.ease(t, 3.95, 4.45)
        let sub = Beat.ease(t, 4.2, 4.7)
        let drift = Beat.ease(t, 4.6, 5.25)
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
        .shadow(color: .black.opacity(0.3), radius: 12)
        .scaleEffect(1 - 0.14 * drift)
        .opacity(appear)
        .offset(y: 5 * (1 - appear))
        .frame(width: Self.size.width)
        .position(x: Self.size.width / 2, y: y + 10)
        .allowsHitTesting(false)
    }

    private static let cardHeight: CGFloat = 250

    private func card(at t: Double) -> some View {
        let a = Beat.ease(t, 4.85, 5.45)
        return SetupCard(store: store, state: state, onFinish: onFinish)
            .frame(width: Self.size.width - 32, height: Self.cardHeight)
            .offset(x: 16, y: Self.size.height - 16 - Self.cardHeight + 70 * (1 - a))
            .opacity(a)
            .allowsHitTesting(a > 0.9)
    }

    @ViewBuilder private func skip(at t: Double) -> some View {
        let a = Beat.ease(t, 0.33, 0.74) * (1 - Beat.ease(t, 3.7, 4.1))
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
        withAnimation(.easeInOut(duration: 0.22)) { veil = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) {
            start = Date().addingTimeInterval(-Beat.skipTo)
            IntroSound.shared.jump(zero: zero)
            withAnimation(.easeInOut(duration: 0.4)) { veil = 0 }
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
        let sunShown = sweeping ? Beat.ease(t, 0.49, 1.31) : (day.isDay(now) ? toNow : 0)
        let sunUp = smoothstep(-4, 18, horizonY - sun.y) * sunShown
        let moonUp = sweeping || day.isDay(now) ? 0 : smoothstep(-4, 18, horizonY - moon.y) * toNow
        let headroom: CGFloat = 110
        let iris = Beat.ease(t, 0, 1.02)
        let reveal = Beat.ease(t, 0, 0.57)
        let warm = Beat.ease(t, 0.65, 1.47) * (1 - Beat.ease(t, 1.68, 2.25))

        ZStack(alignment: .topLeading) {
            SkyBackground(palette: palette, notchHeight: 0, reduceTransparency: reduceTransparency,
                          highContrast: highContrast)
                .frame(width: size.width, height: size.height)

            // The horizon begins to warm before the sun comes up.
            EllipticalGradient(colors: [Palette.fajr.glow.color.opacity(0.32 * warm), .clear],
                               center: UnitPoint(x: 0.5, y: horizonY / size.height),
                               startRadiusFraction: 0, endRadiusFraction: 0.75)
                .frame(width: size.width, height: size.height)

            ShootingStar(t: t)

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
        let far = Beat.ease(t, 0.74, 1.35), mid = Beat.ease(t, 0.86, 1.47), near = Beat.ease(t, 0.98, 1.6)
        return .init(far: 60 * (1 - far), mid: 40 * (1 - mid), near: 25 * (1 - near),
                     farAlpha: min(1, far * 1.6), midAlpha: min(1, mid * 1.6), nearAlpha: min(1, near * 1.6))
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

/// One faint meteor crossing the night sky, about 0.6 s.
private struct ShootingStar: View {
    let t: Double

    var body: some View {
        let s = (t - 0.7) / 0.6
        if s > 0 && s < 1 {
            Canvas { ctx, size in
                let e = s * s * (3 - 2 * s)
                let from = CGPoint(x: size.width * 0.22, y: size.height * 0.08)
                let to = CGPoint(x: size.width * 0.62, y: size.height * 0.34)
                let head = CGPoint(x: from.x + (to.x - from.x) * e, y: from.y + (to.y - from.y) * e)
                let dx = to.x - from.x, dy = to.y - from.y
                let len = (dx * dx + dy * dy).squareRoot()
                let tail = 70 * CGFloat(sin(.pi * s))
                let back = CGPoint(x: head.x - dx / len * tail, y: head.y - dy / len * tail)
                let alpha = sin(.pi * s) * 0.75
                var line = Path()
                line.move(to: back)
                line.addLine(to: head)
                ctx.stroke(line, with: .linearGradient(Gradient(colors: [.white.opacity(0), .white.opacity(alpha)]),
                                                       startPoint: back, endPoint: head),
                           style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
                ctx.fill(Path(ellipseIn: CGRect(x: head.x - 1.2, y: head.y - 1.2, width: 2.4, height: 2.4)),
                         with: .color(.white.opacity(alpha)))
            }
            .allowsHitTesting(false)
        }
    }
}

// MARK: - Setup card

private struct SetupCard: View {
    @ObservedObject var store: PrayerStore
    @ObservedObject var state: NotchState
    let onFinish: (Bool) -> Void

    @ViewState private var step = 0
    @ViewState private var city = ""
    @ViewState private var cityFailed = false
    @ViewState private var openAtLogin = true
    @ViewState private var showMethod = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                Group {
                    if step == 0 { whereStep } else { styleStep }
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
                StyleTile(title: "Detailed", selected: !state.minimal) {
                    MiniNotch(store: store, minimal: false, accent: palette.accentColor)
                } action: { withAnimation(Motion.close) { state.minimal = false } }
                StyleTile(title: "Minimal", selected: state.minimal) {
                    MiniNotch(store: store, minimal: true, accent: palette.accentColor)
                } action: { withAnimation(Motion.close) { state.minimal = true } }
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
            Label("Hover the notch anytime. Slide along the sun's path to see the whole day.",
                  systemImage: "hand.point.up.left")
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.5))
                .lineLimit(1)
                .minimumScaleFactor(0.9)
                .padding(.top, 6)
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                ForEach(0..<2, id: \.self) { i in
                    Circle()
                        .fill(.white.opacity(i == step ? 0.9 : 0.22))
                        .frame(width: 6, height: 6)
                }
            }
            Spacer()
            if step > 0 {
                Button("Back") { withAnimation(Motion.snappy) { step = 0 } }
                    .buttonStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.65))
                    .padding(.horizontal, 6)
            }
            Button(action: next) {
                Text(step == 0 ? "Continue" : "Done")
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
            .animation(Motion.snappy, value: canContinue)
        }
    }

    private var canContinue: Bool { step != 0 || store.hasLocation }

    private func next() {
        guard canContinue else { return }
        if step == 1 {
            onFinish(openAtLogin)
        } else {
            withAnimation(Motion.snappy) { step = 1 }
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
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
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
            .animation(Motion.snappy, value: selected)
        }
        .buttonStyle(.plain)
    }
}

/// The closed notch at about 60% size, live: the prayer and time left with a bar, or only
/// the thin line tracing the notch.
private struct MiniNotch: View {
    @ObservedObject var store: PrayerStore
    let minimal: Bool
    let accent: Color

    private let notch = CGSize(width: 96, height: 19)
    private let wing: CGFloat = 36

    var body: some View {
        let window = store.window(at: store.now)
        let progress = window?.progress ?? 0
        if minimal {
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
                        Text(window?.kind.windowTitle ?? "Asr")
                            .frame(width: wing)
                        Color.clear.frame(width: notch.width)
                        Text(window.map { store.countdown(to: $0.end, compact: true) } ?? "1h 20m")
                            .monospacedDigit()
                            .frame(width: wing)
                    }
                    .font(.system(size: 7.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(height: notch.height)
                    GlowBar(progress: 1 - progress, color: accent, height: 1.4, animated: false, drop: 1, bloom: 0.6)
                        .padding(.horizontal, 10)
                        .frame(height: 3.5, alignment: .bottom)
                }
                .padding(.horizontal, 4)
            }
            .frame(width: notch.width + wing * 2 + 8, height: notch.height + 3.5)
        }
    }
}
