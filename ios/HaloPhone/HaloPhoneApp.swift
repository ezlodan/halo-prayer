import SwiftUI
import WidgetKit

@main
struct HaloPhoneApp: App {
    @StateObject private var store = PhoneStore()
    @StateObject private var scrub = ScrubModel()
    @StateObject private var niyyah = NiyyahModel()
    @StateObject private var sunnah = SunnahStore()
    @StateObject private var reminders = Reminders()
    @StateObject private var tasbih = TasbihModel()
    @Environment(\.scenePhase) private var phase

    /// The system's own titles and tab names, in the same rounded face as the rest.
    init() {
        func rounded(_ size: CGFloat, _ weight: UIFont.Weight) -> UIFont {
            let f = UIFont.systemFont(ofSize: size, weight: weight)
            return f.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) } ?? f
        }
        UINavigationBar.appearance().titleTextAttributes = [.font: rounded(17, .semibold)]
        UITabBarItem.appearance().setTitleTextAttributes([.font: rounded(10, .semibold)], for: .normal)
    }

    var body: some Scene {
        WindowGroup {
            RootTabs()
                .environmentObject(store)
                .environmentObject(scrub)
                .environmentObject(niyyah)
                .environmentObject(sunnah)
                .environmentObject(reminders)
                .environmentObject(tasbih)
                .preferredColorScheme(.dark)
                .onAppear {
                    store.start()
                    launchArguments()
                }
                .onChange(of: phase) { _, p in
                    guard p == .active else { return }
                    store.start()
                    sunnah.reload()            // a widget may have ticked one meanwhile
                    reminders.refreshAuthorization()
                    NextPrayerActivity.refresh(store)
                }
                .onChange(of: store.today) { _, _ in
                    reminders.schedule(with: store)
                    NextPrayerActivity.refresh(store)
                }
                .onChange(of: store.now) { _, now in niyyah.tick(now) }
                // The last ten minutes of a prayer's time: the Halo signal, once, while Halo is open.
                .onChange(of: store.isApproaching) { _, near in
                    if near && reminders.endingSoon { Haptics.signal() }
                }
        }
    }

    /// For screenshots and checking: `-HaloArrival YES`, `-HaloNiyyah <minutes elapsed>`,
    /// `-HaloStyle detailed|minimal`, `-HaloPlace <city>`, `-HaloHours <ahead>`.
    private func launchArguments() {
        let d = UserDefaults.standard
        if let s = d.string(forKey: "HaloStyle").flatMap(IslandStyle.named) { store.islandStyle = s }
        if d.object(forKey: "HaloNiyyah") != nil, niyyah.session == nil {
            niyyah.preview(elapsed: d.double(forKey: "HaloNiyyah") * 60, length: 3600, text: "Write the chapter")
        }
        if let city = d.string(forKey: "HaloPlace") { store.setCity(city) { _ in } }
        if d.bool(forKey: "HaloArrival") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { store.previewArrival() }
        }
    }
}
