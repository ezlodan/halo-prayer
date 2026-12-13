import Adhan
import CoreLocation
import Foundation
import WidgetKit

/// Owns the place, the calculation settings and today's schedule, ticks once a second, and
/// shares the settings with the widgets through the App Group.
@MainActor
final class PhoneStore: NSObject, ObservableObject, CLLocationManagerDelegate {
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
    @Published var waterfront: Bool {
        didSet { defaults.set(waterfront, forKey: Keys.waterfront); share() }
    }

    private(set) var isManualLocation: Bool
    private var latitude: Double
    private var longitude: Double
    private var countryCode: String?

    /// The App Group, so the widgets see the same place; plain defaults in builds without one.
    let defaults = HaloShared.defaults ?? .standard
    private let manager = CLLocationManager()
    private var timer: Timer?

    private enum Keys {
        static let method = "method", madhab = "madhab", lat = "lat", lon = "lon", waterfront = "waterfront"
        static let place = "place", country = "country", manual = "manualLocation"
    }

    override init() {
        let defaults = HaloShared.defaults ?? .standard
        method = MethodChoice(rawValue: defaults.string(forKey: Keys.method) ?? "") ?? .auto
        madhab = Madhab(rawValue: defaults.integer(forKey: Keys.madhab)) ?? .shafi
        waterfront = defaults.bool(forKey: Keys.waterfront)
        hasLocation = defaults.object(forKey: Keys.lat) != nil
        latitude = defaults.double(forKey: Keys.lat)
        longitude = defaults.double(forKey: Keys.lon)
        placeName = defaults.string(forKey: Keys.place) ?? "Locating…"
        countryCode = defaults.string(forKey: Keys.country)
        isManualLocation = defaults.bool(forKey: Keys.manual)
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    // MARK: Lifecycle

    func start() {
        recompute()
        if !isManualLocation { requestLocation() }
        guard timer == nil else { return }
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
        if let today, !Calendar.current.isDate(today.day, inSameDayAs: current) { recompute() }
        for schedule in [today, tomorrow].compactMap({ $0 }) {
            for kind in PrayerKind.prayers where previous < schedule[kind] && schedule[kind] <= current {
                arrival = kind
                Haptics.arrival()
                DispatchQueue.main.asyncAfter(deadline: .now() + 9) { [weak self] in
                    if self?.arrival == kind { self?.arrival = nil }
                }
            }
        }
    }

    // MARK: Location

    func useCurrentLocation() {
        isManualLocation = false
        defaults.set(false, forKey: Keys.manual)
        locationDenied = false
        requestLocation()
    }

    private func requestLocation() {
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse: manager.requestLocation()
        default: locationDenied = true
        }
    }

    func setCity(_ query: String, completion: @escaping (Bool) -> Void) {
        CLGeocoder().geocodeAddressString(query) { [weak self] marks, _ in
            Task { @MainActor in
                guard let self, let mark = marks?.first, let loc = mark.location else { completion(false); return }
                self.isManualLocation = true
                self.defaults.set(true, forKey: Keys.manual)
                self.apply(coordinate: loc.coordinate, name: mark.locality ?? mark.name ?? query, country: mark.isoCountryCode)
                completion(true)
            }
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            switch status {
            case .authorizedAlways, .authorizedWhenInUse: self.manager.requestLocation()
            case .denied, .restricted: self.locationDenied = true
            default: break
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        Task { @MainActor in self.didLocate(loc) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    private func didLocate(_ loc: CLLocation) {
        guard !isManualLocation else { return }
        apply(coordinate: loc.coordinate, name: placeName == "Locating…" ? "Current location" : placeName, country: countryCode)
        CLGeocoder().reverseGeocodeLocation(loc) { [weak self] marks, _ in
            Task { @MainActor in
                guard let self, let mark = marks?.first else { return }
                self.apply(coordinate: loc.coordinate, name: mark.locality ?? mark.administrativeArea ?? "Current location",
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
        locationDenied = false
        defaults.set(latitude, forKey: Keys.lat)
        defaults.set(longitude, forKey: Keys.lon)
        defaults.set(name, forKey: Keys.place)
        defaults.set(country, forKey: Keys.country)
        recompute()
    }

    // MARK: Schedule

    var resolvedMethod: CalculationMethod { method.adhan ?? MethodChoice.recommended(forCountry: countryCode) }

    private func recompute() {
        guard hasLocation else { today = nil; tomorrow = nil; return }
        let coords = Coordinates(latitude: latitude, longitude: longitude)
        var params = resolvedMethod.params
        params.madhab = madhab
        params.highLatitudeRule = HighLatitudeRule.recommended(for: coords)
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        today = DaySchedule(day: start, coordinates: coords, params: params)
        tomorrow = DaySchedule(day: cal.date(byAdding: .day, value: 1, to: start)!, coordinates: coords, params: params)
        share()
    }

    /// Hands the place and settings to the widgets, which work out their own times.
    private func share() {
        guard hasLocation else { return }
        HaloSettings(latitude: latitude, longitude: longitude, place: placeName, country: countryCode,
                     method: method.rawValue, madhab: madhab.rawValue, waterfront: waterfront).save(to: defaults)
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: Derived

    struct Upcoming { let kind: PrayerKind; let time: Date }

    var nextPrayer: Upcoming? {
        guard let today else { return nil }
        for k in PrayerKind.prayers where today[k] > now { return Upcoming(kind: k, time: today[k]) }
        return tomorrow.map { Upcoming(kind: .fajr, time: $0[.fajr]) }
    }

    var currentWindow: PrayerKind? { today?.window(at: now).kind }

    var city: City? { hasLocation ? City.near(latitude: latitude, longitude: longitude) : nil }

    var palette: Palette { today.map { Palette.at(now, schedule: $0) } ?? .isha }

    /// The sunnah prayer day `now` falls in.
    var sunnahDay: SunnahDay? { today.map { SunnahDay(now: now, schedule: $0) } }

    func countdown(to date: Date) -> String {
        let s = max(0, Int(date.timeIntervalSince(now)))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        if h > 0 { return "\(h)h \(String(format: "%02d", m))m" }
        if m > 0 { return "\(m)m \(String(format: "%02d", sec))s" }
        return "\(sec)s"
    }

    static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = DateFormatter.dateFormat(fromTemplate: "jmm", options: 0, locale: .current)
        return f
    }()

    func time(_ d: Date) -> String { Self.timeFormatter.string(from: d) }

    var hijriLabel: String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .islamicUmmAlQura)
        f.locale = Locale(identifier: "en")
        f.setLocalizedDateFormatFromTemplate("d MMMM y")
        return f.string(from: now)
    }

    var gregorianLabel: String {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("EEEE d MMMM")
        return f.string(from: now)
    }
}
