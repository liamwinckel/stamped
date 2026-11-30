import Foundation
import CoreLocation

struct LocationError: Error { let message: String }

extension Error {
    /// Short text the page can show or test (it looks for "denied").
    var message: String { (self as? LocationError)?.message ?? localizedDescription }
}

/// A location fix with the real town and country name from Apple's geocoder.
struct PlaceFix {
    let location: CLLocation
    let place: String?
    let countryCode: String?
    let country: String?
    let region: String?

    var dictionary: [String: Any] {
        var out: [String: Any] = [
            "lat": location.coordinate.latitude,
            "lon": location.coordinate.longitude,
            "acc": location.horizontalAccuracy
        ]
        if let place { out["place"] = place }
        if let countryCode { out["cc"] = countryCode }
        if let country { out["country"] = country }
        if let region { out["region"] = region }
        return out
    }
}

final class LocationProvider: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private let geocoder = CLGeocoder()
    private var waiting: [(Result<CLLocation, Error>) -> Void] = []

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    /// Gets a fix and names the place. With `prompt` false it never shows the
    /// permission dialog, so background checks stay silent until you opt in.
    func request(prompt: Bool, _ completion: @escaping (Result<PlaceFix, Error>) -> Void) {
        let status = manager.authorizationStatus
        if status == .denied || status == .restricted {
            completion(.failure(LocationError(message: "Location permission denied"))); return
        }
        if status == .notDetermined && !prompt {
            completion(.failure(LocationError(message: "Location not enabled yet"))); return
        }
        waiting.append { [weak self] result in
            switch result {
            case .failure(let error): completion(.failure(error))
            case .success(let location): self?.name(location, completion)
            }
        }
        if status == .notDetermined { manager.requestWhenInUseAuthorization() } else { manager.requestLocation() }
    }

    private func name(_ location: CLLocation, _ completion: @escaping (Result<PlaceFix, Error>) -> Void) {
        geocoder.reverseGeocodeLocation(location) { placemarks, _ in
            let mark = placemarks?.first
            let place = mark?.locality ?? mark?.subAdministrativeArea ?? mark?.areasOfInterest?.first ?? mark?.name
            completion(.success(PlaceFix(location: location, place: place, countryCode: mark?.isoCountryCode,
                                         country: mark?.country, region: mark?.administrativeArea)))
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard !waiting.isEmpty else { return }
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways: manager.requestLocation()
        case .denied, .restricted: finish(.failure(LocationError(message: "Location permission denied")))
        default: break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if let last = locations.last { finish(.success(last)) }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        finish(.failure(LocationError(message: "Location unavailable")))
    }

    private func finish(_ result: Result<CLLocation, Error>) {
        let callbacks = waiting
        waiting.removeAll()
        callbacks.forEach { $0(result) }
    }
}
