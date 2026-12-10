import Foundation
import CoreLocation
import Adhan

/// Owns location, settings and today's schedule, and ticks once a second.
@MainActor
final class PrayerStore: ObservableObject {
    @Published private(set) var now = Date()
    @Published private(set) var today: DaySchedule?
    @Published private(set) var tomorrow: DaySchedule?
    @Published private(set) var placeName: String
    @Published private(set) var hasLocation: Bool
    @Published private(set) var locationDenied = false
    /// Set for a few seconds when a prayer time arrives.
    @Published private(set) var arrival: PrayerKind?

    @Published var method: MethodChoice {
        didSet { defaults.set(method.rawValue, forKey: Keys.method); recompute() }
    }
    @Published var madhab: Madhab {
        didSet { defaults.set(madhab.rawValue, forKey: Keys.madhab); recompute() }
    }

    private(set) var isManualLocation: Bool
    private var latitude: Double
    private var longitude: Double
    private var countryCode: String?

    private let location = LocationService()
    private let defaults = UserDefaults.standard
    private var timer: Timer?
    private var arrivalWork: DispatchWorkItem?

    private enum Keys {
        static let method = "method", madhab = "madhab", lat = "lat", lon = "lon"
        static let place = "place", country = "country", manual = "manualLocation"
    }

    init() {
        method = MethodChoice(rawValue: defaults.string(forKey: Keys.method) ?? "") ?? .auto
        madhab = Madhab(rawValue: defaults.integer(forKey: Keys.madhab)) ?? .shafi
        hasLocation = defaults.object(forKey: Keys.lat) != nil
        latitude = defaults.double(forKey: Keys.lat)
        longitude = defaults.double(forKey: Keys.lon)
        placeName = defaults.string(forKey: Keys.place) ?? "Locating…"
        countryCode = defaults.string(forKey: Keys.country)
        isManualLocation = defaults.bool(forKey: Keys.manual)
    }

    // MARK: Lifecycle

    func start() {
        recompute()
        location.onUpdate = { [weak self] loc in
            Task { @MainActor in self?.didLocate(loc) }
        }
        location.onDenied = { [weak self] in
            Task { @MainActor in self?.locationDenied = true }
        }
        if !isManualLocation { location.request() }

        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        let previous = now
        let current = Date()
        now = current

        if let today, !Calendar.current.isDate(today.day, inSameDayAs: current) {
            recompute()
        }
        // Detect a prayer time being crossed.
        for schedule in [today, tomorrow].compactMap({ $0 }) {
            for kind in PrayerKind.prayers {
                let t = schedule[kind]
                if previous < t && t <= current { announce(kind) }
            }
        }
    }

    private func announce(_ kind: PrayerKind) {
        arrivalWork?.cancel()
        arrival = kind
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.arrival = nil } }
        arrivalWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 9, execute: work)
    }

    /// Lets the menu preview the arrival animation.
    func previewArrival() { announce(nextPrayer?.kind ?? .maghrib) }

    // MARK: Location

    func useCurrentLocation() {
        isManualLocation = false
        defaults.set(false, forKey: Keys.manual)
        locationDenied = false
        location.request()
    }

    func setCity(_ query: String, completion: @escaping (Bool) -> Void) {
        CLGeocoder().geocodeAddressString(query) { [weak self] marks, _ in
            Task { @MainActor in
                guard let self, let mark = marks?.first, let loc = mark.location else { completion(false); return }
                self.isManualLocation = true
                self.defaults.set(true, forKey: Keys.manual)
                self.apply(coordinate: loc.coordinate,
                           name: mark.locality ?? mark.name ?? query,
                           country: mark.isoCountryCode)
                completion(true)
            }
        }
    }

    private func didLocate(_ loc: CLLocation) {
        guard !isManualLocation else { return }
        apply(coordinate: loc.coordinate, name: placeName == "Locating…" ? "Current location" : placeName, country: countryCode)
        CLGeocoder().reverseGeocodeLocation(loc) { [weak self] marks, _ in
            Task { @MainActor in
                guard let self, let mark = marks?.first else { return }
                self.apply(coordinate: loc.coordinate,
                           name: mark.locality ?? mark.administrativeArea ?? "Current location",
                           country: mark.isoCountryCode)
            }
        }
    }

    private func apply(coordinate: CLLocationCoordinate2D, name: String, country: String?) {
        latitude = coordinate.latitude
        longitude = coordinate.longitude
        placeName = name
        countryCode = country
        hasLocation = true
        defaults.set(latitude, forKey: Keys.lat)
        defaults.set(longitude, forKey: Keys.lon)
        defaults.set(name, forKey: Keys.place)
        defaults.set(country, forKey: Keys.country)
        recompute()
    }

    // MARK: Schedule

    /// The authority most used where the user is.
    var regionalMethod: CalculationMethod { MethodChoice.recommended(forCountry: countryCode) }

    var resolvedMethod: CalculationMethod { method.adhan ?? regionalMethod }

    private func recompute() {
        guard hasLocation else { today = nil; tomorrow = nil; return }
        let coords = Coordinates(latitude: latitude, longitude: longitude)
        var params = resolvedMethod.params
        params.madhab = madhab
        params.highLatitudeRule = HighLatitudeRule.recommended(for: coords)

        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        let next = cal.date(byAdding: .day, value: 1, to: start)!
        today = DaySchedule(day: start, coordinates: coords, params: params)
        tomorrow = DaySchedule(day: next, coordinates: coords, params: params)
    }

    // MARK: Derived state

    struct Upcoming { let kind: PrayerKind; let time: Date }

    var nextPrayer: Upcoming? {
        guard let today else { return nil }
        for k in PrayerKind.prayers where today[k] > now { return Upcoming(kind: k, time: today[k]) }
        if let tomorrow { return Upcoming(kind: .fajr, time: tomorrow[.fajr]) }
        return nil
    }

    var currentPrayer: PrayerKind? {
        guard let today else { return nil }
        return PrayerKind.prayers.last { today[$0] <= now } ?? .isha
    }

    var phase: SkyPhase {
        guard let d = today else { return .night }
        switch now {
        case ..<d[.fajr]: return .night
        case ..<d[.sunrise]: return .fajr
        case ..<d[.dhuhr]: return .morning
        case ..<d[.asr]: return .dhuhr
        case ..<d[.maghrib]: return .asr
        case ..<d[.isha]: return .maghrib
        default: return .night
        }
    }

    /// True in the last ten minutes before a prayer.
    var isApproaching: Bool {
        guard let n = nextPrayer else { return false }
        return n.time.timeIntervalSince(now) <= 600
    }

    func countdown(to date: Date, compact: Bool) -> String {
        let s = max(0, Int(date.timeIntervalSince(now)))
        let h = s / 3600, m = (s % 3600) / 60
        if s < 60 { return compact ? "\(s)s" : "\(s) sec" }
        if h == 0 { return compact ? "\(m)m" : "\(m) min" }
        return String(format: "%dh %02dm", h, m)
    }

    nonisolated(unsafe) static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = DateFormatter.dateFormat(fromTemplate: "jmm", options: 0, locale: .current)
        return f
    }()

    func timeString(_ d: Date) -> String { Self.timeFormatter.string(from: d) }

    var gregorianLabel: String {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("EEE d")
        return f.string(from: now).uppercased()
    }

    var hijriLabel: String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .islamicUmmAlQura)
        f.locale = Locale(identifier: "en")
        f.setLocalizedDateFormatFromTemplate("d MMMM")
        return f.string(from: now)
    }
}
