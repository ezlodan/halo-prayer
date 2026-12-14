import Foundation

/// One voluntary prayer that can be ticked off for the day.
enum SunnahItem: String, CaseIterable, Codable, Identifiable {
    case qiyam, fajrBefore, duha, dhuhrBefore, dhuhrAfter, maghribAfter, ishaAfter, witr, taraweeh

    var id: String { rawValue }

    /// The row label (and VoiceOver label).
    var title: String {
        switch self {
        case .qiyam: "Qiyam"
        case .fajrBefore: "2 before Fajr"
        case .duha: "Duha"
        case .dhuhrBefore: "4 before Dhuhr"
        case .dhuhrAfter: "2 after Dhuhr"
        case .maghribAfter: "2 after Maghrib"
        case .ishaAfter: "2 after Isha"
        case .witr: "Witr"
        case .taraweeh: "Taraweeh"
        }
    }

    /// Qiyam is extra: it never counts toward the day's total.
    var counts: Bool { self != .qiyam }

    /// The prayer each item belongs to, for the name on its card.
    var group: String {
        switch self {
        case .fajrBefore: "Fajr"
        case .duha: "Morning"
        case .dhuhrBefore, .dhuhrAfter: "Dhuhr"
        case .maghribAfter: "Maghrib"
        case .ishaAfter, .witr, .taraweeh: "Isha"
        case .qiyam: "Extra"
        }
    }

    /// The cards' order: the prayer day from Fajr round to the night.
    static let dayOrder: [SunnahItem] =
        [.fajrBefore, .duha, .dhuhrBefore, .dhuhrAfter, .maghribAfter, .ishaAfter, .witr, .taraweeh, .qiyam]
}

/// One prayer day at one moment: which sunnah prayers it has and which have begun. A day runs
/// Fajr to Fajr, so Isha, Witr and Qiyam prayed after midnight count for the evening before.
struct SunnahDay {
    let now: Date
    /// The schedule of the calendar day `now` falls in.
    let schedule: DaySchedule

    /// The calendar day of the most recent Fajr where the prayers are, written as that date on this
    /// device, so the log, the weekdays and the Hijri month all read it the same way.
    var day: Date {
        var there = Calendar(identifier: .gregorian)
        there.timeZone = schedule.zone
        var here = Calendar(identifier: .gregorian)
        here.timeZone = .current
        let date = there.dateComponents([.year, .month, .day], from: schedule.day)
        let start = here.date(from: date).map(here.startOfDay) ?? schedule.day
        return now < schedule[.fajr] ? here.date(byAdding: .day, value: -1, to: start)! : start
    }

    static func isRamadan(_ day: Date) -> Bool { Ramadan.contains(day) }

    /// Taraweeh only in Ramadan; Qiyam is always offered, as an extra.
    static func items(on day: Date) -> [SunnahItem] {
        let ramadan = isRamadan(day)
        return SunnahItem.dayOrder.filter { $0 != .taraweeh || ramadan }
    }

    func hasStarted(_ item: SunnahItem) -> Bool {
        // Before today's Fajr we are still in yesterday's prayer day: everything but Qiyam
        // (the last third of this same night) has already begun.
        if now < schedule[.fajr] {
            return item != .qiyam || (schedule.time(.lastThird) ?? .distantPast) <= now
        }
        let start: Date? = switch item {
        case .fajrBefore: schedule[.fajr]
        case .duha: schedule[.sunrise]
        case .dhuhrBefore, .dhuhrAfter: schedule[.dhuhr]
        case .maghribAfter: schedule[.maghrib]
        case .ishaAfter, .witr, .taraweeh: schedule[.isha]
        case .qiyam: schedule.lastThird
        }
        return start.map { $0 <= now } ?? true
    }
}

/// The sunnah prayers ticked off, per prayer day. Stays on this Mac; about two months are kept.
struct SunnahLog {
    private(set) var days: [String: Set<SunnahItem>] = [:]
    private static let keep = 60

    init(from defaults: UserDefaults) {
        guard let data = defaults.data(forKey: HaloShared.logKey),
              let raw = try? JSONDecoder().decode([String: [String]].self, from: data) else { return }
        days = raw.mapValues { Set($0.compactMap(SunnahItem.init(rawValue:))) }
    }

    static func key(_ day: Date) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: day)
    }

    func done(on day: Date) -> Set<SunnahItem> { days[Self.key(day)] ?? [] }

    mutating func toggle(_ item: SunnahItem, day key: String) {
        var set = days[key] ?? []
        if set.contains(item) { set.remove(item) } else { set.insert(item) }
        days[key] = set.isEmpty ? nil : set
    }

    func save(to defaults: UserDefaults) {
        let cutoff = Self.key(Calendar.current.date(byAdding: .day, value: -Self.keep, to: Date())!)
        let raw = days.filter { $0.key >= cutoff }.mapValues { $0.map(\.rawValue).sorted() }
        if let data = try? JSONEncoder().encode(raw) { defaults.set(data, forKey: HaloShared.logKey) }
    }
}
