import CoreLocation
import MapKit

enum WeatherLocationIssue: Error {
    case denied, unavailable
}

@MainActor
protocol WeatherLocating {
    var denied: Bool { get }
    func currentCity() async throws -> WeatherCity
}

@MainActor
final class MacWeatherLocation: WeatherLocating {
    private lazy var manager = CLLocationManager()

    var denied: Bool {
        manager.authorizationStatus == .denied || manager.authorizationStatus == .restricted
    }

    func currentCity() async throws -> WeatherCity {
        guard Bundle.main.object(forInfoDictionaryKey: "NSLocationUsageDescription") != nil else {
            throw WeatherLocationIssue.unavailable
        }
        let fix = try await LocationRequest(manager: manager).location()
        try Task.checkCancellation()
        let point = try Self.approximateLocation(fix)
        let name = await Self.cityName(at: point)
        try Task.checkCancellation()
        guard !denied else { throw WeatherLocationIssue.denied }
        return WeatherCity(id: 0, name: name ?? "My location", admin1: nil, country: nil,
                           latitude: point.coordinate.latitude, longitude: point.coordinate.longitude)
    }

    // Both the city lookup and the forecast use a 0.05° grid. Never pass a
    // device fix, its timestamp or its altitude to either service.
    static func approximateLocation(_ fix: CLLocation, now: Date = Date()) throws -> CLLocation {
        guard CLLocationCoordinate2DIsValid(fix.coordinate), fix.horizontalAccuracy >= 0,
              abs(fix.timestamp.timeIntervalSince(now)) < 300 else {
            throw WeatherLocationIssue.unavailable
        }
        return CLLocation(latitude: (fix.coordinate.latitude * 20).rounded() / 20,
                          longitude: (fix.coordinate.longitude * 20).rounded() / 20)
    }

    private static func cityName(at location: CLLocation) async -> String? {
        // A slow place-name lookup shouldn't hold up the forecast indefinitely.
        func timeout(_ cancel: @escaping @MainActor () -> Void) -> Task<Void, Never> {
            Task {
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                cancel()
            }
        }
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            guard let request = MKReverseGeocodingRequest(location: location) else { return nil }
            let deadline = timeout { request.cancel() }
            defer { deadline.cancel() }
            return try? await request.mapItems.first?.addressRepresentations?.cityName
        }
        #endif
        let geocoder = CLGeocoder()
        let deadline = timeout { geocoder.cancelGeocode() }
        defer { deadline.cancel() }
        let place = try? await geocoder.reverseGeocodeLocation(location).first
        return place?.locality ?? place?.subAdministrativeArea
    }
}

/// Own one request through authorization and the first fix. The manager is
/// created and used on the main run loop, where it delivers delegate callbacks.
@MainActor
private final class LocationRequest: NSObject, @preconcurrency CLLocationManagerDelegate {
    private let manager: CLLocationManager
    private var continuation: CheckedContinuation<CLLocation, Error>?
    private var timeout: Task<Void, Never>?
    private var requesting = false

    init(manager: CLLocationManager) { self.manager = manager }

    func location() async throws -> CLLocation {
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                self.continuation = continuation
                manager.delegate = self
                manager.desiredAccuracy = kCLLocationAccuracyThreeKilometers
                if manager.authorizationStatus == .notDetermined {
                    startTimeout(seconds: 60)
                    manager.requestWhenInUseAuthorization()
                } else {
                    locationManagerDidChangeAuthorization(manager)
                }
            }
        } onCancel: {
            Task { @MainActor in self.finish(.failure(CancellationError())) }
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard continuation != nil else { return }
        switch manager.authorizationStatus {
        case .notDetermined: break
        case .denied, .restricted: finish(.failure(WeatherLocationIssue.denied))
        case .authorizedAlways:
            guard !requesting else { return }
            requesting = true
            startTimeout(seconds: 15)
            manager.requestLocation()
        @unknown default: finish(.failure(WeatherLocationIssue.unavailable))
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if let fix = locations.last { finish(.success(fix)) }
        else { finish(.failure(WeatherLocationIssue.unavailable)) }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let denied = (error as? CLError)?.code == .denied
        finish(.failure(denied ? WeatherLocationIssue.denied : WeatherLocationIssue.unavailable))
    }

    private func startTimeout(seconds: Int) {
        timeout?.cancel()
        timeout = Task {
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            finish(.failure(WeatherLocationIssue.unavailable))
        }
    }

    private func finish(_ result: Result<CLLocation, Error>) {
        guard let continuation else { return }
        self.continuation = nil
        timeout?.cancel()
        timeout = nil
        if manager.delegate === self {
            manager.delegate = nil
            manager.stopUpdatingLocation()
        }
        continuation.resume(with: result)
    }
}
