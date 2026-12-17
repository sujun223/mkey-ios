import Foundation

#if canImport(AppIntents)
import AppIntents

/// 快捷指令 / NFC 自动化用的动作：不打开 App 也能发解锁
@available(iOS 16.0, *)
struct MKeyUnlockIntent: AppIntent {
    static var title: LocalizedStringResource = "MKEY 解锁"
    static var description: IntentDescription = IntentDescription("用 M KEY 的蓝牙钥匙解锁车辆，不用把 App 调到前台")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        await MainActor.run { BLEKeyManager.shared.triggerFromTag(.unlock) }
        return .result()
    }
}

@available(iOS 16.0, *)
struct MKeyLockIntent: AppIntent {
    static var title: LocalizedStringResource = "MKEY 锁车"
    static var description: IntentDescription = IntentDescription("用 M KEY 的蓝牙钥匙锁车")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        await MainActor.run { BLEKeyManager.shared.triggerFromTag(.lock) }
        return .result()
    }
}

/// 一张贴纸搞定：上次解锁过就锁车，否则解锁
@available(iOS 16.0, *)
struct MKeyToggleIntent: AppIntent {
    static var title: LocalizedStringResource = "MKEY 开/锁切换"
    static var description: IntentDescription = IntentDescription("贴一下切换：已解锁就锁车，已锁车就解锁")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        await MainActor.run { BLEKeyManager.shared.triggerToggle() }
        return .result()
    }
}

@available(iOS 16.0, *)
struct MKeyTrunkIntent: AppIntent {
    static var title: LocalizedStringResource = "MKEY 开尾箱"
    static var description: IntentDescription = IntentDescription("用 M KEY 的蓝牙钥匙打开尾箱")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        await MainActor.run { BLEKeyManager.shared.triggerFromTag(.trunk) }
        return .result()
    }
}

@available(iOS 16.0, *)
struct MKeyShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: MKeyUnlockIntent(),
                    phrases: ["用 \(.applicationName) 解锁", "\(.applicationName) 解锁"],
                    shortTitle: "解锁",
                    systemImageName: "lock.open.fill")
        AppShortcut(intent: MKeyLockIntent(),
                    phrases: ["用 \(.applicationName) 锁车"],
                    shortTitle: "锁车",
                    systemImageName: "lock.fill")
        AppShortcut(intent: MKeyToggleIntent(),
                    phrases: ["用 \(.applicationName) 开关锁", "\(.applicationName) 切换开关锁"],
                    shortTitle: "开/锁切换",
                    systemImageName: "arrow.triangle.2.circlepath")
        AppShortcut(intent: MKeyTrunkIntent(),
                    phrases: ["用 \(.applicationName) 开尾箱"],
                    shortTitle: "开尾箱",
                    systemImageName: "car.side.rear.open")
    }
}

#endif