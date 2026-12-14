import Adhan
import CoreLocation
import SwiftUI
import WidgetKit

/// The island's closed style, as the Mac's Style › Closed Notch. Rings stands where the Mac has Tiny.
enum IslandStyle: String, CaseIterable, Identifiable, Codable {
    case detailed, minimal, rings
    var id: String { rawValue }
    var title: String {
        switch self {
        case .detailed: "Detailed"
        case .minimal: "Minimal"
        case .rings: "Rings"
        }
    }

    /// A stored or typed name; the Mac's "tiny" is Rings here.
    static func named(_ name: String) -> IslandStyle? { name == "tiny" ? .rings : IslandStyle(rawValue: name) }
}

/// Owns the place, the calculation settings and today's schedule, ticks once a second, pulses
/// when a window turns, and shares the settings with the widgets through the App Group.
@MainActor
final class PhoneStore: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var now = Date()
    @Published private(set) var today: DaySchedule?
    @Published private(set) var tomorrow: DaySchedule?
    @Published private(set) var placeName: String
    @Published private(set) var hasLocation: Bool
    @Published private(set) var locationDenied = false
    /// Set for 9 s once a prayer has begun: "Asr has begun".
    @Published private(set) var arrival: PrayerKind?
    /// The light swelling as a window turns: up in `slow`, down over `fade`.
    @Published private(set) var pulse = 0.0

    @Published var method: MethodChoice {
        didSet { defaults.set(method.rawValue, forKey: Keys.method); recompute() }
    }
    @Published var madhab: Madhab {
        didSet { defaults.set(madhab.rawValue, forKey: Keys.madhab); recompute() }
    }
    /// The skyline on the horizon, a `SkylineChoice`: where you are, unless you pick one.
    @Published var skyline: String = UserDefaults.standard.string(forKey: "skyline") ?? SkylineChoice.automatic {
        didSet { UserDefaults.standard.set(skyline, forKey: "skyline"); share() }
    }
    @Published var islandStyle: IslandStyle {
        didSet { defaults.set(islandStyle.rawValue, forKey: Keys.style); NextPrayerActivity.refresh(self) }
    }

    private(set) var isManualLocation: Bool
    private(set) var latitude: Double
    private(set) var longitude: Double
    private var countryCode: String?
    /// The place's own time zone: its prayers are told in its own time.
    private(set) var zone: TimeZone = .current

    /// The App Group, so the widgets see the same place; plain defaults in builds without one.
    let defaults = HaloShared.defaults ?? .standard
    private let manager = CLLocationManager()
    private var timer: Timer?
    private var arrivalWork: DispatchWorkItem?

    private enum Keys {
        static let method = "method", madhab = "madhab", lat = "lat", lon = "lon"
        static let zone = "timeZone"
        static let place = "place", country = "country", manual = "manualLocation", style = "islandStyle"
    }

    override init() {
        let defaults = HaloShared.defaults ?? .standard
        method = MethodChoice(rawValue: defaults.string(forKey: Keys.method) ?? "") ?? .auto
        madhab = Madhab(rawValue: defaults.integer(forKey: Keys.madhab)) ?? .shafi
        // Tiny is gone: whoever had it gets Minimal, the nearest to it.
        islandStyle = IslandStyle.named(defaults.string(forKey: Keys.style) ?? "") ?? .minimal
        hasLocation = defaults.object(forKey: Keys.lat) != nil
        latitude = defaults.double(forKey: Keys.lat)
        longitude = defaults.double(forKey: Keys.lon)
        placeName = defaults.string(forKey: Keys.place) ?? "Locating…"
        countryCode = defaults.string(forKey: Keys.country)
        isManualLocation = defaults.bool(forKey: Keys.manual)
        super.init()
        setZone(defaults.string(forKey: Keys.zone).flatMap(TimeZone.init(identifier:)))
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    // MARK: Lifecycle

    /// `-HaloHours 5` on launch runs the clock five hours ahead, for checking.
    private let ahead = UserDefaults.standard.double(forKey: "HaloHours") * 3600
    private var clock: Date { Date().addingTimeInterval(ahead) }

    func start() {
        now = clock
        recompute()
        if !isManualLocation { requestLocation() } else if defaults.string(forKey: Keys.zone) == nil { findZone() }
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        let previous = now
        let current = clock
        now = current
        if let today, !calendar.isDate(today.day, inSameDayAs: current) { recompute() }
        // A window turning: the light swells; a prayer beginning then says so for 9 s.
        guard let today else { return }
        let w = today.window(at: current)
        guard previous < w.start, w.start <= current else { return }
        let wait = swell()
        NextPrayerActivity.refresh(self)
        guard PrayerKind.prayers.contains(w.kind), !w.isWaiting else { return }
        announce(w.kind, after: wait)
    }

    private func announce(_ kind: PrayerKind, after wait: TimeInterval) {
        arrivalWork?.cancel()
        Haptics.arrive(after: wait)
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                withAnimation(Motion.standard) { self?.arrival = kind }
                let end = DispatchWorkItem { [weak self] in
                    MainActor.assumeIsolated { withAnimation(Motion.standard) { self?.arrival = nil } }
                }
                self?.arrivalWork = end
                DispatchQueue.main.asyncAfter(deadline: .now() + 9, execute: end)
            }
        }
        arrivalWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: work)
    }

    /// The light swells, then fades; returns how long that takes.
    @discardableResult
    func swell() -> TimeInterval {
        withAnimation(Motion.slow) { pulse = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + Motion.slowTime) { [weak self] in
            MainActor.assumeIsolated { withAnimation(Motion.fade) { self?.pulse = 0 } }
        }
        return Motion.slowTime + Motion.fadeTime
    }

    /// `-HaloArrival YES` on launch plays a prayer's arrival, for checking.
    func previewArrival() {
        announce(window(at: now)?.kind ?? .asr, after: swell())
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
                self.apply(coordinate: loc.coordinate, name: mark.locality ?? mark.name ?? query, country: mark.isoCountryCode,
                           zone: mark.timeZone)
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
        // Somewhere new: this phone's own time zone until the place's is known.
        let moved = !hasLocation || CLLocation(latitude: latitude, longitude: longitude).distance(from: loc) > 50_000
        apply(coordinate: loc.coordinate, name: placeName == "Locating…" ? "Current location" : placeName, country: countryCode,
              zone: moved ? nil : zone)
        CLGeocoder().reverseGeocodeLocation(loc) { [weak self] marks, _ in
            Task { @MainActor in
                guard let self, let mark = marks?.first else { return }
                self.apply(coordinate: loc.coordinate, name: mark.locality ?? mark.administrativeArea ?? "Current location",
                           country: mark.isoCountryCode, zone: mark.timeZone)
            }
        }
    }

    /// A city chosen before its time zone was kept: look it up once.
    private func findZone() {
        guard hasLocation else { return }
        CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: latitude, longitude: longitude)) { [weak self] marks, _ in
            Task { @MainActor in
                guard let self, self.isManualLocation, let zone = marks?.first?.timeZone else { return }
                self.setZone(zone)
                self.recompute()
            }
        }
    }

    private func setZone(_ z: TimeZone?) {
        zone = z ?? .current
        defaults.set(z?.identifier, forKey: Keys.zone)
        Self.timeFormatter.timeZone = zone
    }

    /// The calendar where the prayers are.
    var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = zone
        return c
    }

    /// The place keeps another time than this phone does right now.
    var isElsewhere: Bool { zone.secondsFromGMT(for: now) != TimeZone.current.secondsFromGMT(for: now) }

    private func apply(coordinate: CLLocationCoordinate2D, name: String, country: String?, zone: TimeZone?) {
        latitude = coordinate.latitude
        longitude = coordinate.longitude
        placeName = name
        countryCode = country
        setZone(zone)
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
        let cal = calendar
        let start = cal.startOfDay(for: clock)
        today = DaySchedule(day: start, coordinates: coords, params: params, zone: zone)
        tomorrow = DaySchedule(day: cal.date(byAdding: .day, value: 1, to: start)!, coordinates: coords, params: params, zone: zone)
        share()
    }

    /// Hands the place and settings to the widgets, which work out their own times.
    private func share() {
        guard hasLocation else { return }
        HaloSettings(latitude: latitude, longitude: longitude, place: placeName, country: countryCode,
                     method: method.rawValue, madhab: madhab.rawValue, waterfront: true, skyline: skyline,
                     timeZone: zone.identifier).save(to: defaults)
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: Derived

    struct Upcoming { let kind: PrayerKind; let time: Date }

    func window(at t: Date) -> PrayerWindow? { today?.window(at: t) }

    /// True in the last ten minutes of a window.
    var isApproaching: Bool {
        guard let w = window(at: now) else { return false }
        return w.end.timeIntervalSince(now) <= 600
    }

    var nextPrayer: Upcoming? {
        guard let today else { return nil }
        for k in PrayerKind.prayers where today[k] > now { return Upcoming(kind: k, time: today[k]) }
        return tomorrow.map { Upcoming(kind: .fajr, time: $0[.fajr]) }
    }

    func prayers(from a: Date, to b: Date) -> [Upcoming] {
        [today, tomorrow].compactMap { $0 }.flatMap { d in PrayerKind.prayers.map { Upcoming(kind: $0, time: d[$0]) } }
            .filter { $0.time > a && $0.time < b }
    }

    /// The city here, and the one drawn on the horizon.
    var city: City? { hasLocation ? City.near(latitude: latitude, longitude: longitude) : nil }
    var skylineCity: City? { SkylineChoice.city(skyline, here: city) }
    var skylineName: String { skyline == SkylineChoice.automatic ? "Automatic" : skylineCity?.name ?? "Default" }

    /// Colours for any moment of today.
    func palette(at t: Date) -> Palette { today.map { Palette.at(t, schedule: $0) } ?? .isha }

    /// The palette at the start of this minute: colour steps once a minute, each step faded.
    var steadyPalette: Palette {
        palette(at: Date(timeIntervalSinceReferenceDate: (now.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60))
    }

    /// The sunnah prayer day `now` falls in.
    var sunnahDay: SunnahDay? { today.map { SunnahDay(now: now, schedule: $0) } }

    func countdown(to date: Date) -> String { TimeSpan.text(date.timeIntervalSince(now)) }

    static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = DateFormatter.dateFormat(fromTemplate: "jmm", options: 0, locale: .current)
        return f
    }()

    /// A prayer's time, in the place's own time.
    func timeString(_ d: Date) -> String { Self.timeFormatter.string(from: d) }
    /// A niyyah's time: it's kept where you are, so in this phone's own time.
    func localTimeString(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }

    var hijriLabel: String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .islamicUmmAlQura)
        f.locale = Locale(identifier: "en")
        f.timeZone = zone
        f.setLocalizedDateFormatFromTemplate("d MMMM")
        return f.string(from: Ramadan.hijriDate(for: now))
    }
}
