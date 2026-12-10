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
    }
}

/// Time-of-day phase, which drives the colour palette.
enum SkyPhase: String {
    case night, fajr, morning, dhuhr, asr, maghrib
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
