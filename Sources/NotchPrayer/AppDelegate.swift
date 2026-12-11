import AppKit
import SwiftUI
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let store = PrayerStore()
    private var notch: NotchController!
    private var statusItem: NSStatusItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        notch = NotchController(store: store)
        notch.show()
        notch.state.showLocationMenu = { [weak self] in self?.popLocationMenu() }
        store.start()
        setUpStatusItem()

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
        for (title, glass) in [("Glass Fade", true), ("Classic", false)] {
            let item = NSMenuItem(title: title, action: #selector(pickStyle(_:)), keyEquivalent: "")
            item.target = self
            item.tag = glass ? 1 : 0
            item.state = notch.state.glassFade == glass ? .on : .off
            styles.addItem(item)
        }
        styles.addItem(.separator())
        for (title, water) in [("City Skyline", false), ("Waterfront", true)] {
            let item = NSMenuItem(title: title, action: #selector(pickScenery(_:)), keyEquivalent: "")
            item.target = self
            item.tag = water ? 1 : 0
            item.state = notch.state.waterfront == water ? .on : .off
            styles.addItem(item)
        }
        styles.addItem(.separator())
        let minimal = NSMenuItem(title: "Minimal Notch", action: #selector(toggleMinimal), keyEquivalent: "")
        minimal.target = self
        minimal.state = notch.state.minimal ? .on : .off
        styles.addItem(minimal)
        styleItem.submenu = styles
        menu.addItem(styleItem)
        let login = NSMenuItem(title: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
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

    @objc private func useCurrentLocation() { store.useCurrentLocation() }

    @objc private func pickStyle(_ sender: NSMenuItem) {
        notch.state.glassFade = sender.tag == 1
        notch.updateBackdrop()
    }

    @objc private func pickScenery(_ sender: NSMenuItem) { notch.state.waterfront = sender.tag == 1 }

    @objc private func toggleMinimal() {
        withAnimation(Motion.close) { notch.state.minimal.toggle() }
    }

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
