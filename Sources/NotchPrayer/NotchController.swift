import AppKit
import SwiftUI
import Combine

/// How the notch looks when it's closed.
enum ClosedStyle: String, CaseIterable {
    case detailed, minimal, tiny

    var title: String { rawValue.capitalized }

    private static let key = "style.closed"

    /// The saved choice. Before there were three it was a Bool, carried over once.
    static func load(from d: UserDefaults = .standard) -> ClosedStyle {
        if let s = d.string(forKey: key).flatMap(ClosedStyle.init) { return s }
        let s: ClosedStyle = d.bool(forKey: "style.minimal") ? .minimal : .detailed
        s.save(to: d)
        d.removeObject(forKey: "style.minimal")
        return s
    }

    func save(to d: UserDefaults = .standard) { d.set(rawValue, forKey: Self.key) }
}

/// Geometry and open/closed state of the notch surface.
@MainActor
final class NotchState: ObservableObject {
    @Published var notchSize = CGSize(width: 185, height: 32)
    @Published var hasNotch = false
    @Published var isHovering = false
    @Published var isArrival = false
    /// Held open by the Style menu, so style changes show live while the menu is up.
    @Published var isPreviewing = false

    /// Held open by the niyyah: while its intention is typed, its card is held, or it has ended.
    @Published var isHeld = false
    /// A niyyah is running, so the closed notch shows its light beside the prayer's.
    @Published var hasNiyyah = false

    var isExpanded: Bool { isHovering || isArrival || isPreviewing || isHeld }

    /// Closed: room either side of the notch (prayer name left, countdown right).
    /// "Maghrib" is 46 pt at 11.5 semibold rounded, plus 6 pt each side.
    static let wing: CGFloat = 58
    /// In Ramadan, the wings count down to the end of suhoor or to iftar.
    @Published var fast: PrayerStore.Fast?
    /// Open: the expanded notch keeps its original width.
    static let openWing: CGFloat = 86
    /// Strip below the notch that carries the progress line. Kept slim so the closed shape
    /// reads as a thin extension of the notch, not a box hanging under it.
    static let chin: CGFloat = 5
    /// Bottom corner radius of the closed (detailed) shape, in step with the slim chin.
    static let closedRadius: CGFloat = 9.5
    /// Open: the bottom corner radius, the same as a macOS window's. Everything inside that
    /// sits near those corners is concentric with them: inner radius = outer radius - inset.
    static let openRadius: CGFloat = 26
    /// Open: the gap between the cards and the outline, the same at the sides and the bottom.
    static let openInset: CGFloat = 12
    /// Open: the corner radius of the cards (prayer times, Niyyah).
    static let cardRadius: CGFloat = openRadius - openInset
    /// The name and countdown sit this far below the menu-bar band's centre, so they look
    /// centred in the whole black shape (notch + chin).
    static let textDrop: CGFloat = 1
    /// Minimal style: how far outside the hardware notch the traced line runs.
    static let traceGap: CGFloat = 1.5
    /// Tiny style: the capsule's width, and its distance from the notch's edge.
    static let capsuleWidth: CGFloat = 3
    static let capsuleGap: CGFloat = 5

    var collapsedSize: CGSize {
        if isBare { return notchSize }
        return CGSize(width: notchSize.width + Self.wing * 2, height: notchSize.height + Self.chin)
    }

    var expandedSize: CGSize {
        CGSize(width: max(408, notchSize.width + Self.openWing * 2 + 20), height: notchSize.height + 221)
    }

    /// Set by the app delegate: pops the location menu at the pointer.
    var showLocationMenu: (() -> Void)?
    /// Halo's own menu, where the pointer is.
    var showMenu: (() -> Void)?

    /// Default style: from the horizon down, the open notch fades into Liquid Glass.
    @Published var glassFade = UserDefaults.standard.object(forKey: "style.glassFade") as? Bool ?? true {
        didSet { UserDefaults.standard.set(glassFade, forKey: "style.glassFade") }
    }

    /// Scenery: always the city on the water. (The city-in-depth option was removed; only the
    /// welcome intro still raises the city in layers.)
    let waterfront = true

    /// Whose skyline: where you are by default, or one picked in the menu.
    @Published var skyline = UserDefaults.standard.string(forKey: "style.skyline") ?? SkylineChoice.automatic {
        didSet { UserDefaults.standard.set(skyline, forKey: "style.skyline") }
    }
    /// The one under the pointer in the menu, shown until the pointer leaves.
    @Published var skylinePreview: String?

    @Published var closedStyle = ClosedStyle.load() {
        didSet { closedStyle.save() }
    }

    /// Minimal and Tiny leave the hardware notch as it is and only add a line of light.
    /// Without a hardware notch nothing black is drawn over the menu bar: only a line of light.
    /// Detailed only: the pointer is in the menu bar over a wing, so the wings step aside (the
    /// notch shows the Minimal line meanwhile) and the menu bar icons under them can be seen and
    /// clicked. Clicks already pass through the closed notch.
    @Published var wingsAside = false
    var isBare: Bool { closedStyle != .detailed || !hasNotch || wingsAside }
}

/// The time the sun is showing. Hover the arc (or the sun) to pick it up; it then follows the
/// cursor along the path until the cursor leaves the sky, and glides back to "now".
/// Hovering a prayer card moves it to that card's time.
@MainActor
final class ScrubModel: ObservableObject {
    /// nil means "now".
    @Published private(set) var time: Date?
    @Published private(set) var snapped: Marker?
    @Published private(set) var isActive = false
    /// The sky's frame in canvas coordinates, reported by the view.
    var sceneFrame: CGRect = .zero

    @Published private(set) var grabbed = false
    /// Where the sun is heading when it isn't held by hand (a hovered card's time), so text
    /// shows the destination at once instead of counting through the times on the way.
    @Published private(set) var goal: Date?
    /// The prayer card being hovered, if any.
    @Published private(set) var pinned: Marker?
    private var lastHalfHour: Int?
    private var lastAbove: Bool?

    /// How close (pt) to the arc or the sun the cursor must come to pick the sun up.
    static let grabDistance: CGFloat = 9

    func pin(_ m: Marker?) { if pinned != m { pinned = m } }

    /// The sun is being dragged by hand (not sent to a hovered card): text and lines keep up
    /// with it directly instead of easing.
    var isDragging: Bool { grabbed && time != nil }

    /// The sun's speed, in seconds of the day per second, and when it last moved.
    private var velocity = 0.0
    private var lastGlide: TimeInterval?

    /// One step of a critically damped glide: the sun gathers speed, slows into place and never
    /// overshoots, at the same pace whatever the frame rate. `over` is roughly half the time.
    private func glide(from: Date, to goal: Date, over time: Double) -> Date {
        let now = ProcessInfo.processInfo.systemUptime
        let dt = min(0.05, max(0.001, now - (lastGlide ?? now - 1.0 / 60)))
        lastGlide = now
        let w = 2 / time, decay = exp(-w * dt)
        let gap = from.timeIntervalSince(goal), push = (velocity + w * gap) * dt
        velocity = (velocity - w * push) * decay
        return goal.addingTimeInterval((gap + push) * decay)
    }

    func update(pointer: CGPoint?, store: PrayerStore) {
        guard let d = store.today, sceneFrame.width > 0 else { reset(); return }
        let noon = d[.dhuhr]
        let path = SunPath(size: sceneFrame.size, schedule: d)
        let shown = time ?? store.now

        if let p = pointer {
            let local = CGPoint(x: p.x - sceneFrame.minX, y: p.y - sceneFrame.minY)
            if !grabbed {
                let fx = min(0.999, max(0.001, Double(local.x / sceneFrame.width)))
                let onArc = abs(path.point(fraction: fx).y - local.y) <= Self.grabDistance
                let sun = path.point(shown)
                let onSun = hypot(local.x - sun.x, local.y - sun.y) <= Self.grabDistance + 5
                if (onArc || onSun) && sceneFrame.insetBy(dx: -4, dy: -6).contains(p) {
                    grabbed = true
                    if pinned != nil { pinned = nil }
                    Haptics.grab()
                }
            } else if !sceneFrame.insetBy(dx: -10, dy: -14).contains(p) {
                grabbed = false
            }
        } else {
            grabbed = false
            if pinned != nil { pinned = nil }
        }

        var target: Date?
        var snap: Marker?
        if grabbed, let p = pointer {
            var f = Double((p.x - sceneFrame.minX) / sceneFrame.width)
            f = min(0.999, max(0.001, f))
            var best = 0.011
            for m in Marker.all {
                guard let t = d.time(m) else { continue }
                let mf = SunPath.fraction(t, noon: noon)
                if abs(mf - f) < best { best = abs(mf - f); snap = m; f = mf }
            }
            target = SunPath.date(fraction: f, noon: noon)
        } else if let pinned, let t = d.time(pinned) {
            target = SunPath.date(fraction: SunPath.fraction(t, noon: noon), noon: noon)
            snap = pinned
        }

        // Gliding home after a card is left counts too: the text goes straight back to now
        // instead of passing through every prayer on the way.
        let g = grabbed ? nil : (target ?? (time != nil ? store.now : nil))
        if goal != g { goal = g }
        let active = target != nil
        if isActive != active {
            withAnimation(Motion.quick) { isActive = active }
        }
        if snap != snapped {
            withAnimation(Motion.quick) { snapped = snap }
            if snap != nil { Haptics.snap() }
        }

        // Ease towards the target, or back to now on release.
        let goal = target ?? store.now
        let next = glide(from: shown, to: goal, over: grabbed ? (snap != nil ? 0.04 : 0.06) : (target != nil ? 0.14 : 0.2))
        if target == nil && abs(goal.timeIntervalSince(next)) < 120 {
            velocity = 0; lastGlide = nil
            if time != nil { time = nil }
            lastHalfHour = nil; lastAbove = nil
            return
        }
        time = next

        guard grabbed else { return }
        // Detents: a tick every half hour of the day, a fuller knock at the horizon.
        let halfHour = Int(SunPath.fraction(next, noon: noon) * 48)
        if let lastHalfHour, halfHour != lastHalfHour, snap == nil { Haptics.tick() }
        lastHalfHour = halfHour
        let above = next >= d[.sunrise] && next < d[.maghrib]
        if let lastAbove, above != lastAbove { Haptics.horizon() }
        lastAbove = above
    }

    func reset() {
        grabbed = false
        if goal != nil { goal = nil }
        if pinned != nil { pinned = nil }
        if time != nil { time = nil }
        if snapped != nil { snapped = nil }
        if isActive { isActive = false }
        lastHalfHour = nil; lastAbove = nil
    }
}

/// Pointer position in the SwiftUI canvas (top-left origin), polled by the controller.
@MainActor
final class PointerModel: ObservableObject {
    @Published var location: CGPoint?
}

final class NotchPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(contentRect: contentRect,
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        applySpaces()
        isMovable = false
        hidesOnDeactivate = false
        // With a Dock icon, Hide (or Hide Others in another app) would otherwise hide the notch.
        canHide = false
        isReleasedWhenClosed = false
        ignoresMouseEvents = true
    }

    /// Menu: "Show in Full Screen". Off (the default), Halo stays on ordinary desktops and steps
    /// away while an app is fullscreen; on, it stays over fullscreen apps too.
    static var showsInFullScreen: Bool {
        get { UserDefaults.standard.bool(forKey: "showInFullScreen") }
        set { UserDefaults.standard.set(newValue, forKey: "showInFullScreen") }
    }

    func applySpaces() {
        collectionBehavior = Self.showsInFullScreen
            ? [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            : [.canJoinAllSpaces, .stationary, .ignoresCycle]
    }

    // Never steal keyboard focus from whatever the user is typing in.
    // The one exception: typing a niyyah's intention, after a click on its field.
    var takesKeyboard = false
    override var canBecomeKey: Bool { takesKeyboard }
    override var canBecomeMain: Bool { false }
}

/// Lets clicks land on the first try even though the panel never becomes key.
/// A right-click (or Control-click) anywhere on the open notch brings up Halo's menu, Quit included.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    var onSecondaryClick: (() -> Void)?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func rightMouseDown(with event: NSEvent) {
        if let onSecondaryClick { onSecondaryClick() } else { super.rightMouseDown(with: event) }
    }
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control), let onSecondaryClick { onSecondaryClick() } else { super.mouseDown(with: event) }
    }
}

@MainActor
final class NotchController {
    static let canvas = CGSize(width: 720, height: 360)

    let store: PrayerStore
    let state = NotchState()
    let pointer = PointerModel()
    let scrub = ScrubModel()
    let backdrop = GlassBackdrop()
    let niyyah = NiyyahModel()

    private var panel: NotchPanel!
    private var screenFrame: NSRect = .zero
    private var pollTimer: Timer?
    private var openWork: DispatchWorkItem?
    private var closeWork: DispatchWorkItem?
    private var bag = Set<AnyCancellable>()

    init(store: PrayerStore) {
        self.store = store
    }

    func show() {
        panel = NotchPanel(contentRect: NSRect(origin: .zero, size: Self.canvas))
        installHost()
        reposition()
        panel.orderFrontRegardless()
        followNiyyah()
        followFast()

        store.$arrival
            .map { $0 != nil }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] on in
                MainActor.assumeIsolated { self?.arrivalChanged(on) }
            }
            .store(in: &bag)

        setPollRate(fast: false)

        // Leaving .fullScreenAuxiliary off isn't enough on its own: macOS can still keep a
        // join-all-spaces panel this high over a fullscreen app (seen on macOS 27, where the
        // closed progress line showed in the black strip). So Halo also checks for itself.
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.checkFullScreenSoon() }
            }
        }
        checkFullScreenSoon()
    }

    /// True while a fullscreen app fills the notch's screen and Halo should step aside.
    private var fullScreenAway = false
    private var fullScreenWork: DispatchWorkItem?

    /// Checks now and again once the space-switch animation has settled.
    private func checkFullScreenSoon() {
        refreshFullScreen()
        fullScreenWork?.cancel()
        let w = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.refreshFullScreen() } }
        fullScreenWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: w)
    }

    private func refreshFullScreen() {
        guard let panel else { return }
        let away = !NotchPanel.showsInFullScreen && Self.fullScreenAppIsUp(on: targetScreen())
        guard away != fullScreenAway else { return }
        fullScreenAway = away
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.2
            panel.animator().alphaValue = away ? 0 : 1
        }
    }

    /// A fullscreen space: some other app's normal window covers the whole screen below the
    /// notch band, and Finder's desktop window isn't on screen. Finder's desktop is on every
    /// ordinary desktop, even behind a zoomed window, and absent on fullscreen spaces. (The
    /// wallpaper is no tell: on macOS 27 WindowManager keeps it on screen on fullscreen spaces
    /// too.) Owner names need no Screen Recording permission; window titles would.
    private static func fullScreenAppIsUp(on screen: NSScreen?) -> Bool {
        guard let screen,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID)
                as? [[String: Any]] else { return false }
        let me = ProcessInfo.processInfo.processIdentifier
        let f = screen.frame, inset = screen.safeAreaInsets.top
        // CG window bounds are top-left based on the primary display.
        let primaryTop = NSScreen.screens.first?.frame.maxY ?? f.maxY
        let top = primaryTop - f.maxY
        var covered = false
        for w in list {
            let owner = w[kCGWindowOwnerName as String] as? String ?? ""
            let layer = w[kCGWindowLayer as String] as? Int ?? 0
            if owner == "Finder", layer < 0 { return false }
            guard layer == 0,
                  (w[kCGWindowOwnerPID as String] as? Int32) != me,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                  let x = b["X"], let y = b["Y"], let width = b["Width"], let height = b["Height"] else { continue }
            if abs(x - f.minX) < 2, width >= f.width - 2, y <= top + inset + 2, y + height >= top + f.height - 2 {
                covered = true
            }
        }
        return covered
    }

    private func installHost() {
        let root = NotchRootView()
            .environmentObject(store)
            .environmentObject(state)
            .environmentObject(pointer)
            .environmentObject(scrub)
            .environmentObject(backdrop)
            .environmentObject(niyyah)
        let host = FirstMouseHostingView(rootView: root)
        host.onSecondaryClick = { [weak self] in self?.state.showMenu?() }
        host.frame = NSRect(origin: .zero, size: Self.canvas)
        panel.contentView = host
    }

    /// Opening the notch makes SwiftUI and Core Animation allocate ~200 MB of textures for the
    /// sky, skyline and glass, and they stay cached after it closes. A few seconds after a
    /// close, if the pointer isn't coming back, the view tree is rebuilt fresh, which hands
    /// that memory back (closed, the app needs ~15 MB). Nothing visible changes: the closed
    /// notch looks identical before and after.
    private var trimWork: DispatchWorkItem?
    private var openedSinceTrim = false
    private func scheduleTrim() {
        trimWork?.cancel(); trimWork = nil
        if state.isExpanded { openedSinceTrim = true }
        guard !state.isExpanded, openedSinceTrim else { return }
        let w = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.state.isExpanded else { return }
                self.trimWork = nil
                // Pointer still hovering near the notch: try again a little later.
                guard self.scrub.time == nil, self.openWork == nil, !self.pollIsFast else {
                    self.scheduleTrim(); return
                }
                self.openedSinceTrim = false
                self.installHost()
            }
        }
        trimWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: w)
    }

    /// The pointer is polled 60 times a second only when it matters (notch open, sun gliding
    /// back, or the pointer close to the notch); otherwise 8 times a second, which still
    /// catches an approach long before the 0.18 s open delay is up. Saves most idle wakeups.
    private var pollIsFast = true
    private func setPollRate(fast: Bool) {
        guard fast != pollIsFast || pollTimer == nil else { return }
        pollIsFast = fast
        pollTimer?.invalidate()
        let t = Timer(timeInterval: fast ? 1.0 / 60.0 : 1.0 / 8.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.trackPointer() }
        }
        t.tolerance = fast ? 0.002 : 0.03
        RunLoop.main.add(t, forMode: .common)
        pollTimer = t
    }

    /// `--preview-open`: hold the notch open, going through the same path as a real arrival so
    /// mouse events and the glass backdrop follow.
    func holdOpen() {
        withAnimation(Motion.open) { if niyyah.isShowing { state.isPreviewing = true } else { state.isArrival = true } }
        syncMouseEvents()
    }

    /// Style menu preview. `open: true` holds the notch open so changes to the open view show
    /// live; `open: false` lets it close so the closed looks can be compared.
    /// Hover changes are debounced, so passing over rows on the way to another doesn't make the
    /// notch flap open and closed; opening and closing the menu itself apply at once.
    func setPreview(open: Bool, immediately: Bool = false) {
        pendingPreview?.cancel()
        pendingPreview = nil
        guard !immediately else { applyPreview(open: open); return }
        guard state.isPreviewing != open else { return }
        let work = DispatchWorkItem { [weak self] in self?.applyPreview(open: open) }
        pendingPreview = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    private var pendingPreview: DispatchWorkItem?

    private func applyPreview(open: Bool) {
        pendingPreview = nil
        guard state.isPreviewing != open else { return }
        withAnimation(open ? Motion.open : Motion.close) { state.isPreviewing = open }
        syncMouseEvents()
    }

    func endPreview() { setPreview(open: false, immediately: true) }

    /// Shows a skyline while the pointer is on its name in the menu; nil goes back to the chosen
    /// one. Passing over names on the way to another doesn't flash through them.
    func showSkyline(_ choice: String?, immediately: Bool = false) {
        pendingSkyline?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let state = self?.state, state.skylinePreview != choice else { return }
                withAnimation(Motion.standard) { state.skylinePreview = choice }
            }
        }
        pendingSkyline = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (immediately ? 0 : 0.12), execute: work)
    }
    private var pendingSkyline: DispatchWorkItem?

    /// The wings take up Ramadan's words.
    func followFast() {
        guard state.fast != store.fast else { return }
        withAnimation(Motion.standard) { state.fast = store.fast }
    }

    /// Follows the niyyah: its light in the closed notch, the keyboard while its intention is
    /// typed, and the notch held open when it needs you.
    private func followNiyyah() {
        niyyah.$session.map { $0 != nil }.removeDuplicates().receive(on: RunLoop.main).sink { [weak self] on in
            withAnimation(Motion.standard) { self?.state.hasNiyyah = on }
        }.store(in: &bag)

        niyyah.$isEditing.removeDuplicates().dropFirst().receive(on: RunLoop.main).sink { [weak self] on in
            self?.setTyping(on)
        }.store(in: &bag)
        NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification, object: panel)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.niyyah.isEditing = false } }.store(in: &bag)

        niyyah.$isEditing.combineLatest(niyyah.$isHolding, niyyah.$isBlessing)
            .map { $0 || $1 || $2 }.removeDuplicates().receive(on: RunLoop.main).sink { [weak self] on in
                self?.hold(on || self?.endingHold != nil)
            }.store(in: &bag)

        niyyah.onFinish = { [weak self] in
            guard let self else { return }
            // Open as long as a prayer's arrival; the card then waits inside.
            self.endingHold?.cancel()
            let work = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated { self?.endingHold = nil; self?.hold(false) }
            }
            self.endingHold = work
            self.hold(true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 9, execute: work)
        }
    }

    private var endingHold: DispatchWorkItem?

    private func hold(_ on: Bool) {
        guard state.isHeld != on else { return }
        withAnimation(on ? Motion.open : Motion.close) { state.isHeld = on }
        syncMouseEvents()
    }

    private func setTyping(_ on: Bool) {
        panel.takesKeyboard = on
        if on {
            panel.makeKey()
            HapticLog.note("niyyah", "typing: has the keyboard \(panel.isKeyWindow)")
        } else if panel.isKeyWindow {
            // Hand the keyboard straight back to the app being used. Only a window that goes away
            // does that, so an invisible one takes it and leaves; the notch never blinks.
            let relay = NotchPanel(contentRect: NSRect(x: panel.frame.midX, y: panel.frame.maxY - 1, width: 1, height: 1))
            relay.alphaValue = 0
            relay.takesKeyboard = true
            relay.makeKeyAndOrderFront(nil)
            relay.orderOut(nil)
            HapticLog.note("niyyah", "typing done: has the keyboard \(panel.isKeyWindow)")
        }
    }

    /// Briefly opens the notch (like an arrival, without the haptic) so it's clear where the app lives.
    /// `quietly`: no taps while it's open, so setting up ends without stray ones.
    func peek(quietly: Bool = false) {
        if quietly { Haptics.isMuted = true }
        withAnimation(Motion.open) { state.isArrival = true }
        syncMouseEvents()
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) { [weak self] in
            MainActor.assumeIsolated {
                if quietly { Haptics.isMuted = false }
                guard let self, self.store.arrival == nil else { return }
                withAnimation(Motion.close) { self.state.isArrival = false }
                self.syncMouseEvents()
            }
        }
    }

    private func arrivalChanged(_ on: Bool) {
        withAnimation(on ? Motion.open : Motion.close) { state.isArrival = on }
        syncMouseEvents()
        if on, isOnScreen { Haptics.arrive() }
    }

    /// The built-in display with a notch, otherwise the main display (where we draw a notch-sized pill).
    private func targetScreen() -> NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens.first
    }

    func reposition() {
        guard let panel, let screen = targetScreen() else { return }
        let f = screen.frame
        // `--no-notch` shows what a Mac without a notch gets.
        if screen.safeAreaInsets.top > 0, !ProcessInfo.processInfo.arguments.contains("--no-notch"),
           let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            state.notchSize = CGSize(width: f.width - left.width - right.width, height: screen.safeAreaInsets.top)
            state.hasNotch = true
        } else {
            let menuBar = max(24, f.maxY - screen.visibleFrame.maxY)
            state.notchSize = CGSize(width: 185, height: menuBar)
            state.hasNotch = false
        }
        screenFrame = f
        panel.setFrame(NSRect(x: f.midX - Self.canvas.width / 2,
                              y: f.maxY - Self.canvas.height,
                              width: Self.canvas.width, height: Self.canvas.height),
                       display: true)
    }

    /// Where menus may open, in screen coordinates: to the right of the open notch, so the look
    /// being changed is never covered. `.zero` (anywhere) on another screen, or with no room.
    func menuArea(on screen: NSScreen?) -> NSRect {
        guard let screen, screen.frame == screenFrame else { return .zero }
        let left = screenFrame.midX + state.expandedSize.width / 2 + 10
        guard screenFrame.maxX - left >= 320 else { return .zero }
        return NSRect(x: left, y: screenFrame.minY, width: screenFrame.maxX - left, height: screenFrame.height)
    }

    /// Area (screen coordinates) that counts as "on the notch". Closed, it's only the hardware
    /// notch itself (or the drawn pill's notch-sized core), so brushing past the wings on the way
    /// to a menu doesn't open it. Open, it's the whole panel plus a margin so it stays open in use.
    private func hotRect() -> NSRect {
        if state.isExpanded {
            let size = state.expandedSize
            let pad: CGFloat = 12
            return NSRect(x: screenFrame.midX - size.width / 2 - pad,
                          y: screenFrame.maxY - size.height - pad,
                          width: size.width + pad * 2,
                          height: size.height + pad + 1)
        }
        let n = state.notchSize
        // No notch: only the screen's top edge over the line, like a hot corner, so the menu bar
        // under it still works.
        if !state.hasNotch {
            let w = FlatLineView.width + 24
            return NSRect(x: screenFrame.midX - w / 2, y: screenFrame.maxY - 3, width: w, height: 4)
        }
        return NSRect(x: screenFrame.midX - n.width / 2,
                      y: screenFrame.maxY - n.height,
                      width: n.width,
                      height: n.height + 1)
    }

    /// Detailed's wings sit over the menu bar. While the pointer is in the menu bar over a wing
    /// (or just beside it), they fade away so the icons beneath are usable; they come back a
    /// moment after the pointer leaves, so passing across the bar doesn't flicker them.
    private var wingsBackAt: Date?
    private func updateWingsAside(mouse: NSPoint) {
        guard state.hasNotch, state.closedStyle == .detailed, !state.isExpanded else {
            wingsBackAt = nil
            if state.wingsAside, !state.isExpanded { withAnimation(Motion.standard) { state.wingsAside = false } }
            else if state.wingsAside { state.wingsAside = false }
            return
        }
        let n = state.notchSize
        // The whole menu bar row: the icons under a wing can't be seen to aim at, so the wings
        // step aside as soon as the pointer is anywhere in the bar.
        let band = NSRect(x: screenFrame.minX, y: screenFrame.maxY - n.height - NotchState.chin,
                          width: screenFrame.width, height: n.height + NotchState.chin + 1)
        let core = NSRect(x: screenFrame.midX - n.width / 2, y: screenFrame.maxY - n.height,
                          width: n.width, height: n.height + 1)
        // A menu opened from an icon under a wing keeps them aside, so they don't cover its icon.
        let over = (band.contains(mouse) && !core.contains(mouse)) || (state.wingsAside && Self.isMenuOpen)
        if over {
            wingsBackAt = nil
            if !state.wingsAside { withAnimation(Motion.standard) { state.wingsAside = true } }
        } else if state.wingsAside {
            if let at = wingsBackAt {
                if Date() >= at { wingsBackAt = nil; withAnimation(Motion.standard) { state.wingsAside = false } }
            } else {
                wingsBackAt = Date().addingTimeInterval(0.6)
            }
        }
    }

    /// True while any app shows a menu on screen (menus live at the pop-up menu window level).
    private static var isMenuOpen: Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID)
                as? [[String: Any]] else { return false }
        let menuLevel = Int(CGWindowLevelForKey(.popUpMenuWindow))
        return list.contains { ($0[kCGWindowLayer as String] as? Int) == menuLevel }
    }

    /// False while a fullscreen app has the screen: the panel stays off those spaces.
    private var isOnScreen: Bool { (panel?.isOnActiveSpace ?? false) && !fullScreenAway }

    private func trackPointer() {
        // A fullscreen app is in front: the notch is away, so the pointer at the top of the
        // screen (reaching for that app's menu bar) mustn't open it or tap the trackpad.
        guard isOnScreen else {
            wingsBackAt = nil
            if state.wingsAside { state.wingsAside = false }
            openWork?.cancel(); openWork = nil
            closeWork?.cancel(); closeWork = nil
            if state.isHovering {
                state.isHovering = false
                syncMouseEvents()
            }
            if pointer.location != nil { pointer.location = nil }
            setPollRate(fast: false)
            return
        }
        let mouse = NSEvent.mouseLocation
        let hot = hotRect()
        let inside = hot.contains(mouse)
        let near = hot.insetBy(dx: -90, dy: -70).contains(mouse)
        updateWingsAside(mouse: mouse)
        setPollRate(fast: near || state.isExpanded || scrub.time != nil || openWork != nil || closeWork != nil)

        if state.isExpanded {
            let p = CGPoint(x: mouse.x - (screenFrame.midX - Self.canvas.width / 2),
                            y: screenFrame.maxY - mouse.y)
            if pointer.location != p { pointer.location = p }
        } else if pointer.location != nil {
            pointer.location = nil
        }
        if state.isExpanded && niyyah.isShowing {
            scrub.update(pointer: nil, store: store)
        } else if state.isExpanded {
            scrub.update(pointer: pointer.location, store: store)
        } else if scrub.time != nil || scrub.isActive {
            // Closed mid-drag: the sun and its colours glide home instead of snapping back.
            scrub.update(pointer: nil, store: store)
        }

        if inside {
            closeWork?.cancel(); closeWork = nil
            if !state.isHovering && openWork == nil {
                let w = DispatchWorkItem { [weak self] in
                    MainActor.assumeIsolated {
                        // A menu is open (another app's, or a menu bar item's): the pointer is
                        // working that menu, so Halo stays closed rather than cover it.
                        guard let self, !Self.isMenuOpen else { self?.openWork = nil; return }
                        self.setHovering(true)
                    }
                }
                openWork = w
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: w)
            }
        } else {
            openWork?.cancel(); openWork = nil
            if state.isHovering && closeWork == nil {
                let w = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.setHovering(false) } }
                closeWork = w
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: w)
            }
        }
    }

    private func setHovering(_ on: Bool) {
        openWork = nil; closeWork = nil
        guard state.isHovering != on else { return }
        withAnimation(on ? Motion.open : Motion.close) { state.isHovering = on }
        if on { Haptics.open() }
        // Nothing under way: next time it opens on the prayers.
        if !on, niyyah.session == nil, niyyah.finished == nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + Motion.standardTime) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, !self.state.isExpanded, self.niyyah.session == nil, self.niyyah.finished == nil else { return }
                    self.niyyah.isShowing = false
                }
            }
        }
        syncMouseEvents()
    }

    /// After the "Show in Full Screen" toggle: join or leave fullscreen spaces now.
    func applySpaces() {
        panel?.applySpaces()
        panel?.orderFrontRegardless()
        checkFullScreenSoon()
    }

    private func syncMouseEvents() {
        panel?.ignoresMouseEvents = !state.isExpanded
        updateBackdrop()
        scheduleTrim()
    }

    /// The custom refracting glass is off by default: it needs Screen Recording and costs
    /// ~18% CPU while open. Opt in with `defaults write com.weeklybuild.notchprayer glassBackend refract`.
    func updateBackdrop() {
        let refract = UserDefaults.standard.string(forKey: "glassBackend") == "refract"
        guard state.isExpanded, state.glassFade, refract, let screen = targetScreen() else {
            backdrop.stop(); return
        }
        let size = state.expandedSize
        let w = size.width + 14 * 2
        let rect = NSRect(x: screenFrame.midX - w / 2, y: screenFrame.maxY - size.height,
                          width: w, height: size.height)
        backdrop.start(rect: rect, screen: screen, flare: 14, bottomRadius: 30)
    }
}
