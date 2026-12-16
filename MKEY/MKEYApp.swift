import SwiftUI
import UIKit

@main
struct MKEYApp: App {
    @StateObject private var state = AppState()
    @StateObject private var ble = BLEKeyManager()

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
                .onAppear {
                    ble.bind(state: state)
                    state.pkeEngine.onAction = { cmd in
                        ble.send(cmd)
                    }
                    ble.start()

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

/// 位置页先留占位：这一版只把蓝牙控车 + 靠近解锁跑通
struct LocationView: View {
    var body: some View {
        ZStack {
            MColor.bg(isNight: false).ignoresSafeArea()
            VStack(spacing: 12) {
                Image(systemName: "location.slash")
                    .font(.system(size: 40, weight: .light))
                    .foregroundColor(.secondary)
                Text("位置功能后续版本接入")
                    .font(.system(size: 15))
                    .foregroundColor(.secondary)
            }
        }
    }
}