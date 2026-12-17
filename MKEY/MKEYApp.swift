import SwiftUI
import UIKit

@main
struct MKEYApp: App {
    @StateObject private var state = AppState()
    @StateObject private var ble = BLEKeyManager.shared

    init() {
        // 深色/浅色由 App 自己按时间切，不用系统外观
        UITableView.appearance().backgroundColor = .clear
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(state)
                .environmentObject(ble)
                .preferredColorScheme(state.isNight ? .dark : .light)
                .onOpenURL { url in
                    // NFC 贴纸 / 快捷指令：mkey://unlock | mkey://lock | mkey://trunk
                    guard url.scheme?.lowercased() == "mkey" else { return }
                    let host = (url.host ?? url.path).lowercased()
                    switch host {
                    case "unlock", "open": ble.triggerFromTag(.unlock)
                    case "lock":           ble.triggerFromTag(.lock)
                    case "trunk":          ble.triggerFromTag(.trunk)
                    default: break
                    }
                }
                .onAppear {
                    ble.bind(state: state)
                    state.pkeEngine.onAction = { cmd in
                        let m = String(format: "%.1f", state.pkeEngine.meters)
                        ble.log("判定 \(cmd.title)：\(m) m / \(ble.rssi) dBm")
                        ble.send(cmd)
                    }
                    ble.start()

                    // 蓝牙连上车的那一刻，把手机坐标记成「车辆停放位置」
                    ParkSpot.shared.bind(ble)

                    // 到家 / 到公司 → 暂停监听；离开 → 自动恢复
                    GeoFence.shared.onEnterZone = {
                        guard state.geoPauseEnabled, state.pkeEnabled else { return }
                        state.geoPaused = true
                        state.setPke(false)
                        ble.disconnect()
                    }
                    GeoFence.shared.onExitZone = {
                        guard state.geoPauseEnabled, state.geoPaused else { return }
                        state.geoPaused = false
                        state.setPke(true)
                        ble.connectKnown()
                    }
                    GeoFence.shared.start()

                    // 上次是开着监听的：把静音保活接上
                    if state.pkeEnabled { KeepAlive.shared.start() }

                    // 取当天天气，车模背景跟着晴/阴/雨变
                    state.refreshWeather()
                }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        TabView(selection: $state.tab) {
            CarView().tabItem {
                Label("车辆", systemImage: "car.fill")
            }.tag(0)

            LocationView().tabItem {
                Label("位置", systemImage: "location.fill")
            }.tag(1)

            DebugView().tabItem {
                Label("蓝牙", systemImage: "dot.radiowaves.left.and.right")
            }.tag(2)

            MeView().tabItem {
                Label("我的", systemImage: "person.fill")
            }.tag(3)
        }
        .accentColor(MColor.blue)
    }
}

/// 位置页见 UI/LocationView.swift