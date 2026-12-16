import Foundation
import Combine

/// 靠近解锁 / 远离上锁 判定
/// RSSI → 距离：d = 10 ^ ((txPower - rssi) / (10 * n))
/// 前挡那台模块（F2F8）信号更准，判距离用它；尾箱那台隔着钣金常年 -85 以下，不用
///
/// 抗"偶尔不上锁"的几处处理：
/// 1. 用最近 5 拍的 RSSI 中位数算距离，单拍毛刺不再打断方向判定
/// 2. 死区（解锁距离 ~ 上锁距离之间）只暂停计数，不清零，避免来回抖就把进度清空
/// 3. 信号明显弱（≤ −88 dBm）或弱到快断链（≤ −92 dBm）也算一拍"远离"，不再丢样本
/// 4. 解锁后 8 秒内不判上锁，避免刚开锁又抖回去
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

    private var samples: [Int] = []
    private var unlockedAt: Date = .distantPast
    private let unlockCooldown: TimeInterval = 8

    func update(rssi: Int) {
        guard rssi < 0 else { return }

        samples.append(rssi)
        if samples.count > 5 { samples.removeFirst() }

        guard let s = SettingsStore.shared.snapshot(), s.pkeEnabled else {
            stateText = "未开启"
            samples.removeAll()
            return
        }

        // 中位数距离：比单拍稳，人走到 12 m 外不会再被一个高读数拽回来
        let smooth = samples.sorted()[samples.count / 2]
        let d = pow(10.0, (txPower - Double(smooth)) / (10 * n))
        meters = (d * 10).rounded() / 10

        let weak = smooth <= -88 || rssi <= -92
        let near = meters <= s.unlockMeters && !weak
        let far = meters >= s.lockMeters || weak

        if near {
            if lastDir != 1 { lastDir = 1; hitCount = 0 }
            hitCount += 1
            stateText = "靠近中 \(meters) m"
            if !isUnlocked, hitCount >= 2 {
                isUnlocked = true
                unlockedAt = Date()
                hitCount = 0
                stateText = "已靠近，解锁"
                onAction?(.unlock)
            }
            return
        }

        if far {
            guard isUnlocked else {
                stateText = "距离 \(meters) m"
                return
            }
            // 刚解锁的几秒不判上锁，防止开完锁立刻被抖回去
            guard Date().timeIntervalSince(unlockedAt) >= unlockCooldown else {
                stateText = "距离 \(meters) m"
                return
            }
            if lastDir != -1 { lastDir = -1; hitCount = 0 }
            hitCount += 1
            stateText = weak ? "信号变弱，判定远离 \(hitCount)/3" : "远离中 \(meters) m"
            if hitCount >= 3 {
                isUnlocked = false
                hitCount = 0
                stateText = "已远离，上锁"
                onAction?(.lock)
            }
            return
        }

        // 死区：暂停计数但不清零，方向保持不动
        stateText = "距离 \(meters) m"
    }

    func reset() {
        hitCount = 0
        lastDir = 0
        isUnlocked = false
        samples.removeAll()
        meters = 0
        stateText = "待机"
    }
}