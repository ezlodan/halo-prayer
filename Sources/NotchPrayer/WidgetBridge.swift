import Combine
import Foundation
import WidgetKit

/// Hands the place and calculation settings to the desktop widget whenever they change. Only
/// reads the app's own saved settings, so nothing else in the app has to know about it.
@MainActor
final class WidgetBridge {
    private var watcher: AnyCancellable?

    func start() {
        guard let shared = HaloShared.defaults else { return }
        // Ticks made in the tracker popover, before the widget existed.
        if shared.data(forKey: HaloShared.logKey) == nil,
           let old = UserDefaults.standard.data(forKey: HaloShared.logKey) {
            shared.set(old, forKey: HaloShared.logKey)
        }
        publish(to: shared)
        watcher = NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .debounce(for: .seconds(0.5), scheduler: RunLoop.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.publish(to: shared) } }
    }

    private func publish(to shared: UserDefaults) {
        let d = UserDefaults.standard
        guard d.object(forKey: "lat") != nil else { return }
        let settings = HaloSettings(latitude: d.double(forKey: "lat"), longitude: d.double(forKey: "lon"),
                                    place: d.string(forKey: "place") ?? "", country: d.string(forKey: "country"),
                                    method: d.string(forKey: "method") ?? "", madhab: d.integer(forKey: "madhab"),
                                    waterfront: d.bool(forKey: "style.waterfront"), skyline: d.string(forKey: "style.skyline"))
        guard settings != HaloSettings.load(from: shared) else { return }
        settings.save(to: shared)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
