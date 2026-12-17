import SwiftUI

struct PkeView: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var ble: BLEKeyManager
    @ObservedObject private var geo = GeoFence.shared
    @Environment(\.dismiss) private var dismiss

    private var night: Bool { state.isNight }

    var body: some View {
        ZStack {
            MColor.bg(isNight: night).ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    nav
                    signalCard
                    calibrateCard
                    sliders
                    geoCard
                    nfcCard
                    rows
                    hint
                }
                .padding(.bottom, 30)
            }
        }
    }

    private var nav: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(MColor.text(night))
                    .frame(width: 30, height: 30)
                    .background(Circle().stroke(MColor.line(night), lineWidth: 1))
            }
            Spacer()
            Text("靠近解锁 · 远离上锁")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(MColor.text(night))
            Spacer()
            Color.clear.frame(width: 30, height: 30)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    private var signalCard: some View {
        MCard(night: night, padding: 18) {
            VStack(alignment: .leading, spacing: 0) {
                Text("PROXIMITY KEY")
                    .font(.system(size: 11, weight: .bold)).tracking(2)
                    .foregroundColor(MColor.sub(night))

                HStack(alignment: .firstTextBaseline) {
                    Text("\(ble.rssi)")
                        .font(.system(size: 34, weight: .bold))
                        .foregroundColor(MColor.text(night))
                    Text("dBm").font(.system(size: 14, weight: .semibold))
                        .foregroundColor(MColor.sub(night))
                    Spacer()
                    VStack(alignment: .trailing, spacing: 4) {
                        Text("约 \(String(format: "%.1f", state.pkeEngine.meters)) m")
                            .font(.system(size: 13)).foregroundColor(MColor.sub(night))
                        Text(ble.phase.rawValue)
                            .font(.system(size: 12)).foregroundColor(MColor.sub(night).opacity(0.8))
                    }
                }
                .padding(.top, 12)

                HStack {
                    Text(state.pkeEngine.stateText)
                        .font(.system(size: 11.5, weight: .semibold))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Capsule().fill(Color(hex: 0x37D67A).opacity(0.14)))
                        .foregroundColor(Color(hex: 0x9EE8BC))
                    Spacer()
                }
                .padding(.top, 12)
            }
        }
        .padding(.horizontal, 22)
    }

    private var sliders: some View {
        MCard(night: night, padding: 18) {
            VStack(spacing: 18) {
                sliderRow(title: "靠近到这个距离 → 解锁",
                          value: Binding(get: { state.unlockMeters },
                                         set: { v in state.setThresholds(unlock: v, lock: state.lockMeters) }),
                          range: 1...10, unit: "m")
                sliderRow(title: "离开超过这个距离 → 上锁",
                          value: Binding(get: { state.lockMeters },
                                         set: { v in state.setThresholds(unlock: state.unlockMeters, lock: v) }),
                          range: 6...30, unit: "m")
            }
        }
        .padding(.horizontal, 22)
    }

    // MARK: - 现场校准

    private var calibrateCard: some View {
        MCard(night: night, padding: 18) {
            VStack(alignment: .leading, spacing: 12) {
                Text("现场校准")
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundColor(MColor.text(night))
                Text(state.calibrateHint)
                    .font(.system(size: 11))
                    .lineSpacing(2)
                    .foregroundColor(state.calibrateStep == 3 ? MColor.blue : MColor.sub(night).opacity(0.9))

                HStack(spacing: 10) {
                    caliButton("这里解锁", "\(state.unlockThreshold) dBm") {
                        state.calibrateUnlock()
                        ble.pushModulePKE()
                    }
                    caliButton("这里上锁", "\(state.lockThreshold) dBm") {
                        state.calibrateLock()
                        ble.pushModulePKE()
                    }
                }

                HStack {
                    Text(state.calibrateNote.isEmpty
                         ? (state.calibrated ? "正在按校准值判断" : "还没校准，先按距离估算")
                         : state.calibrateNote)
                        .font(.system(size: 10.5))
                        .foregroundColor(MColor.sub(night))
                    Spacer()
                    if state.calibrated {
                        Button("恢复按距离") {
                            state.clearCalibration()
                            ble.pushModulePKE()
                        }
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(MColor.blue)
                    }
                }
            }
        }
        .padding(.horizontal, 22)
    }

    private func caliButton(_ title: String, _ value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Text(title).font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(MColor.text(night))
                Text(value).font(.system(size: 9.5))
                    .foregroundColor(MColor.sub(night))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 10)
                .fill(MColor.blue.opacity(0.16)))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(MColor.blue.opacity(0.35), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func sliderRow(title: String, value: Binding<Double>, range: ClosedRange<Double>, unit: String) -> some View {
        VStack(spacing: 9) {
            HStack {
                Text(title).font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(MColor.text(night).opacity(0.85))
                Spacer()
                Text("\(Int(value.wrappedValue)) \(unit)")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(MColor.text(night))
            }
            Slider(value: value, in: range, step: 1)
                .tint(MColor.blue)
        }
    }

    // MARK: - 地点规则

    private var geoCard: some View {
        MCard(night: night, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("到家 / 到公司 自动停止监听")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(MColor.text(night))
                        Text(state.geoPaused ? "当前在暂停区，监听已停" : geo.monitoredText)
                            .font(.system(size: 11))
                            .foregroundColor(MColor.sub(night))
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { state.geoPauseEnabled },
                        set: { on in
                            state.geoPauseEnabled = on
                            if on { GeoFence.shared.start() }
                        }))
                        .labelsHidden()
                        .tint(MColor.blue)
                }

                HStack(spacing: 10) {
                    geoButton("设为家", geo.homeText) { GeoFence.shared.markCurrent("home") }
                    geoButton("设为公司", geo.companyText) { GeoFence.shared.markCurrent("company") }
                }

                Text("按当前定位记录，进出 200 米范围时自动停/恢复监听。家里待着、上班坐着时不再耗电；被暂停后会记得，下次回来前先恢复。")
                    .font(.system(size: 10.5))
                    .lineSpacing(2)
                    .foregroundColor(MColor.sub(night).opacity(0.85))
            }
        }
        .padding(.horizontal, 22)
    }

    private func geoButton(_ title: String, _ value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Text(title).font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(MColor.text(night))
                Text(value).font(.system(size: 9.5))
                    .foregroundColor(MColor.sub(night))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 10)
                .fill(night ? Color.white.opacity(0.05) : Color.black.opacity(0.03)))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(MColor.line(night), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var rows: some View {
        MCard(night: night, padding: 0) {
            VStack(spacing: 0) {
                row("后台监听", ble.phase == .ready ? "已开启" : "未连接", good: ble.phase == .ready)
                Divider().background(MColor.line(night))
                row("只在车旁生效（避免误触）", "是", good: true)
                Divider().background(MColor.line(night))
                HStack {
                    Text("靠近解锁 / 远离上锁")
                        .font(.system(size: 14.5, weight: .medium))
                        .foregroundColor(MColor.text(night))
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { state.pkeEnabled },
                        set: { on in
                            state.setPke(on)
                            if on { ble.connectBest() } else { ble.setPKE(false, unlockRssi: PkeEngine.rssi(forMeters: state.unlockMeters), lockRssi: PkeEngine.rssi(forMeters: state.lockMeters)) }
                        }))
                        .labelsHidden()
                        .tint(MColor.blue)
                }
                .padding(.horizontal, 18).padding(.vertical, 14)
                Divider().background(MColor.line(night))
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("走远断开蓝牙就上锁")
                            .font(.system(size: 14.5, weight: .medium))
                            .foregroundColor(MColor.text(night))
                        Text("断开超过 12 秒判定离开，重连瞬间补发锁车")
                            .font(.system(size: 10.5))
                            .foregroundColor(MColor.sub(night))
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { state.lockOnDisconnect },
                        set: { on in state.setLockOnDisconnect(on) }))
                        .labelsHidden()
                        .tint(MColor.blue)
                }
                .padding(.horizontal, 18).padding(.vertical, 14)
            }
        }
        .padding(.horizontal, 22)
    }

    private func row(_ title: String, _ value: String, good: Bool) -> some View {
        HStack {
            Text(title).font(.system(size: 14.5, weight: .medium))
                .foregroundColor(MColor.text(night))
            Spacer()
            Text(value).font(.system(size: 13))
                .foregroundColor(good ? Color(hex: 0x37D67A) : MColor.sub(night))
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
    }

    // MARK: - NFC 贴纸

    private var nfcCard: some View {
        MCard(night: night, padding: 18) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "wave.3.right.circle.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(MColor.blue)
                    Text("NFC 贴纸")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundColor(MColor.text(night))
                }
                Text("iPhone 不能写贴纸（系统不给自签 App 开 NFC 写入权限），贴纸用安卓版 M KEY 写一张就好。iPhone 这边只要在「快捷指令 → 自动化 → NFC」里贴一下这张卡、动作选「解锁车辆」、关掉「运行前询问」。")
                    .font(.system(size: 11))
                    .lineSpacing(2.5)
                    .foregroundColor(MColor.sub(night).opacity(0.9))
                Text("贴纸坏了：在快捷指令里左滑删掉旧的那条自动化，拿新卡重新注册一次即可。贴纸里只有一句指令，App 不保存贴纸记录，所以没有需要清理的绑定。")
                    .font(.system(size: 11))
                    .lineSpacing(2.5)
                    .foregroundColor(MColor.sub(night).opacity(0.9))
                HStack(spacing: 10) {
                    Button {
                        UIApplication.shared.open(URL(string: "shortcuts://")!)
                    } label: {
                        Text("打开快捷指令")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(MColor.blue))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 22)
    }

    private var hint: some View {
        Text("信号强于 \(state.unlockThreshold) dBm 解锁，弱于 \(state.lockThreshold) dBm 上锁；相对靠近时最强的那格掉了 8 dB 也算走远。上锁阈值会自动比解锁低 6 dB，避免两条线贴在一起锁不上。")
            .font(.system(size: 11.5))
            .lineSpacing(3)
            .multilineTextAlignment(.center)
            .foregroundColor(MColor.sub(night).opacity(0.85))
            .padding(.horizontal, 34)
            .padding(.top, 4)
    }
}