import Foundation
import CoreLocation
import Combine

/// 到家 / 到公司 自动暂停监听，离开才恢复
/// 用系统的地理围栏（CLCircularRegion），半径 200 米，进出由 iOS 唤醒 App
final class GeoFence: NSObject, ObservableObject, CLLocationManagerDelegate {

    static let shared = GeoFence()

    @Published private(set) var authorized = false
    @Published private(set) var insideZone = false
    @Published private(set) var note = ""

    var onEnterZone: (() -> Void)?
    var onExitZone: (() -> Void)?

    private let lm = CLLocationManager()
    private let ud = UserDefaults.standard
    private var pendingSetKey: String?

    override init() {
        super.init()
        lm.delegate = self
        lm.desiredAccuracy = kCLLocationAccuracyHundredMeters
        authorized = (lm.authorizationStatus == .authorizedAlways)
    }

    // MARK: - 启停

    func start() {
        switch lm.authorizationStatus {
        case .notDetermined, .authorizedWhenInUse:
            lm.requestAlwaysAuthorization()
        default:
            break
        }
        reload()
    }

    func reload() {
        if lm.authorizationStatus != .authorizedAlways {
            note = "需要定位权限「始终允许」才能用地点规则"
            return
        }
        for r in lm.monitoredRegions { lm.stopMonitoring(for: r) }
        addRegion("home")
        addRegion("company")
        note = monitoredText
    }

    var monitoredText: String {
        let n = lm.monitoredRegions.filter { $0.identifier.hasPrefix("mkey.") }.count
        return n == 0 ? "还没有设置地点" : "已监听 \(n) 个地点（半径 200m）"
    }

    var homeText: String { text("home") }
    var companyText: String { text("company") }

    private func text(_ key: String) -> String {
        guard ud.object(forKey: "geo.\(key).lat") != nil else { return "未设置" }
        return String(format: "%.4f, %.4f",
                      ud.double(forKey: "geo.\(key).lat"),
                      ud.double(forKey: "geo.\(key).lon"))
    }

    /// 把当前位置记成家 / 公司
    func markCurrent(_ key: String) {
        pendingSetKey = key
        switch lm.authorizationStatus {
        case .notDetermined, .authorizedWhenInUse, .authorizedAlways:
            lm.requestLocation()
        default:
            lm.requestAlwaysAuthorization()
        }
    }

    func clear(_ key: String) {
        ud.removeObject(forKey: "geo.\(key).lat")
        ud.removeObject(forKey: "geo.\(key).lon")
        reload()
    }

    func has(_ key: String) -> Bool { ud.object(forKey: "geo.\(key).lat") != nil }

    private func addRegion(_ key: String) {
        guard ud.object(forKey: "geo.\(key).lat") != nil else { return }
        let c = CLLocationCoordinate2D(latitude: ud.double(forKey: "geo.\(key).lat"),
                                       longitude: ud.double(forKey: "geo.\(key).lon"))
        guard CLLocationCoordinate2DIsValid(c) else { return }
        let r = CLCircularRegion(center: c, radius: 200, identifier: "mkey.\(key)")
        r.notifyOnEntry = true
        r.notifyOnExit = true
        lm.startMonitoring(for: r)
    }

    // MARK: - Delegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorized = (manager.authorizationStatus == .authorizedAlways)
        if authorized { reload() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let key = pendingSetKey, let loc = locations.last else { return }
        pendingSetKey = nil
        ud.set(loc.coordinate.latitude, forKey: "geo.\(key).lat")
        ud.set(loc.coordinate.longitude, forKey: "geo.\(key).lon")
        note = "已记录" + (key == "home" ? "家" : "公司")
        reload()
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        note = "定位失败：" + error.localizedDescription
    }

    func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        guard region.identifier.hasPrefix("mkey.") else { return }
        insideZone = true
        note = "已进入暂停区（" + (region.identifier == "mkey.home" ? "家" : "公司") + "），监听已停"
        onEnterZone?()
    }

    func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        guard region.identifier.hasPrefix("mkey.") else { return }
        insideZone = false
        note = "已离开暂停区，恢复监听"
        onExitZone?()
    }
}