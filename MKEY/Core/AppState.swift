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
        // 把 PkeEngine 的变化转发出去，界面里的距离/状态才会实时刷新
        pkeEngine.objectWillChange
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.objectWillChange.send() }
            }
            .store(in: &bag)
    }

    var paint: CarPaint { CarPaint.all[min(paintIndex, CarPaint.all.count - 1)] }

    /// 07:00 - 19:00 浅色，其余深色（跟随时间自动切）
    var isNight: Bool {
        let h = Calendar.current.component(.hour, from: clock)
        return h < 7 || h >= 19
    }

    var themeName: String {
        isNight ? "深色（19:00-07:00）" : "浅色（07:00-19:00）"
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