import AppKit
import SwiftUI
import Combine

/// Geometry and open/closed state of the notch surface.
@MainActor
final class NotchState: ObservableObject {
    @Published var notchSize = CGSize(width: 185, height: 32)
    @Published var hasNotch = false
    @Published var isHovering = false
    @Published var isArrival = false

    var isExpanded: Bool { isHovering || isArrival }

    static let wing: CGFloat = 86
    /// Strip below the notch that carries the progress line.
    static let chin: CGFloat = 7

    var collapsedSize: CGSize {
        CGSize(width: notchSize.width + Self.wing * 2, height: notchSize.height + Self.chin)
    }

    var expandedSize: CGSize {
        CGSize(width: max(432, notchSize.width + Self.wing * 2 + 20), height: notchSize.height + 186)
    }
}

/// The time the sun is showing. Follows the cursor along the path while hovering the sky,
/// glides back to "now" on release, snaps to prayers with haptics.
@MainActor
final class ScrubModel: ObservableObject {
    /// nil means "now".
    @Published private(set) var time: Date?
    @Published private(set) var snapped: Marker?
    @Published private(set) var isActive = false
    /// The sky's frame in canvas coordinates, reported by the view.
    var sceneFrame: CGRect = .zero

    private var lastHour: Int?
    private var lastAbove: Bool?

    func update(pointer: CGPoint?, store: PrayerStore) {
        guard let d = store.today, sceneFrame.width > 0 else { reset(); return }
        let noon = d[.dhuhr]
        var target: Date?
        var snap: Marker?

        if let p = pointer, sceneFrame.insetBy(dx: -8, dy: -18).contains(p) {
            var f = Double((p.x - sceneFrame.minX) / sceneFrame.width)
            f = min(0.999, max(0.001, f))
            // Magnetic snap to the nearest marker.
            var best = 0.013
            for m in Marker.all {
                guard let t = d.time(m) else { continue }
                let mf = SunPath.fraction(t, noon: noon)
                if abs(mf - f) < best { best = abs(mf - f); snap = m; f = mf }
            }
            target = SunPath.date(fraction: f, noon: noon)
        }

        if isActive != (target != nil) { isActive = target != nil }
        if snap != snapped {
            withAnimation(Motion.pop) { snapped = snap }
            if snap != nil { Haptics.snap() }
        }

        // Ease towards the target (fluid follow), or back to now on release.
        let goal = target ?? store.now
        let current = time ?? store.now
        let k = target != nil ? (snap != nil ? 0.45 : 0.3) : 0.16
        let next = current.addingTimeInterval(goal.timeIntervalSince(current) * k)
        if target == nil && abs(goal.timeIntervalSince(next)) < 120 {
            if time != nil { time = nil }
            lastHour = nil; lastAbove = nil
            return
        }
        time = next

        guard target != nil else { return }
        // Haptic texture: a tick per hour of the day, a heavier knock when crossing the horizon.
        let hour = Int(SunPath.fraction(next, noon: noon) * 24)
        if let lastHour, hour != lastHour, snap == nil { Haptics.tick() }
        lastHour = hour
        let above = next >= d[.sunrise] && next < d[.maghrib]
        if let lastAbove, above != lastAbove { Haptics.horizon() }
        lastAbove = above
    }

    func reset() {
        if time != nil { time = nil }
        if snapped != nil { snapped = nil }
        if isActive { isActive = false }
        lastHour = nil; lastAbove = nil
    }
}

/// Pointer position in the SwiftUI canvas (top-left origin). Kept separate from
/// NotchState so 30 Hz updates only re-render the views that track hover.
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
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        ignoresMouseEvents = true
    }

    // Never steal keyboard focus from whatever the user is typing in.
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Lets clicks land on the first try even though the panel never becomes key.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class NotchController {
    static let canvas = CGSize(width: 720, height: 360)

    let store: PrayerStore
    let state = NotchState()
    let pointer = PointerModel()
    let scrub = ScrubModel()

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
        let root = NotchRootView()
            .environmentObject(store)
            .environmentObject(state)
            .environmentObject(pointer)
            .environmentObject(scrub)
        let host = FirstMouseHostingView(rootView: root)
        host.frame = NSRect(origin: .zero, size: Self.canvas)
        panel.contentView = host
        reposition()
        panel.orderFrontRegardless()

        store.$arrival
            .map { $0 != nil }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] on in
                MainActor.assumeIsolated { self?.arrivalChanged(on) }
            }
            .store(in: &bag)

        let t = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.trackPointer() }
        }
        RunLoop.main.add(t, forMode: .common)
        pollTimer = t
    }

    private func arrivalChanged(_ on: Bool) {
        withAnimation(on ? Motion.open : Motion.close) { state.isArrival = on }
        syncMouseEvents()
        if on { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
    }

    /// The built-in display with a notch, otherwise the main display (where we draw a notch-sized pill).
    private func targetScreen() -> NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens.first
    }

    func reposition() {
        guard let panel, let screen = targetScreen() else { return }
        let f = screen.frame
        if screen.safeAreaInsets.top > 0,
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

    /// Area (screen coordinates) that counts as "on the notch".
    private func hotRect() -> NSRect {
        let size = state.isExpanded ? state.expandedSize : state.collapsedSize
        let pad: CGFloat = state.isExpanded ? 12 : 4
        return NSRect(x: screenFrame.midX - size.width / 2 - pad,
                      y: screenFrame.maxY - size.height - pad,
                      width: size.width + pad * 2,
                      height: size.height + pad + 1)
    }

    private func trackPointer() {
        let mouse = NSEvent.mouseLocation
        let inside = hotRect().contains(mouse)

        if state.isExpanded {
            let p = CGPoint(x: mouse.x - (screenFrame.midX - Self.canvas.width / 2),
                            y: screenFrame.maxY - mouse.y)
            if pointer.location != p { pointer.location = p }
        } else if pointer.location != nil {
            pointer.location = nil
        }
        if state.isExpanded {
            scrub.update(pointer: pointer.location, store: store)
        } else {
            scrub.reset()
        }

        if inside {
            closeWork?.cancel(); closeWork = nil
            if !state.isHovering && openWork == nil {
                let w = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.setHovering(true) } }
                openWork = w
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06, execute: w)
            }
        } else {
            openWork?.cancel(); openWork = nil
            if state.isHovering && closeWork == nil {
                let w = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.setHovering(false) } }
                closeWork = w
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: w)
            }
        }
    }

    private func setHovering(_ on: Bool) {
        openWork = nil; closeWork = nil
        guard state.isHovering != on else { return }
        withAnimation(on ? Motion.open : Motion.close) { state.isHovering = on }
        if on { Haptics.open() }
        syncMouseEvents()
    }

    private func syncMouseEvents() {
        panel?.ignoresMouseEvents = !state.isExpanded
    }
}
