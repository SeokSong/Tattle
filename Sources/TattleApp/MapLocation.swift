import CoreLocation
import Foundation
import WorldMap

/// where the map's start point stands, for Settings
enum MapLocationState: Equatable {
    /// the map is off, or location was not asked for yet
    case notAsked
    case asking
    /// the user's own area, rounded
    case on
    /// refused, or Location Services off: the default is used, without an error (owner, 2026-11-25)
    case refused
    /// macOS could not find a position this time
    case unavailable
    /// started as a bare program, not from Tattle.app: macOS never asks (Part 0)
    case notAnApp

    var settingsText: String {
        switch self {
        case .notAsked: "Your location is asked for when the map is on."
        case .asking: "Asking macOS for your location..."
        case .on: "Lines start from your area (rounded to about 10 km, kept in memory only)."
        case .refused: "Location is off for Tattle, so lines start from the default location (Colorado Springs). You can allow it in System Settings > Privacy & Security > Location Services."
        case .unavailable: "Your location could not be found, so lines start from the default location (Colorado Springs)."
        case .notAnApp: "Location needs Tattle started as an app (open Tattle.app), so lines start from the default location (Colorado Springs)."
        }
    }
}

/// one reading of the Mac's location for the map (Milestone 4, Part 5). asked only while the map is on, once per launch;
/// rounded to about 10 km as soon as it arrives; never written to disk or sent anywhere. a refusal is not an error
@MainActor
final class MapLocation: NSObject, @preconcurrency CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var asked = false
    /// called with the start point to use and the state for Settings
    var onChange: ((MapStart, MapLocationState) -> Void)?

    override init() {
        super.init()
        manager.delegate = self
        // a city-level fix is all the map needs, and it comes faster and uses less power
        manager.desiredAccuracy = kCLLocationAccuracyThreeKilometers
    }

    /// about 10 km: a tenth of a degree is 11 km north to south and about 8.5 km east to west in the US
    nonisolated static func rounded(_ coordinate: CLLocationCoordinate2D) -> GeoPoint {
        GeoPoint(latitude: (coordinate.latitude * 10).rounded() / 10, longitude: (coordinate.longitude * 10).rounded() / 10)
    }

    /// asks once per launch; later calls do nothing
    func request() {
        guard !asked else { return }
        asked = true
        guard Bundle.main.bundleIdentifier != nil else {
            onChange?(.fallback, .notAnApp)
            return
        }
        handle(manager.authorizationStatus)
    }

    private func handle(_ status: CLAuthorizationStatus) {
        switch status {
        case .notDetermined:
            onChange?(.fallback, .asking)
            manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse:
            onChange?(.fallback, .asking)
            manager.requestLocation()
        case .denied, .restricted:
            onChange?(.fallback, .refused)
        @unknown default:
            onChange?(.fallback, .unavailable)
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard asked else { return }
        handle(manager.authorizationStatus)
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        onChange?(MapStart(point: Self.rounded(last.coordinate), isDefault: false), .on)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // a refusal while asking also arrives here; the authorisation callback already said so
        if manager.authorizationStatus == .denied || manager.authorizationStatus == .restricted { return }
        onChange?(.fallback, .unavailable)
    }
}
