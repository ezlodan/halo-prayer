import AppKit

// `--sound-test`: hear the intro's sound without its window, then quit.
if CommandLine.arguments.contains("--sound-test") {
    Task { @MainActor in
        await IntroHapticTrack.soundTest()
        exit(0)
    }
    RunLoop.main.run()
}

// `--haptic-test`: feel and hear the intro without its window, then quit.
if CommandLine.arguments.contains("--haptic-test") {
    Task { @MainActor in
        await IntroHapticTrack.test()
        exit(0)
    }
    RunLoop.main.run()
}

// `--reminder-test`: hear and feel Halo's signals, then quit.
if CommandLine.arguments.contains("--reminder-test") {
    Task { @MainActor in
        await HaloSignal.test()
        exit(0)
    }
    RunLoop.main.run()
}

// `--windows`: print the day's prayer windows and when reminders fire, then quit.
if CommandLine.arguments.contains("--windows") {
    MainActor.assumeIsolated {
        let store = PrayerStore()
        store.start(requestLocation: false)
        var t = Calendar.current.startOfDay(for: Clock.now)
        let end = t.addingTimeInterval(86_400)
        while t < end, let w = store.window(at: t) {
            print(w.title, w.isWaiting ? "(waiting)" : "", w.start.formatted(), "->", w.end.formatted())
            t = w.end
        }
    }
    exit(0)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(AppDelegate.showsInDock ? .regular : .accessory)
    app.run()
}
