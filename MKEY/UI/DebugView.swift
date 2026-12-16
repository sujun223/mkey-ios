import SwiftUI

/// 蓝牙调试页：这一版先用它验证「能不能连上模块、能不能开到锁」
struct DebugView: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var ble: BLEKeyManager

    private var night: Bool { state.isNight }

    var body: some View {
        ZStack {
            MColor.bg(isNight: night).ignoresSafeArea()

            VStack(spacing: 0) {
                HStack {
                    Text("蓝牙链路")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(MColor.text(night))
                    Spacer()
                    Button {
                        ble.startScan()
                    } label: {
                        Text("扫描").font(.system(size: 13, weight: .semibold))
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(Capsule().fill(MColor.blue))
                            .foregroundColor(.white)
                    }
                }
                .padding(.horizontal, 22).padding(.top, 10)

                HStack(spacing: 8) {
                    infoChip("状态", ble.phase.rawValue)
                    infoChip("RSSI", "\(ble.rssi)")
                    infoChip("随机码", ble.randkey.isEmpty ? "—" : ble.randkey)
                    infoChip("版本", Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?")
                }
                .padding(.horizontal, 22).padding(.top, 12)

                List {
                    Section {
                        if ble.phase == .ready {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(ble.connectedName.isEmpty ? "钥匙模块" : ble.connectedName)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(MColor.blue)
                                    Text("已连接 · 模块连着时不广播，附近列表里看不到是正常的")
                                        .font(.system(size: 11))
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                Button("断开") { ble.disconnect() }
                                    .font(.system(size: 12, weight: .semibold))
                            }
                            .listRowBackground(MColor.card(night))
                        } else {
                            Button {
                                ble.connectKnown()
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("连接上次的钥匙模块")
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundColor(MColor.text(night))
                                        Text("不用等扫描，直接走系统缓存重连")
                                            .font(.system(size: 11))
                                            .foregroundColor(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "arrow.clockwise")
                                        .foregroundColor(MColor.blue)
                                }
                            }
                            .listRowBackground(MColor.card(night))
                        }
                    } header: {
                        Text("当前链路").foregroundColor(MColor.sub(night))
                    }

                    Section {
                        if ble.devices.isEmpty {
                            Text("还没扫到设备。车通电、离车近一点，手机蓝牙打开。")
                                .font(.system(size: 13))
                                .foregroundColor(.secondary)
                                .listRowBackground(Color.clear)
                        }
                        ForEach(ble.devices) { d in
                            Button {
                                ble.connect(d)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(d.name)
                                            .font(.system(size: 14, weight: d.isKeyModule ? .semibold : .regular))
                                            .foregroundColor(d.isKeyModule ? MColor.blue : MColor.text(night))
                                        Text(d.isKeyModule ? "钥匙模块" : "其它设备")
                                            .font(.system(size: 11))
                                            .foregroundColor(.secondary)
                                    }
                                    Spacer()
                                    Text("\(d.rssi)")
                                        .font(.system(size: 12, design: .monospaced))
                                        .foregroundColor(.secondary)
                                }
                            }
                            .listRowBackground(MColor.card(night))
                        }
                    } header: {
                        Text("附近设备").foregroundColor(MColor.sub(night))
                    }

                    Section {
                        Button("解锁") { ble.send(.unlock) }
                        Button("上锁") { ble.send(.lock) }
                        Button("尾箱") { ble.send(.trunk) }
                        Button("寻车") { ble.send(.find) }
                        Button("查询 PKE") { ble.queryPKE() }
                        Button("断开") { ble.disconnect() }
                    } header: {
                        Text("手动测试").foregroundColor(MColor.sub(night))
                    }
                    .listRowBackground(MColor.card(night))

                    Section {
                        ForEach(Array(ble.logs.suffix(80).enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundColor(MColor.text(night).opacity(0.75))
                        }
                    } header: {
                        Text("日志").foregroundColor(MColor.sub(night))
                    }
                    .listRowBackground(MColor.card(night))
                }
                .listStyle(.plain)
            }
        }
    }

    private func infoChip(_ k: String, _ v: String) -> some View {
        HStack(spacing: 6) {
            Text(k).font(.system(size: 11)).foregroundColor(MColor.sub(night))
            Text(v).font(.system(size: 11.5, weight: .semibold)).foregroundColor(MColor.text(night))
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(MColor.card(night)))
    }
}