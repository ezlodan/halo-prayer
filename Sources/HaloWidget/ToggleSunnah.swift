import AppIntents
import Foundation

/// Ticks or unticks one prayer, straight from the widget. WidgetKit redraws it afterwards.
struct ToggleSunnah: AppIntent {
    static let title: LocalizedStringResource = "Tick a Sunnah Prayer"
    static let isDiscoverable = false

    @Parameter(title: "Prayer") var item: String
    @Parameter(title: "Day") var day: String

    init() {}
    init(item: String, day: String) { self.item = item; self.day = day }

    func perform() async throws -> some IntentResult {
        if let defaults = HaloShared.defaults, let item = SunnahItem(rawValue: item) {
            var log = SunnahLog(from: defaults)
            log.toggle(item, day: day)
            log.save(to: defaults)
        }
        return .result()
    }
}
