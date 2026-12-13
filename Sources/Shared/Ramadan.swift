import Foundation

/// Ramadan by the Umm al-Qura calendar, or "Preview Ramadan" from the menu: from today on, every
/// day counts as Ramadan, and the date reads as its 27th, in the last ten nights.
enum Ramadan {
    /// Shared with the widget where there is one.
    private static let defaults = HaloShared.defaults ?? .standard
    private static let key = "ramadan.preview"

    /// The first day the preview covers; nil when it's off.
    static var previewStart: Date? {
        get {
            let t = defaults.double(forKey: key)
            return t > 0 ? Date(timeIntervalSince1970: t) : nil
        }
        set {
            if let newValue { defaults.set(newValue.timeIntervalSince1970, forKey: key) } else { defaults.removeObject(forKey: key) }
        }
    }

    static func contains(_ day: Date) -> Bool {
        if let start = previewStart, day >= start { return true }
        // Noon, so the Hijri month is read for the middle of the day.
        return Calendar(identifier: .islamicUmmAlQura).component(.month, from: day.addingTimeInterval(12 * 3600)) == 9
    }

    /// The date to write in Hijri.
    static func hijriDate(for date: Date) -> Date {
        guard previewStart != nil else { return date }
        return Calendar(identifier: .islamicUmmAlQura)
            .nextDate(after: date, matching: DateComponents(month: 9, day: 27, hour: 12), matchingPolicy: .nextTime) ?? date
    }
}
