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

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
