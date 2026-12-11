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
    let day: Date
    let times: [PrayerKind: Date]
    /// Start of the last third of the night that follows this day.
    let lastThird: Date?
    /// Islamic midnight (half way from Maghrib to Fajr) of the night that follows this day.
    let midnight: Date?

    subscript(kind: PrayerKind) -> Date { times[kind]! }

    init?(day: Date, coordinates: Coordinates, params: CalculationParameters) {
        let cal = Calendar(identifier: .gregorian)
        let comps = cal.dateComponents([.year, .month, .day], from: day)
        guard let p = PrayerTimes(coordinates: coordinates, date: comps, calculationParameters: params) else { return nil }
        self.day = day
        self.times = [
            .fajr: p.fajr, .sunrise: p.sunrise, .dhuhr: p.dhuhr,
            .asr: p.asr, .maghrib: p.maghrib, .isha: p.isha,
        ]
        let sunnah = SunnahTimes(from: p)
        self.lastThird = sunnah?.lastThirdOfTheNight
        self.midnight = sunnah?.middleOfTheNight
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
    func window(at t: Date) -> (kind: PrayerKind, start: Date, end: Date) {
        let order = PrayerKind.allCases
        if t < self[.fajr] {
            return (.isha, self[.isha].addingTimeInterval(-86_400), self[.fajr])
        }
        for (i, k) in order.enumerated().reversed() where self[k] <= t {
            let end = i + 1 < order.count ? self[order[i + 1]] : self[.fajr].addingTimeInterval(86_400)
            return (k, self[k], end)
        }
        return (.isha, self[.isha], self[.fajr].addingTimeInterval(86_400))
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
