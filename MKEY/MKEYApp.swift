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