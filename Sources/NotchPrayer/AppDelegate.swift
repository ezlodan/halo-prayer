import AppKit
import SwiftUI
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let store = PrayerStore()
    private var notch: NotchController!
    private var statusItem: NSStatusItem!
    private let onboarding = OnboardingWindow()

    func applicationDidFinishLaunching(_ notification: Notification) {
        notch = NotchController(store: store)
        notch.show()
        notch.state.showLocationMenu = { [weak self] in self?.popLocationMenu() }
        let firstRun = OnboardingWindow.needed
        store.start(requestLocation: !firstRun)
        setUpStatusItem()

        if firstRun {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.onboarding.show(store: self.store, notch: self.notch)
                }
            }
        }

        // `--preview-open`: hold the notch open (for checking the design or taking screenshots).
        if CommandLine.arguments.contains("--preview-open") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                MainActor.assumeIsolated {
                    self?.notch.holdOpen()
                }
            }
        }

        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    @objc private func screensChanged() { notch.reposition() }

    // MARK: Menu bar item (settings live here so the notch stays clean)

    private func setUpStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "moon.stars", accessibilityDescription: "Notch Prayer")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        if let next = store.nextPrayer {
            let title = "\(next.kind.title) at \(store.timeString(next.time))  ·  in \(store.countdown(to: next.time, compact: true))"
            menu.addItem(NSMenuItem(title: title, action: nil, keyEquivalent: ""))
        }
        menu.addItem(NSMenuItem(title: "📍 \(store.placeName)", action: nil, keyEquivalent: ""))
        menu.addItem(.separator())

        // Calculation method
        let methodItem = NSMenuItem(title: "Calculation Method", action: nil, keyEquivalent: "")
        let methods = NSMenu()
        for choice in MethodChoice.allCases {
            var title = choice.label
            if choice == .auto { title += " — \(MethodChoice.shortLabel(store.regionalMethod))" }
            let item = NSMenuItem(title: title, action: #selector(pickMethod(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = choice.rawValue
            item.state = store.method == choice ? .on : .off
            methods.addItem(item)
            if choice == .auto { methods.addItem(.separator()) }
        }
        methodItem.submenu = methods
        menu.addItem(methodItem)

        // Madhab
        let madhabItem = NSMenuItem(title: "Asr (Madhab)", action: nil, keyEquivalent: "")
        let madhabs = NSMenu()
        for (title, value) in [("Shafiʿi, Maliki, Hanbali (standard)", 1), ("Hanafi", 2)] {
            let item = NSMenuItem(title: title, action: #selector(pickMadhab(_:)), keyEquivalent: "")
            item.target = self
            item.tag = value
            item.state = store.madhab.rawValue == value ? .on : .off
            madhabs.addItem(item)
        }
        madhabItem.submenu = madhabs
        menu.addItem(madhabItem)

        menu.addItem(.separator())
        let current = NSMenuItem(title: "Use Current Location", action: #selector(useCurrentLocation), keyEquivalent: "")
        current.target = self
        current.state = store.isManualLocation ? .off : .on
        menu.addItem(current)
        let city = NSMenuItem(title: "Set City…", action: #selector(setCity), keyEquivalent: "")
        city.target = self
        menu.addItem(city)

        menu.addItem(.separator())
        let styleItem = NSMenuItem(title: "Style", action: nil, keyEquivalent: "")
        let styles = NSMenu()
        // These rows keep the menu open when clicked, so several options can be changed in one go.
        let n = notch!
        styles.addItem(StayOpenMenuRow.item("Glass Fade", isOn: { n.state.glassFade }) {
            n.state.glassFade = true; n.updateBackdrop()
        })
        styles.addItem(StayOpenMenuRow.item("Classic", isOn: { !n.state.glassFade }) {
            n.state.glassFade = false; n.updateBackdrop()
        })
        styles.addItem(.separator())
        styles.addItem(StayOpenMenuRow.item("City Skyline", isOn: { !n.state.waterfront }) { n.state.waterfront = false })
        styles.addItem(StayOpenMenuRow.item("Waterfront", isOn: { n.state.waterfront }) { n.state.waterfront = true })
        styles.addItem(.separator())
        styles.addItem(StayOpenMenuRow.item("Minimal Notch", isOn: { n.state.minimal }) {
            withAnimation(Motion.close) { n.state.minimal.toggle() }
        })
        styleItem.submenu = styles
        menu.addItem(styleItem)
        let login = NSMenuItem(title: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        let welcome = NSMenuItem(title: "Show Welcome…", action: #selector(showWelcome), keyEquivalent: "")
        welcome.target = self
        menu.addItem(welcome)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Notch Prayer", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    // MARK: Location menu (from the notch)

    private func popLocationMenu() {
        let menu = NSMenu()
        let current = NSMenuItem(title: "Current Location", action: #selector(useCurrentLocation), keyEquivalent: "")
        current.target = self
        current.image = NSImage(systemSymbolName: "location.fill", accessibilityDescription: nil)
        current.state = store.isManualLocation ? .off : .on
        menu.addItem(current)

        if !store.recentPlaces.isEmpty {
            menu.addItem(.separator())
            let header = NSMenuItem(title: "Recent", action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
            for place in store.recentPlaces {
                let item = NSMenuItem(title: place.name, action: #selector(pickRecent(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = place.name
                item.state = store.isManualLocation && store.placeName == place.name ? .on : .off
                menu.addItem(item)
            }
        }

        menu.addItem(.separator())
        let search = NSMenuItem(title: "Choose City…", action: #selector(setCity), keyEquivalent: "")
        search.target = self
        search.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)
        menu.addItem(search)

        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    @objc private func pickRecent(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String,
              let place = store.recentPlaces.first(where: { $0.name == name }) else { return }
        store.select(place)
    }

    @objc private func pickMethod(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let m = MethodChoice(rawValue: raw) else { return }
        store.method = m
    }

    @objc private func pickMadhab(_ sender: NSMenuItem) {
        store.madhab = sender.tag == 2 ? .hanafi : .shafi
    }

    @objc private func showWelcome() { onboarding.show(store: store, notch: notch) }

    @objc private func useCurrentLocation() { store.useCurrentLocation() }

    @objc private func setCity() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Set your city"
        alert.informativeText = "Prayer times will be calculated for this place instead of your current location."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.placeholderString = "e.g. Toronto, Canada"
        alert.accessoryView = field
        alert.addButton(withTitle: "Set")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let query = field.stringValue.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return }
        store.setCity(query) { ok in
            if !ok {
                let fail = NSAlert()
                fail.messageText = "Couldn’t find “\(query)”"
                fail.informativeText = "Try adding the country, like “Leeds, UK”."
                fail.runModal()
            }
        }
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSSound.beep()
        }
    }
}


/// A checkable menu row drawn as a custom view. Menu items with views don't close the menu
/// when clicked, so the Style menu stays open while several options are changed; clicking
/// elsewhere or pressing Escape closes it as usual.
@MainActor
final class StayOpenMenuRow: NSView {
    private let title: String
    private let isOn: () -> Bool
    private let action: () -> Void
    private var tracking: NSTrackingArea?

    static func item(_ title: String, isOn: @escaping () -> Bool, action: @escaping () -> Void) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.view = StayOpenMenuRow(title: title, isOn: isOn, action: action)
        return item
    }

    init(title: String, isOn: @escaping () -> Bool, action: @escaping () -> Void) {
        self.title = title; self.isOn = isOn; self.action = action
        let font = NSFont.menuFont(ofSize: 0)
        let w = (title as NSString).size(withAttributes: [.font: font]).width + 60
        super.init(frame: NSRect(x: 0, y: 0, width: max(180, ceil(w)), height: 24))
        autoresizingMask = [.width]
        setAccessibilityElement(true)
        setAccessibilityRole(.menuItem)
        setAccessibilityLabel(title)
    }

    required init?(coder: NSCoder) { fatalError() }

    private var highlighted: Bool { enclosingMenuItem?.isHighlighted ?? false }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = tracking { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                               owner: self, userInfo: nil)
        addTrackingArea(t); tracking = t
    }
    override func mouseEntered(with event: NSEvent) { needsDisplay = true }
    override func mouseExited(with event: NSEvent) { needsDisplay = true }

    override func mouseUp(with event: NSEvent) {
        action()
        // Refresh every row in this menu, since the options in a group are exclusive.
        enclosingMenuItem?.menu?.items.forEach { $0.view?.needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        let hot = highlighted || (window.map { bounds.contains(convert($0.mouseLocationOutsideOfEventStream, from: nil)) } ?? false)
        if hot {
            NSColor.selectedContentBackgroundColor.setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 5, dy: 0), xRadius: 6, yRadius: 6).fill()
        }
        let color: NSColor = hot ? .selectedMenuItemTextColor : .labelColor
        let font = NSFont.menuFont(ofSize: 0)
        if isOn(), let check = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: font.pointSize - 1, weight: .semibold)
                .applying(.init(paletteColors: [color]))) {
            let size = check.size
            check.draw(in: NSRect(x: 12, y: (bounds.height - size.height) / 2, width: size.width, height: size.height))
        }
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let h = (title as NSString).size(withAttributes: attrs).height
        (title as NSString).draw(at: NSPoint(x: 30, y: (bounds.height - h) / 2), withAttributes: attrs)
    }
}
