import Foundation
import Combine

/// 靠近解锁 / 远离上锁 判定
///
/// 和安卓 1.0.4 一套逻辑：
/// 1. 阈值优先用现场校准的真实 RSSI（拿手机在真实位置点一下），没校准才按距离公式换算
/// 2. 上锁阈值强制比解锁阈值弱 6 dB，否则两条线贴在一起，"靠近"永远先命中，上锁轮不到
/// 3. 除了绝对值，还看相对下降：以靠近时最强的一拍为基准，掉 8 dB 就判走远
/// 4. 弱信号（≤ -95 dBm）直接算一拍远离，不再被"信号读不高"卡住
final class PkeEngine: ObservableObject {

    @Published private(set) var meters: Double = 0
    @Published private(set) var isUnlocked: Bool = false
    @Published private(set) var stateText = "待机"
    /// 最近一拍的平滑信号：现场校准的时候直接取这个值
    @Published private(set) var lastSmooth: Int = 0

    /// 由 AppState 注入：真正去发蓝牙指令
    var onAction: ((CarCommand) -> Void)?

    /// 最近 10 分钟内发过解锁（断链时用：linkReset 会清掉 isUnlocked，
    /// 但人确实是"刚开着车走开"的，不能因此就不上锁）
    var unlockedRecently: Bool {
        Date().timeIntervalSince(lastUnlockAt) < 600
    }

    private var hitCount = 0
    private var lastDir = 0     // 1 靠近 -1 远离 0 不动
    private let txPower: Double = -59
    private let n: Double = 2.2

    private var samples: [Int] = []
    private var peak = -999
    private var unlockedAt: Date = .distantPast
    private let unlockCooldown: TimeInterval = 4
    private var lastNearAt: Date = .distantPast
    /// 最近一次真的发出解锁的时间：断链重连频繁时用它节流，别一秒一发
    private var lastUnlockAt: Date = .distantPast
    private var lastLockAt: Date = .distantPast
    /// 信号第一次掉到上锁线以下的时间：要连续弱 3 秒才认走远
    private var farSince: Date?
    private var linkStartAt: Date = .distantPast

    var wasUnlocked: Bool { isUnlocked }

    /// 断链补发上锁后同步状态，避免下一拍又走靠近分支重复解锁
    func markLocked() {
        isUnlocked = false
        hitCount = 0
        farSince = nil
        peak = -999
        lastLockAt = Date()
        stateText = "已远离，上锁"
    }

    private var distanceText: String { String(format: "距离 %.1f m", meters) }

    func update(rssi: Int) {
        guard rssi < 0 else { return }

        samples.append(rssi)
        if samples.count > 5 { samples.removeFirst() }

        guard let s = SettingsStore.shared.snapshot(), s.pkeEnabled else {
            stateText = "未开启"
            samples.removeAll()
            return
        }

        guard samples.count >= 3 else {
            stateText = "校准中"
            return
        }

        // 中位数抗抖动，最大值用来"提前一点"认出靠近/走远
        let sortedSamples = samples.sorted()
        let smooth = sortedSamples[sortedSamples.count / 2]
        let recentMax = sortedSamples[sortedSamples.count - 1]
        let recentMin = sortedSamples[0]
        lastSmooth = smooth
        let d = pow(10.0, (txPower - Double(smooth)) / (10 * n))
        meters = (d * 10).rounded() / 10

        let unlockTh = PkeEngine.unlockThreshold(s)
        let lockTh = PkeEngine.lockThreshold(s)

        let weak = smooth <= -97 || rssi <= -99
        let near = recentMax >= unlockTh && !weak
        // 走远不靠绝对阈值：这套模块在 3~5 米就有 -75 左右，上锁线根本掉不到。
        // 改成"相对靠近峰值掉 8 dB，且已经不满足靠近"，再配合 2 秒确认
        let dropped = peak > -200 && peak - smooth >= 8 && smooth < unlockTh
        let far = weak || smooth <= lockTh || dropped
        let now = Date()

        if near {
            lastNearAt = now
            if smooth > peak { peak = smooth }
            farSince = nil
            if lastDir != 1 { lastDir = 1; hitCount = 0 }
            hitCount += 1
            stateText = "靠近中 \(smooth) dBm"
            // 用最近 5 拍的最强值判"够不够近"，单拍抖动不会把计数清零
            let need = recentMax >= unlockTh + 4 ? 1 : 2
            if !isUnlocked, hitCount >= need, now.timeIntervalSince(lastUnlockAt) > 3 {
                isUnlocked = true
                unlockedAt = now
                lastUnlockAt = now
                hitCount = 0
                peak = smooth
                stateText = "已靠近，解锁"
                onAction?(.unlock)
            }
            return
        }

        if far {
            // 模块自己的 PKE 也会开锁，App 未必知道车的真实状态；
            // 15 分钟内确实靠近过就允许发上锁（锁车是安全方向，重复发无害）
            let recentlyNear = now.timeIntervalSince(lastNearAt) < 900
            guard isUnlocked || recentlyNear else {
                stateText = distanceText
                return
            }
            guard now.timeIntervalSince(unlockedAt) >= unlockCooldown else {
                stateText = distanceText
                return
            }
            guard now.timeIntervalSince(linkStartAt) > 3 else {
                stateText = "刚连上，等信号稳住"
                return
            }
            // 上锁后 45 秒内不重复发（阈值边缘来回抖）；
            // 只要中间解锁过一次，就不再受这个限制，走远就得能再锁上
            guard isUnlocked || now.timeIntervalSince(lastLockAt) > 30 else {
                stateText = "已上锁"
                return
            }
            if farSince == nil { farSince = now }
            guard let fs = farSince, now.timeIntervalSince(fs) >= 2.0 else {
                stateText = "远离确认中 \(smooth) dBm"
                return
            }
            if lastDir != -1 { lastDir = -1; hitCount = 0 }
            hitCount += 1
            let need = (weak || recentMin < unlockTh - 4) ? 1 : 2
            if dropped {
                stateText = "信号掉了 \(peak - smooth) dB，判定远离 \(hitCount)/\(need)"
            } else if weak {
                stateText = "信号变弱，判定远离 \(hitCount)/\(need)"
            } else {
                stateText = "远离中 \(smooth) dBm"
            }
            if hitCount >= need {
                isUnlocked = false
                hitCount = 0
                lastLockAt = now
                peak = -999
                stateText = "已远离，上锁"
                onAction?(.lock)
            }
            return
        }

        if smooth > peak { peak = smooth }
        stateText = "\(smooth) dBm · 约 \(String(format: "%.1f", meters)) m"
    }

    /// 距离反解成模块 PKE 用的 RSSI 阈值：rssi = txPower - 10n·log10(d)
    static func rssi(forMeters m: Double) -> Int {
        Int((-59.0 - 22.0 * log10(max(m, 0.5))).rounded())
    }

    /// 解锁阈值：校准过就用手测值，否则按距离换算
    static func unlockThreshold(_ s: PkeSettings) -> Int {
        s.unlockRssi != 0 ? s.unlockRssi : rssi(forMeters: s.unlockMeters)
    }

    /// 上锁阈值：至少比解锁弱 6 dB，保证"远离"一定能被命中
    static func lockThreshold(_ s: PkeSettings) -> Int {
        let raw = s.lockRssi != 0 ? s.lockRssi : rssi(forMeters: s.lockMeters)
        return min(raw, unlockThreshold(s) - 6)
    }

    /// 每段连接重新开始计数：断开重连后不能拿旧样本继续判
    /// 同时把 isUnlocked 清掉：模块自己断过一次就可能已经落锁，
    /// 站在车边重连时要能重新补一次解锁（用 lastUnlockAt 节流防止刷指令）
    func linkReset() {
        samples.removeAll()
        hitCount = 0
        lastDir = 0
        lastSmooth = 0
        peak = -999
        isUnlocked = false
        farSince = nil
        linkStartAt = Date()
    }

    func reset() {
        hitCount = 0
        lastDir = 0
        isUnlocked = false
        lastNearAt = .distantPast
        lastLockAt = .distantPast
        lastUnlockAt = .distantPast
        linkStartAt = .distantPast
        samples.removeAll()
        peak = -999
        farSince = nil
        meters = 0
        lastSmooth = 0
        stateText = "待机"
    }
}