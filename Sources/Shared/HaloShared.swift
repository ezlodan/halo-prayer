import Adhan
import Foundation

/// What the app and its desktop widget share, through an App Group: the place and calculation
/// settings (written by the app) and the sunnah log (written by the widget).
enum HaloShared {
    /// Set per build in Info.plist, because it starts with the signing team's ID. Nil in builds
    /// without a widget (`build.sh`).
    static let defaults: UserDefaults? = {
        guard let id = Bundle.main.object(forInfoDictionaryKey: "HaloAppGroup") as? String,
              let first = id.first, first != ".", first != "$" else { return nil }
        return UserDefaults(suiteName: id)
    }()

    static let settingsKey = "settings", logKey = "sunnah.log"
}

/// Everything needed to work out prayer times away from the app.
struct HaloSettings: Codable, Equatable {
    var latitude, longitude: Double
    var place: String
    var country: String?
    var method: String
    var madhab: Int
    var waterfront: Bool
    /// A `SkylineChoice`; nil in settings saved before there was one.
    var skyline: String?
    /// The place's own time zone. Nil (the Mac, and settings saved before it was kept) means this device's.
    var timeZone: String? = nil

    var zone: TimeZone { timeZone.flatMap(TimeZone.init(identifier:)) ?? .current }

    static func load(from defaults: UserDefaults) -> HaloSettings? {
        defaults.data(forKey: HaloShared.settingsKey).flatMap { try? JSONDecoder().decode(Self.self, from: $0) }
    }

    func save(to defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: HaloShared.settingsKey) }
    }

    /// The same calculation as the app's `PrayerStore`.
    func schedule(for date: Date) -> DaySchedule? {
        let coords = Coordinates(latitude: latitude, longitude: longitude)
        let choice = MethodChoice(rawValue: method) ?? .auto
        var params = (choice.adhan ?? MethodChoice.recommended(forCountry: country)).params
        params.madhab = Madhab(rawValue: madhab) ?? .shafi
        params.highLatitudeRule = HighLatitudeRule.recommended(for: coords)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return DaySchedule(day: calendar.startOfDay(for: date), coordinates: coords, params: params, zone: zone)
    }
}
