import CoreLocation
import DealRadarCore
import Foundation
import Observation

public enum LocationStatus: Equatable, Sendable {
    case idle
    case locating
    case authorized
    case denied
    case failed(String)
}

@MainActor
@Observable
public final class LocationService: NSObject {
    public static let presetCities: [String] = [
        "全国",
        "上海",
        "北京",
        "深圳",
        "广州",
        "杭州",
        "成都",
        "香港",
        "澳门",
    ]

    public private(set) var selectedCity: String?
    public private(set) var coordinate: GeoCoordinate?
    public private(set) var status: LocationStatus = .idle

    private let manager = CLLocationManager()
    private let geocoder = CLGeocoder()

    public override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    public var locationContext: UserLocationContext {
        UserLocationContext(city: selectedCity, coordinate: coordinate)
    }

    public var displayLocationLabel: String {
        selectedCity ?? "全国"
    }

    public func selectCity(_ city: String?) {
        if city == "全国" || city?.isEmpty == true {
            selectedCity = nil
        } else {
            selectedCity = city
        }
        if coordinate != nil && selectedCity == nil {
            coordinate = nil
        }
    }

    public func requestCurrentLocation() {
        let authStatus = manager.authorizationStatus
        switch authStatus {
        case .notDetermined:
            status = .locating
            #if os(iOS)
            manager.requestWhenInUseAuthorization()
            #else
            manager.requestLocation()
            #endif
        #if os(iOS)
        case .authorizedWhenInUse, .authorizedAlways:
            status = .locating
            manager.requestLocation()
        #else
        case .authorizedAlways, .authorized:
            status = .locating
            manager.requestLocation()
        #endif
        case .denied, .restricted:
            status = .denied
        @unknown default:
            status = .failed("无法识别当前定位权限状态。")
        }
    }

    private func handleResolvedLocation(_ location: CLLocation) {
        let coord = GeoCoordinate(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude
        )
        coordinate = coord
        status = .authorized

        geocoder.reverseGeocodeLocation(location) { [weak self] placemarks, _ in
            let rawCity = placemarks?.first?.locality
                ?? placemarks?.first?.administrativeArea
                ?? placemarks?.first?.isoCountryCode
            Task { @MainActor in
                guard let self else { return }
                if let canonical = Self.canonicalizeCity(rawCity) {
                    self.selectedCity = canonical
                }
            }
        }
    }

    private static func canonicalizeCity(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let mappings: [(keywords: [String], canonical: String)] = [
            (["上海", "shanghai"], "上海"),
            (["北京", "beijing"], "北京"),
            (["深圳", "shenzhen"], "深圳"),
            (["广州", "guangzhou"], "广州"),
            (["杭州", "hangzhou"], "杭州"),
            (["成都", "chengdu"], "成都"),
            (["香港", "hong kong"], "香港"),
            (["澳门", "澳門", "macau", "macao"], "澳门"),
        ]

        let lowered = trimmed.lowercased()
        for entry in mappings {
            if entry.keywords.contains(where: { lowered.contains($0) }) {
                return entry.canonical
            }
        }

        if trimmed.hasSuffix("市") {
            return String(trimmed.dropLast())
        }
        return trimmed
    }
}

extension LocationService: CLLocationManagerDelegate {
    nonisolated public func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let auth = manager.authorizationStatus
        Task { @MainActor in
            switch auth {
            #if os(iOS)
            case .authorizedWhenInUse, .authorizedAlways:
                if self.status == .locating {
                    self.manager.requestLocation()
                }
            #else
            case .authorizedAlways, .authorized:
                if self.status == .locating {
                    self.manager.requestLocation()
                }
            #endif
            case .denied, .restricted:
                self.status = .denied
            default:
                break
            }
        }
    }

    nonisolated public func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        Task { @MainActor in
            self.handleResolvedLocation(latest)
        }
    }

    nonisolated public func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let message = error.localizedDescription
        Task { @MainActor in
            self.status = .failed(message)
        }
    }
}
