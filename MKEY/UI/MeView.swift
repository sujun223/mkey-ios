import SwiftUI

struct MeView: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var ble: BLEKeyManager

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

                    MCard(night: night) {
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
                        }
                    }

                    MCard(night: night, padding: 0) {
                        VStack(spacing: 0) {
                            row("设备列表", "\(ble.devices.filter { $0.isKeyModule }.count) 台")
                            divider
                            row("靠近解锁 / 远离上锁", state.pkeEnabled ? "已开启" : "已关闭",
                                good: state.pkeEnabled)
                            divider
                            row("界面主题", "跟随时间")
                            divider
                            row("当前外观", state.themeName)
                            divider
                            row("关于 M KEY", "1.0.0")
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
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 30)
            }
        }
    }

    private var divider: some View { Divider().background(MColor.line(night)) }

    private func row(_ title: String, _ value: String, good: Bool = false) -> some View {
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
    }
}