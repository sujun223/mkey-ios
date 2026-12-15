import Foundation
import Combine

/// 靠近解锁 / 远离上锁 判定
/// RSSI → 距离：d = 10 ^ ((txPower - rssi) / (10 * n))
/// 前挡那台模块（F2F8）信号更准，判距离用它；尾箱那台隔着钣金常年 -85 以下，不用
final class PkeEngine: ObservableObject {

    @Published private(set) var meters: Double = 0
    @Published private(set) var isUnlocked = false
    @Published private(set) var stateText = "待机"

    /// 由 AppState 注入：真正去发蓝牙指令
    var onAction: ((CarCommand) -> Void)?

    private var hitCount = 0
    private var lastDir = 0     // 1 靠近 -1 远离 0 不动
    private let txPower: Double = -59
    private let n: Double = 2.2

    func update(rssi: Int) {
        guard rssi < 0, rssi > -100 else { return }
        let d = pow(10.0, (txPower - Double(rssi)) / (10 * n))
        meters = (d * 10).rounded() / 10

        guard let s = SettingsStore.shared.snapshot(), s.pkeEnabled else {
            stateText = "未开启"
            return
        }
        // 信号太弱时不判断，避免地库、隔墙误触发
        guard rssi > -92 else {
            stateText = "信号弱，暂停判断"
            hitCount = 0
            return
        }

        if meters <= s.unlockMeters {
            if lastDir != 1 { lastDir = 1; hitCount = 0 }
            hitCount += 1
            stateText = "靠近中 \(meters) m"
            if !isUnlocked, hitCount >= 2 {
                isUnlocked = true
                hitCount = 0
                stateText = "已靠近，解锁"
                onAction?(.unlock)
            }
        } else if meters >= s.lockMeters {
            if lastDir != -1 { lastDir = -1; hitCount = 0 }
            hitCount += 1
            stateText = "远离中 \(meters) m"
            if isUnlocked, hitCount >= 3 {
                isUnlocked = false
                hitCount = 0
                stateText = "已远离，上锁"
                onAction?(.lock)
            }
        } else {
            hitCount = 0
            stateText = "距离 \(meters) m"
        }
    }

    func reset() {
        hitCount = 0
        lastDir = 0
        isUnlocked = false
        stateText = "待机"
    }
}