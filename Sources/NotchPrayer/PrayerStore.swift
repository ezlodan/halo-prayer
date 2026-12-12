import Foundation
import CoreLocation
import Adhan

struct SavedPlace: Codable, Equatable, Identifiable {
    let name: String
    let latitude: Double
    let longitude: Double
    let country: String?
    var id: String { name }
}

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
    /// Cities picked by hand, most recent first.
    @Published private(set) var recentPlaces: [SavedPlace] = []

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
        static let place = "place", country = "country", manual = "manualLocation", recents = "recentPlaces"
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
        if let data = defaults.data(forKey: Keys.recents),
           let list = try? JSONDecoder().decode([SavedPlace].self, from: data) {
            recentPlaces = list
        }
    }

    // MARK: Lifecycle

    func start(requestLocation: Bool = true) {
        recompute()
        location.onUpdate = { [weak self] loc in
            Task { @MainActor in self?.didLocate(loc) }
        }
        location.onDenied = { [weak self] in
            Task { @MainActor in self?.locationDenied = true }
        }
        if requestLocation && !isManualLocation { location.request() }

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
                let name = mark.locality ?? mark.name ?? query
                self.apply(coordinate: loc.coordinate, name: name, country: mark.isoCountryCode)
                self.remember(SavedPlace(name: name, latitude: loc.coordinate.latitude,
                                         longitude: loc.coordinate.longitude, country: mark.isoCountryCode))
                completion(true)
            }
        }
    }

    func select(_ place: SavedPlace) {
        isManualLocation = true
        defaults.set(true, forKey: Keys.manual)
        apply(coordinate: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude),
              name: place.name, country: place.country)
        remember(place)
    }

    private func remember(_ place: SavedPlace) {
        var list = recentPlaces.filter { $0.name != place.name }
        list.insert(place, at: 0)
        recentPlaces = Array(list.prefix(5))
        if let data = try? JSONEncoder().encode(recentPlaces) { defaults.set(data, forKey: Keys.recents) }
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

    /// The well-known city we're in, if any (for the skyline).
    var city: City? { hasLocation ? City.near(latitude: latitude, longitude: longitude) : nil }

    /// Colours for any moment. Each prayer holds its own palette for most of its window and
    /// only blends into the next one in the half hour or so before it begins.
    func palette(at t: Date) -> Palette {
        guard let d = today else { return .isha }
        return Self.palette(at: t, schedule: d)
    }

    /// The same colours for any schedule (the welcome intro uses it before a location is set).
    nonisolated static func palette(at t: Date, schedule d: DaySchedule) -> Palette {
        let noon = d[.dhuhr]
        var keyed: [(Date, Palette)] = [
            (d[.fajr], Palette.fajr), (d[.sunrise], Palette.sunrise),
            (d[.sunrise].addingTimeInterval(50 * 60), Palette.morning),
            (d[.dhuhr], Palette.dhuhr), (d[.asr], Palette.asr), (d[.maghrib], Palette.maghrib),
            (d[.isha], Palette.isha),
        ]
        if let lt = d.time(.lastThird) { keyed.append((lt, Palette.deepNight)) }
        var keys = keyed.map { (SunPath.fraction($0.0, noon: noon), $0.1) }
        keys.sort { $0.0 < $1.0 }

        let f = SunPath.fraction(t, noon: noon)
        let n = keys.count
        let after = keys.firstIndex { $0.0 > f } ?? 0
        let a = keys[(after - 1 + n) % n], b = keys[after]
        var span = b.0 - a.0; if span <= 0 { span += 1 }
        var pos = f - a.0; if pos < 0 { pos += 1 }
        let blend = min(0.028, span * 0.6)          // ≈ 40 minutes at most
        guard pos > span - blend else { return a.1 }
        let x = min(1, max(0, (pos - (span - blend)) / blend))
        return a.1.mix(b.1, x * x * (3 - 2 * x))
    }

    /// Progress (0…1) through the prayer window containing `t`.
    func window(at t: Date) -> (kind: PrayerKind, start: Date, end: Date, progress: Double)? {
        guard let d = today else { return nil }
        let w = d.window(at: t)
        let p = t.timeIntervalSince(w.start) / max(1, w.end.timeIntervalSince(w.start))
        return (w.kind, w.start, w.end, min(1, max(0, p)))
    }

    func countdownLong(to date: Date) -> String {
        let s = max(0, Int(date.timeIntervalSince(now)))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        if h > 0 { return "\(h) hr, \(m) min left" }
        if m > 0 { return "\(m) min, \(sec) sec left" }
        return "\(sec) sec left"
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

    /// Compact time without AM/PM, for the cards.
    nonisolated(unsafe) static let shortFormatter: DateFormatter = {
        let f = DateFormatter()
        let uses12h = (DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current) ?? "").contains("a")
        f.dateFormat = uses12h ? "h:mm" : "HH:mm"
        return f
    }()

    func shortTimeString(_ d: Date) -> String { Self.shortFormatter.string(from: d) }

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

// MARK: - Moon

enum MoonPhase {
    /// 0 = new, 0.5 = full, from a reference new moon and the mean synodic month.
    static func fraction(at date: Date) -> Double {
        let reference = Date(timeIntervalSince1970: 947_182_440) // 2000-01-06 18:14 UTC
        let synodic = 29.530588853 * 86_400
        let f = date.timeIntervalSince(reference) / synodic
        return f - floor(f)
    }
}
