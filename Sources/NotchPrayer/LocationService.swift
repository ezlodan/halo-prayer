import CoreLocation

/// Thin wrapper around CLLocationManager that asks once and reports a single fix.
final class LocationService: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var retries = 0
    var onUpdate: ((CLLocation) -> Void)?
    var onDenied: (() -> Void)?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    func request() {
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorized, .authorizedWhenInUse:
            retries = 0
            manager.requestLocation()
        default:
            onDenied?()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorized, .authorizedWhenInUse:
            manager.requestLocation()
        case .denied, .restricted:
            onDenied?()
        default:
            break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        onUpdate?(loc)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Often no network yet at login: try again a few times, keeping the last saved place meanwhile.
        guard retries < 4 else { return }
        retries += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { manager.requestLocation() }
    }
}
