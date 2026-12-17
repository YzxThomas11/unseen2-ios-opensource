import CoreLocation
import Foundation

enum GpsError: LocalizedError {
    case permissionDenied
    case serviceUnavailable
    case timedOut

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "未授予定位权限，请在系统设置中允许访问位置"
        case .serviceUnavailable:
            return "无法读取 GPS 定位，请确认定位开关已打开"
        case .timedOut:
            return "定位超时（15 秒），请移步窗边或信号较好位置重试"
        }
    }
}

@MainActor
final class LocationTracker: NSObject, CLLocationManagerDelegate {
    private let locationManager = CLLocationManager()
    private var pendingContinuation: CheckedContinuation<CLLocation, Error>?
    private var timeoutJob: Task<Void, Never>?

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
    }

    func requestSingleFix() async throws -> CLLocation {
        let status = locationManager.authorizationStatus
        if status == .denied || status == .restricted {
            throw GpsError.permissionDenied
        }
        if let active = pendingContinuation {
            active.resume(throwing: CancellationError())
            pendingContinuation = nil
        }

        return try await withCheckedThrowingContinuation { continuation in
            pendingContinuation = continuation
            armTimeout()
            if status == .notDetermined {
                locationManager.requestWhenInUseAuthorization()
            } else {
                locationManager.requestLocation()
            }
        }
    }

    private func armTimeout() {
        timeoutJob?.cancel()
        timeoutJob = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            guard !Task.isCancelled else { return }
            self?.resolve(.failure(GpsError.timedOut))
        }
    }

    private func resolve(_ outcome: Result<CLLocation, Error>) {
        timeoutJob?.cancel()
        timeoutJob = nil
        guard let continuation = pendingContinuation else { return }
        pendingContinuation = nil
        continuation.resume(with: outcome)
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            switch self.locationManager.authorizationStatus {
            case .authorizedWhenInUse, .authorizedAlways:
                if self.pendingContinuation != nil {
                    self.locationManager.requestLocation()
                }
            case .denied, .restricted:
                self.resolve(.failure(GpsError.permissionDenied))
            default:
                break
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        Task { @MainActor in
            self.resolve(.success(latest))
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            if (error as? CLError)?.code == .locationUnknown { return }
            self.resolve(.failure(GpsError.serviceUnavailable))
        }
    }

    static func haversineDistance(latA: Double, lngA: Double, latB: Double, lngB: Double) -> Double {
        let earthRadiusMeters = 6_371_000.0
        let dLat = (latB - latA) * .pi / 180.0
        let dLng = (lngB - lngA) * .pi / 180.0
        let h = sin(dLat * 0.5) * sin(dLat * 0.5)
            + cos(latA * .pi / 180.0) * cos(latB * .pi / 180.0) * sin(dLng * 0.5) * sin(dLng * 0.5)
        return earthRadiusMeters * 2.0 * atan2(sqrt(h), sqrt(1.0 - h))
    }
}
