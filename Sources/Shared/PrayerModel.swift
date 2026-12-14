import Foundation
import Adhan

/// The six daily events we draw. Sunrise is not a prayer, but it marks the end of Fajr.
enum PrayerKind: String, CaseIterable, Identifiable {
    case fajr, sunrise, dhuhr, asr, maghrib, isha

    var id: String { rawValue }

    static let prayers: [PrayerKind] = [.fajr, .dhuhr, .asr, .maghrib, .isha]

    var isPrayer: Bool { self != .sunrise }

    var title: String {
        switch self {
        case .fajr: "Fajr"
        case .sunrise: "Sunrise"
        case .dhuhr: "Dhuhr"
        case .asr: "Asr"
        case .maghrib: "Maghrib"
        case .isha: "Isha"
        }
    }

    /// Name of the time window that starts here. After sunrise it is the time of Duha.
    var windowTitle: String { self == .sunrise ? "Duha" : title }

    var symbol: String {
        switch self {
        case .fajr: "sun.haze.fill"
        case .sunrise: "sunrise.fill"
        case .dhuhr: "sun.max.fill"
        case .asr: "sun.min.fill"
        case .maghrib: "sunset.fill"
        case .isha: "moon.stars.fill"
        }
    }
}

struct DaySchedule: Equatable {
    /// Midnight that starts the day, in the place's time zone.
    let day: Date
    let zone: TimeZone
    let times: [PrayerKind: Date]
    /// Start of the last third of the night that follows this day.
    let lastThird: Date?
    /// Islamic midnight (half way from Maghrib to Fajr) of the night that follows this day.
    let midnight: Date?
    /// The night before this day, and the Fajr that ends the night after it.
    let lastIsha: Date
    let lastMidnight: Date?
    let nextFajr: Date

    subscript(kind: PrayerKind) -> Date { times[kind]! }

    init?(day: Date, coordinates: Coordinates, params: CalculationParameters, zone: TimeZone = .current) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        let comps = cal.dateComponents([.year, .month, .day], from: day)
        guard let p = PrayerTimes(coordinates: coordinates, date: comps, calculationParameters: params) else { return nil }
        self.day = day
        self.zone = zone
        self.times = [
            .fajr: p.fajr, .sunrise: p.sunrise, .dhuhr: p.dhuhr,
            .asr: p.asr, .maghrib: p.maghrib, .isha: p.isha,
        ]
        let sunnah = SunnahTimes(from: p)
        self.lastThird = sunnah?.lastThirdOfTheNight
        self.midnight = sunnah?.middleOfTheNight

        func times(_ offset: Int) -> PrayerTimes? {
            cal.date(byAdding: .day, value: offset, to: day).flatMap {
                PrayerTimes(coordinates: coordinates, date: cal.dateComponents([.year, .month, .day], from: $0),
                            calculationParameters: params)
            }
        }
        let before = times(-1)
        lastIsha = before?.isha ?? p.isha.addingTimeInterval(-86_400)
        lastMidnight = before.flatMap(SunnahTimes.init)?.middleOfTheNight
        nextFajr = times(1)?.fajr ?? p.fajr.addingTimeInterval(86_400)
    }

    /// Time of a marker on the sun path. The last third shown is the one before this day's Fajr.
    func time(_ m: Marker) -> Date? {
        switch m {
        case .lastThird: lastThird.map { $0.addingTimeInterval(-86_400) }
        case .midnight: midnight
        case .prayer(let k): self[k]
        }
    }

    /// The prayer window containing `t` (Sunrise counts as its own window, like Fajr's end).
    /// Isha ends at Islamic midnight; from then until Fajr no prayer is open, only awaited.
    func window(at t: Date) -> PrayerWindow {
        if t < self[.fajr] { return night(at: t, isha: lastIsha, midnight: lastMidnight, fajr: self[.fajr]) }
        let order = PrayerKind.allCases
        for (i, k) in order.enumerated().dropLast().reversed() where self[k] <= t && t < self[order[i + 1]] {
            return PrayerWindow(kind: k, start: self[k], end: self[order[i + 1]])
        }
        return night(at: t, isha: self[.isha], midnight: midnight, fajr: nextFajr)
    }

    private func night(at t: Date, isha: Date, midnight: Date?, fajr: Date) -> PrayerWindow {
        // Far north in summer Isha can come after midnight; then it simply runs to Fajr.
        guard let midnight, midnight > isha else { return PrayerWindow(kind: .isha, start: isha, end: fajr) }
        return t < midnight ? PrayerWindow(kind: .isha, start: isha, end: midnight)
            : PrayerWindow(kind: .fajr, start: midnight, end: fajr, isWaiting: true)
    }
}

struct PrayerWindow: Equatable {
    let kind: PrayerKind
    let start: Date
    let end: Date
    /// Between midnight and Fajr: `kind` is Fajr, which hasn't begun.
    var isWaiting = false

    var title: String { isWaiting ? kind.title : kind.windowTitle }

    func progress(at t: Date) -> Double {
        min(1, max(0, t.timeIntervalSince(start) / max(1, end.timeIntervalSince(start))))
    }
}

/// Points the scrubbing sun can snap to.
enum Marker: Hashable {
    case lastThird
    case midnight
    case prayer(PrayerKind)

    /// The seven cards: last third, Fajr, Sunrise, Dhuhr, Asr, Maghrib, Isha.
    static let cards: [Marker] = [.lastThird] + PrayerKind.allCases.map { .prayer($0) }
    /// Everything the sun snaps to, including midnight.
    static let all: [Marker] = cards + [.midnight]

    var title: String {
        switch self {
        case .lastThird: "Last third of the night"
        case .midnight: "Midnight"
        case .prayer(let k): k.title
        }
    }
}

/// Calculation method choice. `.auto` picks the authority most used in the user's country.
enum MethodChoice: String, CaseIterable, Identifiable {
    case auto
    case muslimWorldLeague, northAmerica, ummAlQura, egyptian, karachi,
         dubai, kuwait, qatar, singapore, turkey, tehran, moonsightingCommittee

    var id: String { rawValue }

    var adhan: CalculationMethod? {
        switch self {
        case .auto: nil
        case .muslimWorldLeague: .muslimWorldLeague
        case .northAmerica: .northAmerica
        case .ummAlQura: .ummAlQura
        case .egyptian: .egyptian
        case .karachi: .karachi
        case .dubai: .dubai
        case .kuwait: .kuwait
        case .qatar: .qatar
        case .singapore: .singapore
        case .turkey: .turkey
        case .tehran: .tehran
        case .moonsightingCommittee: .moonsightingCommittee
        }
    }

    var label: String {
        switch self {
        case .auto: "Automatic (by region)"
        case .muslimWorldLeague: "Muslim World League"
        case .northAmerica: "ISNA (North America)"
        case .ummAlQura: "Umm al-Qura (Makkah)"
        case .egyptian: "Egyptian General Authority"
        case .karachi: "University of Islamic Sciences, Karachi"
        case .dubai: "Dubai"
        case .kuwait: "Kuwait"
        case .qatar: "Qatar"
        case .singapore: "Singapore / MUIS"
        case .turkey: "Diyanet (Turkey)"
        case .tehran: "Institute of Geophysics, Tehran"
        case .moonsightingCommittee: "Moonsighting Committee"
        }
    }

    static func shortLabel(_ m: CalculationMethod) -> String {
        switch m {
        case .muslimWorldLeague: "MWL"
        case .northAmerica: "ISNA"
        case .ummAlQura: "Umm al-Qura"
        case .egyptian: "Egyptian"
        case .karachi: "Karachi"
        case .dubai: "Dubai"
        case .kuwait: "Kuwait"
        case .qatar: "Qatar"
        case .singapore: "MUIS"
        case .turkey: "Diyanet"
        case .tehran: "Tehran"
        case .moonsightingCommittee: "Moonsighting"
        default: "Custom"
        }
    }

    /// The regional authority most commonly followed, falling back to Muslim World League.
    static func recommended(forCountry code: String?) -> CalculationMethod {
        switch code?.uppercased() {
        case "US", "CA": .northAmerica
        case "SA", "YE", "BH", "OM": .ummAlQura
        case "EG", "SY", "IQ", "LB", "JO", "PS", "LY", "SD", "DZ", "MA", "TN": .egyptian
        case "PK", "IN", "BD", "AF", "NP", "LK": .karachi
        case "AE": .dubai
        case "KW": .kuwait
        case "QA": .qatar
        case "SG", "MY", "ID", "BN": .singapore
        case "TR": .turkey
        case "IR": .tehran
        case "GB", "IE": .moonsightingCommittee
        default: .muslimWorldLeague
        }
    }
}
