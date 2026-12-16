import Foundation
import CoreLocation

struct WeatherNow {
    var kind: String       // clear / cloudy / rain / snow
    var isDay: Bool
    var temp: Int
    var text: String
}

/// 取当天天气（Open-Meteo，免 key）
/// 用途：车模背景按“晴 / 阴 / 雨 / 雪 + 白天黑夜”切换
final class WeatherService: NSObject, CLLocationManagerDelegate {

    static let shared = WeatherService()

    var onUpdate: ((WeatherNow) -> Void)?

    private let lm = CLLocationManager()
    private var lastCoord: CLLocationCoordinate2D?
    private var requesting = false

    func refresh() {
        if let c = lastCoord {
            fetch(c)
            return
        }
        lm.delegate = self
        lm.desiredAccuracy = kCLLocationAccuracyKilometer
        switch lm.authorizationStatus {
        case .notDetermined:
            requesting = true
            lm.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            requesting = true
            lm.requestLocation()
        default:
            // 没给权限就退回梅州，保证背景还是会变
            fetch(CLLocationCoordinate2D(latitude: 24.2886, longitude: 116.1226))
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard requesting else { return }
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            manager.requestLocation()
        case .denied, .restricted:
            fetch(CLLocationCoordinate2D(latitude: 24.2886, longitude: 116.1226))
        default:
            break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        lastCoord = loc.coordinate
        fetch(loc.coordinate)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if lastCoord == nil {
            fetch(CLLocationCoordinate2D(latitude: 24.2886, longitude: 116.1226))
        }
    }

    private struct Resp: Decodable {
        struct Current: Decodable {
            let temperature_2m: Double?
            let weather_code: Int?
            let is_day: Int?
        }
        let current: Current?
    }

    private func fetch(_ c: CLLocationCoordinate2D) {
        let url = "https://api.open-meteo.com/v1/forecast?latitude=\(c.latitude)&longitude=\(c.longitude)&current=temperature_2m,weather_code,is_day&timezone=auto"
        guard let u = URL(string: url) else { return }
        URLSession.shared.dataTask(with: u) { [weak self] data, _, _ in
            guard let self, let data,
                  let resp = try? JSONDecoder().decode(Resp.self, from: data),
                  let cur = resp.current else { return }
            let code = cur.weather_code ?? 0
            let isDay = (cur.is_day ?? 1) == 1
            let temp = Int((cur.temperature_2m ?? 0).rounded())
            let now = WeatherNow(kind: Self.kind(code), isDay: isDay, temp: temp, text: Self.text(code))
            DispatchQueue.main.async { self.onUpdate?(now) }
        }.resume()
    }

    /// WMO 天气码 → 四种背景
    static func kind(_ code: Int) -> String {
        switch code {
        case 0, 1: return "clear"
        case 2, 3, 45, 48: return "cloudy"
        case 51...67, 80...82, 95...99: return "rain"
        case 71...77, 85, 86: return "snow"
        default: return "cloudy"
        }
    }

    static func text(_ code: Int) -> String {
        switch code {
        case 0: return "晴"
        case 1: return "少云"
        case 2: return "多云"
        case 3: return "阴"
        case 45, 48: return "雾"
        case 51...57: return "毛毛雨"
        case 61, 63, 65: return "雨"
        case 66, 67: return "冻雨"
        case 71...77: return "雪"
        case 80...82: return "阵雨"
        case 85, 86: return "阵雪"
        case 95...99: return "雷雨"
        default: return "多云"
        }
    }
}