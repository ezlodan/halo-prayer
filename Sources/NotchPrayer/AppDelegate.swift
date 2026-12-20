import AppKit
import SwiftUI
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let store = PrayerStore()
    private var notch: NotchController!
    private var statusItem: NSStatusItem!
    private let reminders = Reminders()
    private let onboarding = OnboardingWindow()
    private let widget = WidgetBridge()
    /// Sparkle, in Halo's own window (Updates.swift): checks the appcast once a day, and on
    /// "Check for Updates…". Updates are signed with Halo's own key, so only a build from this
    /// project installs.
    private let updater = HaloUpdater()
    private let updateDot = NSView()

    /// One Halo at a time: an older copy (a previous build, a second launch) would draw a second
    /// notch over this one, each with its own settings.
    func applicationWillFinishLaunching(_ notification: Notification) {
        let me = NSRunningApplication.current
        for other in NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            where other.processIdentifier != me.processIdentifier { other.terminate() }
        if Self.showsInDock { NSApp.setActivationPolicy(.regular) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        setUpMainMenu()
        notch = NotchController(store: store)
        notch.show()
        notch.state.showLocationMenu = { [weak self] in self?.popLocationMenu() }
        notch.state.showMenu = { [weak self] in self?.openMenuAtPointer() }
        let firstRun = OnboardingWindow.needed
        notch.niyyah.restore()
        // `--niyyah <seconds in> <length> <text>`: one under way; `--niyyah-side`: its set-up.
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--niyyah"), i + 3 < args.count, let a = Double(args[i + 1]), let b = Double(args[i + 2]) {
            notch.niyyah.preview(elapsed: a, length: b, text: args[i + 3])
        }
        // `--toggle-ramadan`: the same as its menu item.
        if args.contains("--toggle-ramadan") { DispatchQueue.main.async { self.toggleRamadan() } }
        if args.contains("--niyyah-side") { notch.niyyah.isShowing = true }
        if let i = args.firstIndex(of: "--niyyah-minutes"), i + 1 < args.count, let m = Int(args[i + 1]) { notch.niyyah.preset(minutes: m) }
        // `--niyyah-type`: puts the cursor in the intention field for half a second.
        if args.contains("--niyyah-type") {
            let model = notch.niyyah
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { MainActor.assumeIsolated { model.isEditing = true } }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.6) { MainActor.assumeIsolated { model.isEditing = false } }
        }
        // `--niyyah-extend <seconds>`: presses "+15 min" that long after launch.
        if let i = args.firstIndex(of: "--niyyah-extend"), i + 1 < args.count, let s = Double(args[i + 1]) {
            let model = notch.niyyah
            DispatchQueue.main.asyncAfter(deadline: .now() + s) { MainActor.assumeIsolated { model.extend() } }
        }
        // `--niyyah-hold <seconds>`: presses the card for that long, two seconds after launch.
        if let i = args.firstIndex(of: "--niyyah-hold"), i + 1 < args.count, let s = Double(args[i + 1]) {
            let model = notch.niyyah
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { MainActor.assumeIsolated { model.press() } }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2 + s) { MainActor.assumeIsolated { model.release() } }
        }
        store.onTick = { [weak self] previous, now in
            guard let self else { return }
            // The second before, so a mark in a window's last moments still belongs to it.
            self.notch.niyyah.tick(now)
            self.notch.followFast()
            self.reminders.tick(from: previous, to: now, window: self.store.window(at: previous))
        }
        store.start(requestLocation: !firstRun)
        setUpStatusItem()
        widget.start()
        startUpdater(firstRun: firstRun)

        if firstRun {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.onboarding.show(store: self.store, notch: self.notch)
                }
            }
        }

        // `--run-setup`: choose Run Setup Again from the menu, for checking the opening's log.
        if CommandLine.arguments.contains("--run-setup") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    let menu = self.menu
                    self.menuNeedsUpdate(menu)
                    guard let i = menu.items.firstIndex(where: { $0.action == #selector(self.showWelcome) }) else { return }
                    menu.performActionForItem(at: i)
                }
            }
        }
        // `--menu-test <item> [<item>]`: opens the menu and walks into those submenus with the
        // arrow keys, then prints where every window is. For checking nothing covers the notch.
        if let i = CommandLine.arguments.firstIndex(of: "--menu-test") {
            let path = CommandLine.arguments[(i + 1)...].prefix { !$0.hasPrefix("-") }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                MainActor.assumeIsolated { self?.walkMenu(Array(path)) }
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
        statusItem.button?.image = NSImage(systemSymbolName: "moon.stars", accessibilityDescription: "Halo")
        menu.delegate = self
        statusItem.button?.target = self
        statusItem.button?.action = #selector(openMenu)
        statusItem.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        for p in [placement, stylePreview, regionPreview] { p.notch = notch }
        // A small dot in Halo's orange on the icon while an update waits.
        if let button = statusItem.button {
            updateDot.wantsLayer = true
            updateDot.layer?.backgroundColor = NSColor(red: 0.96, green: 0.62, blue: 0.30, alpha: 1).cgColor
            updateDot.layer?.cornerRadius = 2.5
            let top = button.isFlipped ? 3 : button.bounds.maxY - 8
            updateDot.frame = NSRect(x: button.bounds.maxX - 7, y: top, width: 5, height: 5)
            updateDot.autoresizingMask = button.isFlipped ? [.minXMargin, .maxYMargin] : [.minXMargin, .minYMargin]
            updateDot.isHidden = true
            button.addSubview(updateDot)
        }
    }

    /// From a right-click on the open notch: the same menu, where the pointer is.
    private func openMenuAtPointer() {
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    private let menu = NSMenu()

    /// Under the icon like any other, except that an icon close to the notch would put it over the
    /// open notch; then it starts just past the notch's edge.
    @objc private func openMenu() {
        guard let button = statusItem.button, let window = button.window else { return }
        let icon = window.convertToScreen(button.convert(button.bounds, to: nil))
        let area = notch.menuArea(on: window.screen)
        button.highlight(true)
        menu.popUp(positioning: nil, at: NSPoint(x: max(icon.minX, area.minX), y: icon.minY - 5), in: nil)
        button.highlight(false)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        if let next = store.nextPrayer {
            let title = "\(next.kind.title) at \(store.timeString(next.time))  ·  in \(store.countdown(to: next.time))"
            menu.addItem(NSMenuItem(title: title, action: nil, keyEquivalent: ""))
        }
        let place = NSMenuItem(title: store.placeName, action: nil, keyEquivalent: "")
        place.image = NSImage(systemSymbolName: "location.fill", accessibilityDescription: "Location")
        menu.addItem(place)
        menu.addItem(.separator())

        // Prayer times: where, and how they're calculated.
        menu.addItem(.sectionHeader(title: "Prayer Times"))

        let locationItem = NSMenuItem(title: "Location", action: nil, keyEquivalent: "")
        let locations = NSMenu()
        let current = NSMenuItem(title: "Use Current Location", action: #selector(useCurrentLocation), keyEquivalent: "")
        current.target = self
        current.state = store.isManualLocation ? .off : .on
        locations.addItem(current)
        let city = NSMenuItem(title: "Choose City…", action: #selector(setCity), keyEquivalent: "")
        city.target = self
        locations.addItem(city)
        locations.delegate = placement
        locationItem.submenu = locations
        menu.addItem(locationItem)

        let methodItem = NSMenuItem(title: "Calculation Method", action: nil, keyEquivalent: "")
        let methods = NSMenu()
        for choice in MethodChoice.allCases {
            var title = choice.label
            if choice == .auto { title += " (\(MethodChoice.shortLabel(store.regionalMethod)))" }
            let item = NSMenuItem(title: title, action: #selector(pickMethod(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = choice.rawValue
            item.state = store.method == choice ? .on : .off
            methods.addItem(item)
            if choice == .auto { methods.addItem(.separator()) }
        }
        methods.delegate = placement
        methodItem.submenu = methods
        menu.addItem(methodItem)

        let madhabItem = NSMenuItem(title: "Asr Time", action: nil, keyEquivalent: "")
        let madhabs = NSMenu()
        for (title, value) in [("Standard (Shafiʿi, Maliki, Hanbali)", 1), ("Hanafi (later Asr)", 2)] {
            let item = NSMenuItem(title: title, action: #selector(pickMadhab(_:)), keyEquivalent: "")
            item.target = self
            item.tag = value
            item.state = store.madhab.rawValue == value ? .on : .off
            madhabs.addItem(item)
        }
        madhabs.delegate = placement
        madhabItem.submenu = madhabs
        menu.addItem(madhabItem)

        // How Halo looks (the skyline's city is in here too) and how it behaves.
        menu.addItem(.separator())
        let styleItem = NSMenuItem(title: "Style", action: nil, keyEquivalent: "")
        styleItem.submenu = styleMenu()
        menu.addItem(styleItem)
        let optionsItem = NSMenuItem(title: "Options", action: nil, keyEquivalent: "")
        let options = NSMenu()
        let reminders = NSMenuItem(title: "Halo Reminders", action: #selector(toggleReminders), keyEquivalent: "")
        reminders.target = self
        reminders.state = Reminders.isOn ? .on : .off
        reminders.toolTip = "A soft signal 10 and 5 minutes before each prayer's time ends."
        options.addItem(reminders)
        let sound = NSMenuItem(title: "Sound Effects", action: #selector(toggleSound), keyEquivalent: "")
        sound.target = self
        sound.state = IntroSound.isOn ? .on : .off
        sound.toolTip = "The soft choir in the intro and reminders. Haptics stay on."
        options.addItem(sound)
        let opens = NSMenuItem(title: "Open at Each Prayer", action: #selector(toggleOpensAtPrayer), keyEquivalent: "")
        opens.target = self
        opens.state = PrayerStore.opensAtPrayer ? .on : .off
        opens.toolTip = "Halo opens for a few seconds when a new prayer begins."
        options.addItem(opens)
        let fullScreen = NSMenuItem(title: "Show in Full Screen", action: #selector(toggleFullScreen), keyEquivalent: "")
        fullScreen.target = self
        fullScreen.state = NotchPanel.showsInFullScreen ? .on : .off
        fullScreen.toolTip = "Keep Halo over apps and videos in full screen."
        options.addItem(fullScreen)
        let dock = NSMenuItem(title: "Show in Dock", action: #selector(toggleDock), keyEquivalent: "")
        dock.target = self
        dock.state = Self.showsInDock ? .on : .off
        dock.toolTip = "Gives Halo a Dock icon, so it can be quit from the Dock and appears in Force Quit (⌥⌘⎋)."
        options.addItem(dock)
        options.addItem(.separator())
        let login = NSMenuItem(title: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        options.addItem(login)
        options.delegate = placement
        optionsItem.submenu = options
        menu.addItem(optionsItem)

        let ramadan = NSMenuItem(title: "Preview Ramadan", action: #selector(toggleRamadan), keyEquivalent: "")
        ramadan.target = self
        ramadan.state = Ramadan.previewStart != nil ? .on : .off
        ramadan.toolTip = "Shows Halo as it will look in Ramadan (Suhoor and Iftar, the last ten nights) by treating today as 27 Ramadan. Turn it off to go back."
        menu.addItem(ramadan)
        let welcome = NSMenuItem(title: "Run Setup Again…", action: #selector(showWelcome), keyEquivalent: "")
        welcome.target = self
        menu.addItem(welcome)
        // An update put off with "Later" waits here, with a dot on the menu bar icon.
        let update = NSMenuItem(title: updater.waiting.map { "Update to Halo \($0)…" } ?? "Check for Updates…",
                                action: #selector(checkForUpdates), keyEquivalent: "")
        update.target = self
        if updater.waiting != nil {
            update.image = NSImage(systemSymbolName: "arrow.down.circle.fill", accessibilityDescription: "Update available")
        }
        menu.addItem(update)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Halo", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    private func walkMenu(_ path: [String]) {
        var menu = self.menu
        menuNeedsUpdate(menu)
        var keys: [(UInt16, Int)] = []
        for title in path {
            let rows = menu.items.filter { !$0.isSeparatorItem && !$0.isSectionHeader && ($0.action != nil || $0.submenu != nil || $0.view != nil) }
            guard let at = rows.firstIndex(where: { $0.title == title }) else { print("no", title); return }
            // Stepping into a submenu already lands on its first row.
            for _ in 0..<(title == path.first ? at + 1 : at) { keys.append((125, NSDownArrowFunctionKey)) }
            keys.append((124, NSRightArrowFunctionKey))
            if let next = rows[at].submenu { menu = next }
        }
        for (n, key) in keys.enumerated() {
            let t = Timer(timeInterval: 0.8 + 0.12 * Double(n), repeats: false) { _ in
                let c = String(UnicodeScalar(UInt32(key.1))!)
                for type in [NSEvent.EventType.keyDown, .keyUp] {
                    if let e = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [.function, .numericPad], timestamp: ProcessInfo.processInfo.systemUptime,
                                                windowNumber: 0, context: nil, characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: key.0) { NSApp.postEvent(e, atStart: false) }
                }
            }
            RunLoop.main.add(t, forMode: .common)
        }
        let report = Timer(timeInterval: 1.8 + 0.12 * Double(keys.count), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                print("area", self.notch.menuArea(on: NSScreen.screens.first), "open", self.notch.state.isExpanded)
                let list = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
                for w in list where w[kCGWindowOwnerPID as String] as? Int32 == getpid() {
                    print(w[kCGWindowNumber as String] ?? "", w[kCGWindowLayer as String] ?? "", w[kCGWindowBounds as String] ?? "")
                }
                fflush(stdout)
            }
        }
        RunLoop.main.add(report, forMode: .common)
        openMenu()
    }

    // MARK: Style menu

    /// While this menu is up the notch previews the look being changed: open for the open-notch
    /// options, closed for the closed-notch ones. It goes back to normal when the menu closes.
    private let stylePreview = StylePreview()
    private let regionPreview = RegionPreview()
    private let placement = MenuPlacement()

    func confinementRect(for menu: NSMenu, on screen: NSScreen?) -> NSRect { notch.menuArea(on: screen) }

    private func styleMenu() -> NSMenu {
        let n = notch!
        let styles = NSMenu()
        styles.delegate = stylePreview
        let showOpen = { n.setPreview(open: true) }
        let showClosed = { n.setPreview(open: false) }

        // Rows keep the menu open when clicked, so several options can be tried in one go.
        styles.addItem(.sectionHeader(title: "Open Notch Background"))
        styles.addItem(StayOpenMenuRow.item("Frosted Glass", isOn: { n.state.glassFade }, onHover: showOpen) {
            withAnimation(Motion.standard) { n.state.glassFade = true }; n.updateBackdrop()
        })
        styles.addItem(StayOpenMenuRow.item("Solid", isOn: { !n.state.glassFade }, onHover: showOpen) {
            withAnimation(Motion.standard) { n.state.glassFade = false }; n.updateBackdrop()
        })

        styles.addItem(.sectionHeader(title: "Scenery"))
        let skylineItem = NSMenuItem(title: "Skyline City", action: nil, keyEquivalent: "")
        skylineItem.submenu = skylineMenu()
        styles.addItem(skylineItem)

        // Same names as the setup guide.
        styles.addItem(.sectionHeader(title: "Closed Notch"))
        for style in ClosedStyle.allCases {
            styles.addItem(StayOpenMenuRow.item(style.title, isOn: { n.state.closedStyle == style }, onHover: showClosed) {
                withAnimation(Motion.close) { n.state.closedStyle = style }
            })
        }
        return styles
    }

    /// Where you are, the skyline of everywhere else, or any city in the world. The notch shows
    /// each one as the pointer passes over it; a click keeps it. Prayer times never change.
    private func skylineMenu() -> NSMenu {
        let n = notch!
        let here = store.city
        let menu = NSMenu()
        // Inside the Style menu, which already holds the notch open: closing this one only
        // drops the city being previewed, it doesn't close the notch.
        menu.delegate = regionPreview
        func row(_ title: String, _ choice: String) -> NSMenuItem {
            StayOpenMenuRow.item(title, isOn: { n.state.skyline == choice }, onHover: { n.setPreview(open: true, immediately: true); n.showSkyline(choice) }) {
                n.state.skyline = choice
            }
        }
        menu.addItem(row(here.map { "Automatic (\($0.name))" } ?? "Automatic", SkylineChoice.automatic))
        menu.addItem(row("Default", SkylineChoice.plain))
        menu.addItem(.separator())
        for region in City.Region.allCases {
            let cities = City.inRegion(region)
            let item = NSMenuItem(title: region.rawValue, action: nil, keyEquivalent: "")
            let list = NSMenu()
            list.delegate = regionPreview
            for c in cities { list.addItem(row(c.name, c.id)) }
            item.submenu = list
            // Which region the picked city is in.
            item.state = cities.contains { $0.id == n.state.skyline } ? .on : .off
            menu.addItem(item)
        }
        return menu
    }

    func menuDidClose(_ menu: NSMenu) { notch.endPreview() }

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

    @objc private func toggleRamadan() {
        store.setRamadanPreview(Ramadan.previewStart == nil)
        notch.followFast()
    }

    @objc private func toggleReminders() { Reminders.isOn.toggle() }

    @objc private func toggleSound() { IntroSound.isOn.toggle() }

    @objc private func checkForUpdates() {
        NSApp.activate(ignoringOtherApps: true)
        updater.checkForUpdates()
    }

    private func startUpdater(firstRun: Bool) {
        updater.store = store
        let niyyah = notch.niyyah
        updater.isBusy = { niyyah.session != nil }
        updater.onWaitingChange = { [weak self] v in self?.updateDot.isHidden = v == nil }
        updater.start()
        // Not over the welcome: a first run has nothing new to show anyway.
        updater.launched(firstRun: firstRun)
        if let i = CommandLine.arguments.firstIndex(of: "--update-preview") {
            let what = i + 1 < CommandLine.arguments.count ? CommandLine.arguments[i + 1] : "available"
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                MainActor.assumeIsolated { self?.updater.preview(what) }
            }
        }
    }

    @objc private func toggleOpensAtPrayer() { PrayerStore.opensAtPrayer.toggle() }

    @objc private func toggleFullScreen() {
        NotchPanel.showsInFullScreen.toggle()
        notch.applySpaces()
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

    /// On by default (iz's call): Halo is a regular app with a Dock icon, which lists it in Force
    /// Quit and gives it Halo ▸ Quit in the menu bar. Off, it lives only in the notch and menu bar.
    static var showsInDock: Bool {
        get { UserDefaults.standard.object(forKey: "app.showsInDock") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "app.showsInDock") }
    }

    @objc private func toggleDock() {
        Self.showsInDock.toggle()
        NSApp.setActivationPolicy(Self.showsInDock ? .regular : .accessory)
    }

    /// The menu bar shown while Halo is the active app (only with a Dock icon): Halo ▸ Quit.
    private func setUpMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "Halo")
        appMenu.addItem(NSMenuItem(title: "About Halo", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: ""))
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "Hide Halo", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"))
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "Quit Halo", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        appItem.submenu = appMenu
        main.addItem(appItem)
        // Copy and paste in the text fields (Set City, setup, the niyyah).
        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(NSMenuItem(title: "Undo", action: Selector(("undo:")), keyEquivalent: "z"))
        edit.addItem(.separator())
        edit.addItem(NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        edit.addItem(NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        edit.addItem(NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        edit.addItem(NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editItem.submenu = edit
        main.addItem(editItem)
        NSApp.mainMenu = main
    }

    /// Right-clicking the Dock icon shows Halo's menu (Quit included); clicking it opens the notch for a moment.
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        menuNeedsUpdate(menu)
        return menu
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        notch.peek(quietly: true)
        return false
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
    private let onHover: (() -> Void)?
    private var tracking: NSTrackingArea?

    static func item(_ title: String, isOn: @escaping () -> Bool, onHover: (() -> Void)? = nil,
                     action: @escaping () -> Void) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.view = StayOpenMenuRow(title: title, isOn: isOn, onHover: onHover, action: action)
        return item
    }

    init(title: String, isOn: @escaping () -> Bool, onHover: (() -> Void)? = nil, action: @escaping () -> Void) {
        self.title = title; self.isOn = isOn; self.onHover = onHover; self.action = action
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
    override func mouseEntered(with event: NSEvent) { needsDisplay = true; onHover?() }
    /// Runs the hover action when the menu highlights this row (keyboard, or a submenu where
    /// the tracking area missed the pointer).
    func hover() { onHover?() }
    override func mouseExited(with event: NSEvent) { needsDisplay = true }

    override func mouseUp(with event: NSEvent) {
        onHover?()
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


/// Keeps a menu to the right of the open notch, clear of what it is changing.
@MainActor
class MenuPlacement: NSObject, NSMenuDelegate {
    weak var notch: NotchController?
    func confinementRect(for menu: NSMenu, on screen: NSScreen?) -> NSRect { notch?.menuArea(on: screen) ?? .zero }
}

/// Opens the notch while the Style or Skyline menu is up, so changes show as they're made.
@MainActor
final class StylePreview: MenuPlacement {
    func menuWillOpen(_ menu: NSMenu) { notch?.setPreview(open: true, immediately: true) }
    /// Crossing a "Closed Notch" row on the way into Skyline City mustn't close the notch.
    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
        if item?.submenu != nil { notch?.setPreview(open: true) }
    }
    func menuDidClose(_ menu: NSMenu) {
        notch?.showSkyline(nil, immediately: true)
        notch?.endPreview()
    }
}

/// A region's cities: each shows in the notch under the pointer, and the picked one again after.
@MainActor
final class RegionPreview: MenuPlacement {
    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) { (item?.view as? StayOpenMenuRow)?.hover() }
    func menuDidClose(_ menu: NSMenu) {
        notch?.showSkyline(nil)
        menu.supermenu?.items.forEach { $0.view?.needsDisplay = true }
    }
}
