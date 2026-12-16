import SwiftUI

struct MeView: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var ble: BLEKeyManager

    @State private var showPke = false
    @State private var showAbout = false
    @State private var showQuit = false
    @State private var showTire = false

    private var night: Bool { state.isNight }

    var body: some View {
        ZStack {
            MColor.bg(isNight: night).ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        MStripe()
                        Spacer()
                        Text(state.plate)
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 9).padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: 8).fill(MColor.card(night)))
                            .foregroundColor(MColor.text(night))
                    }
                    .padding(.top, 10)

                    Text(state.carName)
                        .font(.system(size: 26, weight: .bold))
                        .foregroundColor(MColor.text(night))

                    Text("已绑定本机 · 有效期内")
                        .font(.system(size: 12.5))
                        .foregroundColor(MColor.sub(night))

                    Button { state.tab = 2 } label: {
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 12).fill(MColor.blue.opacity(0.18)).frame(width: 44, height: 44)
                                Image(systemName: "car.side").foregroundColor(MColor.blueLight)
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text("蓝牙链路").font(.system(size: 14.5, weight: .semibold))
                                    .foregroundColor(MColor.text(night))
                                Text("\(ble.phase.rawValue) · \(ble.connectedName.isEmpty ? "未连接模块" : ble.connectedName)")
                                    .font(.system(size: 11.5))
                                    .foregroundColor(MColor.sub(night))
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(MColor.sub(night).opacity(0.5))
                        }
                        .padding(15)
                        .background(RoundedRectangle(cornerRadius: 16).fill(MColor.card(night))
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(MColor.line(night), lineWidth: 1)))
                    }
                    .buttonStyle(.plain)

                    MCard(night: night, padding: 0) {
                        VStack(spacing: 0) {
                            linkRow("蓝牙设备列表", "\(ble.devices.filter { $0.isKeyModule }.count) 台") {
                                state.tab = 2
                            }
                            divider
                            linkRow("后台监听（PKE 链路）",
                                    ble.phase == .ready ? "运行中" : "未连接",
                                    good: ble.phase == .ready) {
                                state.tab = 2
                            }
                            divider
                            linkRow("靠近解锁 / 远离上锁",
                                    state.pkeEnabled ? "已开启" : "已关闭",
                                    good: state.pkeEnabled) {
                                showPke = true
                            }
                            divider
                            linkRow("胎压记录", "\(state.tireSummary) kPa") {
                                showTire = true
                            }
                            divider
                            linkRow("界面主题", themeLabel) {
                                state.setTheme(nextTheme)
                                state.refreshWeather()
                            }
                            divider
                            row("当前外观", state.themeName)
                            divider
                            row("今天天气", state.weatherText.isEmpty ? "获取中…" : state.weatherText)
                            divider
                            linkRow("关于 M KEY", "1.0.0") { showAbout = true }
                        }
                    }

                    HStack(spacing: 10) {
                        MStripe()
                        Text("M KEY · BMW 手机车钥匙")
                            .font(.system(size: 11, weight: .semibold))
                            .tracking(1.5)
                            .foregroundColor(MColor.sub(night).opacity(0.8))
                    }
                    .padding(.top, 6)

                    Button { showQuit = true } label: {
                        HStack {
                            Text("退出 M KEY")
                                .font(.system(size: 14.5, weight: .semibold))
                                .foregroundColor(Color(hex: 0xE4002B))
                            Spacer()
                            Image(systemName: "power")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(Color(hex: 0xE4002B).opacity(0.8))
                        }
                        .padding(.horizontal, 18).padding(.vertical, 14)
                        .background(RoundedRectangle(cornerRadius: 14).fill(MColor.card(night))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(MColor.line(night), lineWidth: 1)))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 4)
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 30)
            }
        }
        .sheet(isPresented: $showPke) { PkeView() }
        .sheet(isPresented: $showTire) {
            TireEditView()
                .environmentObject(state)
                .environmentObject(ble)
        }
        .alert("退出 M KEY？", isPresented: $showQuit) {
            Button("取消", role: .cancel) { }
            Button("退出", role: .destructive) {
                KeepAlive.shared.stop()
                ble.disconnect()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { exit(0) }
            }
        } message: {
            Text("退出后靠近解锁会停止，需要重新打开 App 才能恢复。")
        }
        .alert("M KEY 1.0.0", isPresented: $showAbout) {
            Button("好", role: .cancel) { }
        } message: {
            Text("自己写的控车 App：直连车上 PhoneAsKey 模块（6E400001）。\n底盘 G28 · 325Li M 运动套装。")
        }
    }

    private var divider: some View { Divider().background(MColor.line(night)) }

    /// 点一下在 自动 → 白天 → 晚上 之间循环
    private var themeLabel: String {
        switch state.themeMode {
        case "day": return "白天（点我切）"
        case "night": return "晚上（点我切）"
        default: return "自动（点我切）"
        }
    }

    private var nextTheme: String {
        switch state.themeMode {
        case "auto": return "day"
        case "day": return "night"
        default: return "auto"
        }
    }

    private func row(_ title: String, _ value: String, good: Bool = false) -> some View {
        HStack {
            Text(title).font(.system(size: 14.5, weight: .medium))
                .foregroundColor(MColor.text(night))
            Spacer()
            Text(value).font(.system(size: 13))
                .foregroundColor(good ? Color(hex: 0x37D67A) : MColor.sub(night))
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
    }

    private func linkRow(_ title: String, _ value: String, good: Bool = false,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).font(.system(size: 14.5, weight: .medium))
                    .foregroundColor(MColor.text(night))
                Spacer()
                Text(value).font(.system(size: 13))
                    .foregroundColor(good ? Color(hex: 0x37D67A) : MColor.sub(night))
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(MColor.sub(night).opacity(0.5))
            }
            .padding(.horizontal, 18).padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}