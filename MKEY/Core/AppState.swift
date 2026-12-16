import SwiftUI
import Combine

struct CarPaint: Identifiable, Hashable {
    let id: Int
    let name: String
    let image: String        // Assets 里的车模名
    let swatch: Color

    static let all: [CarPaint] = [
        CarPaint(id: 0, name: "天际蓝", image: "car_blue", swatch: Color(hex: 0x1E56B0)),
        CarPaint(id: 1, name: "布鲁克林灰", image: "car_gray", swatch: Color(hex: 0x7E848C)),
        CarPaint(id: 2, name: "宝石黑", image: "car_black", swatch: Color(hex: 0x12151A)),
        CarPaint(id: 3, name: "炭黑", image: "car_carbon", swatch: Color(hex: 0x2C3138)),
        CarPaint(id: 4, name: "墨尔本红", image: "car_red", swatch: Color(hex: 0x8E1526)),
        CarPaint(id: 5, name: "雪山白", image: "car_white", swatch: Color(hex: 0xE7EBF0))
    ]
}

struct PkeSettings {
    var pkeEnabled: Bool = false
    var unlockMeters: Double = 5
    var lockMeters: Double = 12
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
    @AppStorage("savedDeviceName") var savedDeviceName: String = ""
    @AppStorage("nickname") var nickname: String = "车主"
    /// 到家 / 到公司自动暂停监听
    @AppStorage("geoPauseEnabled") var geoPauseEnabled: Bool = false
    /// 当前是否处在暂停区（被地点规则临时关掉了）
    @AppStorage("geoPaused") var geoPaused: Bool = false
    /// 外观：auto / day / night
    @AppStorage("themeMode") var themeMode: String = "auto"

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
        let s = PkeSettings(pkeEnabled: pkeEnabled, unlockMeters: unlockMeters, lockMeters: lockMeters)
        SettingsStore.shared.update(s)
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