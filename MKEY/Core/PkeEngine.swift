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
    private var lastNearAt: Date = .distantPast
    private var lastLockAt: Date = .distantPast
    private var linkStartAt: Date = .distantPast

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
        // 刚连上的一两拍不算：样本里还混着上一次连接的旧值，
        // 拿旧弱信号算中位数会把"人刚走近"误判成"已经走远"
        guard samples.count >= 2 else {
            stateText = "校准中"
            return
        }

        let smooth = samples.sorted()[samples.count / 2]
        let d = pow(10.0, (txPower - Double(smooth)) / (10 * n))
        meters = (d * 10).rounded() / 10

        let weak = smooth <= -88 || rssi <= -92
        let near = meters <= s.unlockMeters && !weak
        let far = meters >= s.lockMeters || weak

        if near {
            lastNearAt = Date()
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
            // 模块自带的 PKE 也会开锁，App 未必知道车的真实锁止状态：
            // 只要 15 分钟内确实靠近过就允许发上锁（锁车是安全方向，重复发无害）
            let recentlyNear = Date().timeIntervalSince(lastNearAt) < 900
            guard isUnlocked || recentlyNear else {
                stateText = "距离 \(meters) m"
                return
            }
            // 刚连上 6 秒内不判上锁：重连瞬间 RSSI 往往很差，容易在"人刚靠近"时误锁
            guard Date().timeIntervalSince(linkStartAt) > 6 else {
                stateText = "刚连上，等信号稳住"
                return
            }
            // 5 分钟内不重复发锁车
            guard Date().timeIntervalSince(lastLockAt) > 300 else {
                stateText = "已上锁"
                return
            }
            // 刚解锁的几秒不判上锁，防止开完锁立刻被抖回去
            guard Date().timeIntervalSince(unlockedAt) >= unlockCooldown else {
                stateText = "距离 \(meters) m"
                return
            }
            if lastDir != -1 { lastDir = -1; hitCount = 0 }
            hitCount += 1
            // 信号明显变弱时只剩很短的机会发指令，两拍就够；按距离判的还是三拍
            let need = weak ? 2 : 3
            stateText = weak ? "信号变弱，判定远离 \(hitCount)/\(need)" : "远离中 \(meters) m"
            if hitCount >= need {
                isUnlocked = false
                hitCount = 0
                stateText = "已远离，上锁"
                lastLockAt = Date()
                onAction?(.lock)
            }
            return
        }

        // 死区：暂停计数但不清零，方向保持不动
        stateText = "距离 \(meters) m"
    }

    /// 距离反解成模块 PKE 用的 RSSI 阈值：rssi = txPower - 10n·log10(d)
    static func rssi(forMeters m: Double) -> Int {
        Int((-59.0 - 22.0 * log10(max(m, 0.5))).rounded())
    }

    /// 每段连接重新开始计数：断开重连后不能拿旧样本继续判
    func linkReset() {
        samples.removeAll()
        hitCount = 0
        lastDir = 0
        linkStartAt = Date()
    }

    func reset() {
        hitCount = 0
        lastDir = 0
        isUnlocked = false
        lastNearAt = .distantPast
        lastLockAt = .distantPast
        linkStartAt = .distantPast
        samples.removeAll()
        meters = 0
        stateText = "待机"
    }
}