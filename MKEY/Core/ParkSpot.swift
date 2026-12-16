import Foundation
import CoreLocation
import Combine

/// 记录「车停哪了」：蓝牙连上车的一瞬间，把手机当时的坐标存下来
/// 蓝牙钥匙不给车辆 GPS，所以这里存的是「你最后一次站在车边的位置」
final class ParkSpot: NSObject, ObservableObject, CLLocationManagerDelegate {

    static let shared = ParkSpot()

    @Published private(set) var lat: Double = 0
    @Published private(set) var lon: Double = 0
    @Published private(set) var savedAt: Date?
    @Published private(set) var stamp: String = ""
    @Published private(set) var authorized = false
    /// 只在这个页面开着的时候更新，用来算「离车多远」
    @Published private(set) var current: CLLocation?

    private let lm = CLLocationManager()
    private let ud = UserDefaults.standard
    private var wantCapture = false
    private var pendingReason = ""
    private var bag = Set<AnyCancellable>()

    override init() {
        super.init()
        lm.delegate = self
        lm.desiredAccuracy = kCLLocationAccuracyNearestTenMeters

        lat = ud.double(forKey: "parkLat")
        lon = ud.double(forKey: "parkLon")
        savedAt = ud.object(forKey: "parkAt") as? Date
        stamp = ud.string(forKey: "parkStamp") ?? ""
        authorized = (lm.authorizationStatus == .authorizedWhenInUse || lm.authorizationStatus == .authorizedAlways)
    }

    // MARK: - 对外

    var hasSpot: Bool { lat != 0 && lon != 0 }
    var coord: CLLocationCoordinate2D { .init(latitude: lat, longitude: lon) }

    var timeText: String {
        guard let savedAt else { return "还没有记录" }
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        let t = f.string(from: savedAt)
        return stamp.isEmpty ? t : "\(t) · \(stamp)"
    }

    /// 离车多远（没有当前定位就返回 nil）
    var meters: Double? {
        guard hasSpot, let current else { return nil }
        return current.distance(from: CLLocation(latitude: lat, longitude: lon))
    }

    func ensureAuth() {
        if lm.authorizationStatus == .notDetermined {
            lm.requestWhenInUseAuthorization()
        }
    }

    /// 手动标记：把「现在站的地方」当车位置
    func markHere() {
        ensureAuth()
        pendingReason = "手动标记"
        wantCapture = true
        lm.requestLocation()
    }

    /// 蓝牙连上时自动记一笔
    func bind(_ ble: BLEKeyManager) {
        ble.$phase
            .filter { $0 == .ready }
            .sink { [weak self] _ in
                guard let self else { return }
                self.pendingReason = "蓝牙连接时自动记录"
                self.wantCapture = true
                self.ensureAuth()
                self.lm.requestLocation()
            }
            .store(in: &bag)
    }

    func startLive() {
        ensureAuth()
        lm.startUpdatingLocation()
    }

    func stopLive() {
        lm.stopUpdatingLocation()
    }

    // MARK: - CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorized = (manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways)
        if authorized, wantCapture { manager.requestLocation() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        current = loc
        guard wantCapture else { return }
        wantCapture = false
        save(loc)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        wantCapture = false
    }

    // MARK: - 落盘

    private func save(_ loc: CLLocation) {
        lat = loc.coordinate.latitude
        lon = loc.coordinate.longitude
        savedAt = Date()
        stamp = pendingReason
        ud.set(lat, forKey: "parkLat")
        ud.set(lon, forKey: "parkLon")
        ud.set(savedAt, forKey: "parkAt")
        ud.set(stamp, forKey: "parkStamp")
        objectWillChange.send()
    }
}

extension ParkSpot {
    var distanceText: String {
        guard let m = meters else { return "定位中…" }
        if m < 1000 { return "离车约 \(Int(m)) m" }
        return String(format: "离车约 %.1f km", m / 1000)
    }
}