import SwiftUI
import Combine

struct CarPaint: Identifiable, Hashable {
    let id: Int
    let name: String
    let image: String        // Assets 里的侧视车模名
    let topImage: String     // Assets 里的俯视车模名（跟着同一个颜色走）
    let swatch: Color

    static let all: [CarPaint] = [
        CarPaint(id: 0, name: "天际蓝", image: "car_blue", topImage: "car_top_blue", swatch: Color(hex: 0x1E56B0)),
        CarPaint(id: 1, name: "布鲁克林灰", image: "car_gray", topImage: "car_top_gray", swatch: Color(hex: 0x7E848C)),
        CarPaint(id: 2, name: "宝石黑", image: "car_black", topImage: "car_top_black", swatch: Color(hex: 0x12151A)),
        CarPaint(id: 3, name: "炭黑", image: "car_carbon", topImage: "car_top_carbon", swatch: Color(hex: 0x2C3138)),
        CarPaint(id: 4, name: "墨尔本红", image: "car_red", topImage: "car_top_red", swatch: Color(hex: 0x8E1526)),
        CarPaint(id: 5, name: "雪山白", image: "car_white", topImage: "car_top_white", swatch: Color(hex: 0xE7EBF0))
    ]
}

struct PkeSettings {
    var pkeEnabled: Bool = false
    var unlockMeters: Double = 5
    var lockMeters: Double = 12
    /// 现场校准得到的真实 RSSI（0 = 没校准，按距离公式算）
    var unlockRssi: Int = 0
    var lockRssi: Int = 0
    /// 走远蓝牙断开就上锁
    var lockOnDisconnect: Bool = true
}

/// 给 PkeEngine 读的一份快照
final class SettingsStore {
    static let shared = SettingsStore()
    private(set) var current = PkeSettings()
    func update(_ s: PkeSettings) { current = s }
    func snapshot() -> PkeSettings? { current }
}

final class AppState: ObservableObject {

    @AppStorage("plate") var plate: String = "粤M5L558"
    @AppStorage("carName") var carName: String = "325Li M 运动套装"
    @AppStorage("paintIndex") var paintIndex: Int = 0
    @AppStorage("pkeEnabled") var pkeEnabled: Bool = false
    @AppStorage("unlockMeters") var unlockMeters: Double = 5
    @AppStorage("lockMeters") var lockMeters: Double = 12
    @AppStorage("unlockRssi") var unlockRssi: Int = 0
    @AppStorage("lockRssi") var lockRssi: Int = 0
    @AppStorage("lockOnDisconnect") var lockOnDisconnect: Bool = true
    /// 校准时给界面的一行提示
    @Published var calibrateNote: String = ""
    @AppStorage("savedDeviceName") var savedDeviceName: String = ""
    @AppStorage("nickname") var nickname: String = "车主"
    /// 到家 / 到公司自动暂停监听
    @AppStorage("geoPauseEnabled") var geoPauseEnabled: Bool = false
    /// 当前是否处在暂停区（被地点规则临时关掉了）
    @AppStorage("geoPaused") var geoPaused: Bool = false
    /// 外观：auto / day / night
    @AppStorage("themeMode") var themeMode: String = "auto"

    /// 四轮胎压：目前没有读取通道，用「最近一次手动记录」的值
    @AppStorage("tireFL") var tireFL: Int = 238
    @AppStorage("tireFR") var tireFR: Int = 241
    @AppStorage("tireRL") var tireRL: Int = 246
    @AppStorage("tireRR") var tireRR: Int = 244
    @AppStorage("tireStamp") var tireStamp: String = "手动记录"

    /// 天气（clear / cloudy / rain / snow），以及白天黑夜
    @Published var weatherKind: String = "clear"
    @Published var weatherIsDay: Bool = true
    @Published var weatherText: String = ""

    @Published var tab: Int = 0
    @Published var isUnlocked: Bool = true
    @Published var clock = Date()

    let pkeEngine = PkeEngine()

    private var timer: Timer?
    private var bag = Set<AnyCancellable>()

    init() {
        syncSettings()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            self?.clock = Date()
        }
        // 天气每 30 分钟刷一次，背景跟着变
        Timer.scheduledTimer(withTimeInterval: 1800, repeats: true) { [weak self] _ in
            self?.refreshWeather()
        }
        // 把 PkeEngine 的变化转发出去，界面里的距离/状态才会实时刷新
        pkeEngine.objectWillChange
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.objectWillChange.send() }
            }
            .store(in: &bag)
    }

    var paint: CarPaint { CarPaint.all[min(paintIndex, CarPaint.all.count - 1)] }

    /// 自动看时间，也可以手动锁成白天 / 晚上
    var isNight: Bool {
        switch themeMode {
        case "day": return false
        case "night": return true
        default:
            let h = Calendar.current.component(.hour, from: clock)
            return h < 7 || h >= 19
        }
    }

    var themeName: String {
        switch themeMode {
        case "day": return "白天（手动）"
        case "night": return "晚上（手动）"
        default: return isNight ? "深色（19:00-07:00）" : "浅色（07:00-19:00）"
        }
    }

    /// 车模背景：白天 / 晚上的实拍车库
    /// 车模背景：晴 / 阴 / 雨 × 白天 / 夜里，共五张户外实拍
    var bgName: String {
        switch weatherEffect {
        case "rain":            return isNight ? "bg_night_rain" : "bg_day_rain"
        case "snow", "cloudy":  return isNight ? "bg_night_clear" : "bg_day_cloudy"
        default:                return isNight ? "bg_night_clear" : "bg_day_clear"
        }
    }

    /// 背景上叠的动态效果：clear / cloudy / rain / snow
    var weatherEffect: String {
        if weatherText.isEmpty { return "clear" }
        return weatherKind
    }

    func setTheme(_ mode: String) {
        themeMode = mode
        objectWillChange.send()
    }

    func refreshWeather() {
        WeatherService.shared.onUpdate = { [weak self] w in
            guard let self else { return }
            self.weatherKind = w.kind
            self.weatherIsDay = w.isDay
            self.weatherText = "\(w.text) \(w.temp)°"
            self.objectWillChange.send()
        }
        WeatherService.shared.refresh()
    }

    var clockText: String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: clock)
    }

    func syncSettings() {
        let s = PkeSettings(pkeEnabled: pkeEnabled,
                            unlockMeters: unlockMeters,
                            lockMeters: lockMeters,
                            unlockRssi: unlockRssi,
                            lockRssi: lockRssi,
                            lockOnDisconnect: lockOnDisconnect)
        SettingsStore.shared.update(s)
    }

    // MARK: - 阈值

    var calibrated: Bool { unlockRssi != 0 || lockRssi != 0 }

    /// 校准到第几步：1 还没定解锁点，2 还没定上锁点，3 已完成
    var calibrateStep: Int {
        if unlockRssi == 0 { return 1 }
        if lockRssi == 0 { return 2 }
        return 3
    }

    var calibrateHint: String {
        switch calibrateStep {
        case 1: return "第 1 步：站到车边 1~2 米，点下面「这里解锁」"
        case 2: return "第 2 步：退到 6~8 米（你想让它自动锁车的距离），点「这里上锁」"
        default: return "已校准：解锁 \(unlockThreshold) dBm / 上锁 \(lockThreshold) dBm"
        }
    }
    var unlockThreshold: Int { PkeEngine.unlockThreshold(SettingsStore.shared.current) }
    var lockThreshold: Int { PkeEngine.lockThreshold(SettingsStore.shared.current) }

    func setLockOnDisconnect(_ on: Bool) {
        lockOnDisconnect = on
        syncSettings()
        objectWillChange.send()
    }

    /// 站到想解锁的位置，点一下：把当前真实信号记成解锁线
    func calibrateUnlock() {
        let v = pkeEngine.lastSmooth
        guard v != 0 else { calibrateNote = "信号还没读到，等两秒再点"; return }
        unlockRssi = v
        syncSettings()
        calibrateNote = "解锁点 \(v) dBm，退到 6~8 米点「这里上锁」"
        objectWillChange.send()
    }

    /// 站到想上锁的位置，点一下：记录上锁线，并保证比解锁线弱 6 dB
    func calibrateLock() {
        let v = pkeEngine.lastSmooth
        guard v != 0 else { calibrateNote = "信号还没读到，等两秒再点"; return }
        let u = unlockThreshold
        let fixed = min(v, u - 6)
        lockRssi = fixed
        syncSettings()
        calibrateNote = fixed == v
            ? "上锁点 \(fixed) dBm，校准完成"
            : "这里比解锁点还近，已往外挪到 \(fixed) dBm"
        objectWillChange.send()
    }

    func clearCalibration() {
        unlockRssi = 0
        lockRssi = 0
        syncSettings()
        calibrateNote = "已恢复按距离估算"
        objectWillChange.send()
    }

    func setPke(_ on: Bool) {
        pkeEnabled = on
        syncSettings()
        if on {
            // 开着监听就让静音音频保活，避免 iOS 把进程挂起
            KeepAlive.shared.start()
        } else {
            pkeEngine.reset()
            KeepAlive.shared.stop()
        }
        objectWillChange.send()
    }

    func setThresholds(unlock: Double, lock: Double) {
        unlockMeters = unlock
        lockMeters = max(lock, unlock + 2)
        syncSettings()
    }

    /// 保存四轮胎压记录（俯视图和「我的」页都用这份）
    func saveTires(_ fl: Int, _ fr: Int, _ rl: Int, _ rr: Int) {
        tireFL = min(max(fl, 0), 500)
        tireFR = min(max(fr, 0), 500)
        tireRL = min(max(rl, 0), 500)
        tireRR = min(max(rr, 0), 500)
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        tireStamp = "手动记录 \(f.string(from: Date()))"
        objectWillChange.send()
    }

    var tireSummary: String {
        "\(tireFL) / \(tireFR) / \(tireRL) / \(tireRR)"
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: 1)
    }
}