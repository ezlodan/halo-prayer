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

    var collapsedSize: CGSize {
        CGSize(width: notchSize.width + Self.wing * 2, height: notchSize.height)
    }

    var expandedSize: CGSize {
        CGSize(width: max(540, notchSize.width + Self.wing * 2 + 60), height: notchSize.height + 258)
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

        let t = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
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
        if on { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
        syncMouseEvents()
    }

    private func syncMouseEvents() {
        panel?.ignoresMouseEvents = !state.isExpanded
    }
}
