import AppKit

// `--haptic-test`: feel the intro's haptics without its window, then quit.
if CommandLine.arguments.contains("--haptic-test") {
    Task { @MainActor in
        await IntroHapticTrack.test()
        exit(0)
    }
    RunLoop.main.run()
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
