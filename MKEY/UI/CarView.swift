import SwiftUI

struct CarView: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var ble: BLEKeyManager
    @State private var showPke = false
    @State private var toast: String?

    private var night: Bool { state.isNight }

    var body: some View {
        ZStack {
            MColor.bg(isNight: night).ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    hero
                    colors
                    chips
                    actions
                    quad
                    pkeCard
                    Spacer(minLength: 20)
                }
            }

            if let toast {
                VStack {
                    Text(toast)
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(Capsule().fill(Color.black.opacity(0.82)))
                        .foregroundColor(.white)
                        .padding(.top, 6)
                    Spacer()
                }
                .transition(.opacity)
                .allowsHitTesting(false)
            }
        }
        .sheet(isPresented: $showPke) { PkeView() }
    }

    // MARK: - 头部

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                MStripe()
                Spacer()
                Text(state.plate)
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 8).fill(night ? Color(hex: 0x1B2430) : .white)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(MColor.line(night), lineWidth: 1)))
                    .foregroundColor(MColor.text(night))
            }
            .padding(.horizontal, 26)
            .padding(.top, 8)

            Text("M Y   B M W")
                .font(.system(size: 11, weight: .semibold))
                .tracking(3.4)
                .foregroundColor(MColor.sub(night))
                .padding(.horizontal, 26)
                .padding(.top, 18)

            Text(state.carName)
                .font(.system(size: 26, weight: .bold))
                .foregroundColor(MColor.text(night))
                .padding(.horizontal, 26)
                .padding(.top, 8)

            Text("\(ble.phase.rawValue) · 信号 \(ble.rssi) dBm · 更新于 \(state.clockText)")
                .font(.system(size: 12.5))
                .foregroundColor(MColor.sub(night))
                .padding(.horizontal, 26)
                .padding(.top, 7)
        }
    }

    // MARK: - 车图

    private var hero: some View {
        ZStack {
            Image("garage_\(night ? "dark" : "light")")
                .resizable()
                .scaledToFill()
                .frame(height: 210)
                .clipped()
                .opacity(night ? 1 : 0.95)
                .mask(
                    LinearGradient(colors: [.clear, .black, .black, .clear],
                                   startPoint: .top, endPoint: .bottom)
                )

            Image(state.paint.image)
                .resizable()
                .scaledToFit()
                .frame(width: 340)
                .shadow(color: .black.opacity(0.55), radius: 18, x: 0, y: 16)
        }
        .frame(height: 232)
        .padding(.top, 6)
    }

    // MARK: - 颜色

    private var colors: some View {
        HStack(spacing: 14) {
            ForEach(CarPaint.all) { p in
                Button {
                    withAnimation(.easeOut(duration: 0.2)) { state.paintIndex = p.id }
                } label: {
                    Circle()
                        .fill(p.swatch)
                        .frame(width: 22, height: 22)
                        .overlay(Circle().stroke(Color.white.opacity(night ? 0.25 : 0.5), lineWidth: 1))
                        .overlay(
                            Circle()
                                .stroke(state.paintIndex == p.id ? MColor.blue : .clear, lineWidth: 2)
                                .padding(-3)
                        )
                }
            }
            Spacer()
        }
        .padding(.horizontal, 26)
        .padding(.top, 8)
    }

    private var chips: some View {
        HStack(spacing: 8) {
            chip(state.isUnlocked ? "已解锁" : "已上锁", color: state.isUnlocked ? MColor.m3 : Color(hex: 0x37D67A))
            chip("电压 15.0V", color: MColor.blueLight)
            chip("里程 58 240 km", color: nil)
        }
        .padding(.horizontal, 26)
        .padding(.top, 14)
    }

    private func chip(_ text: String, color: Color?) -> some View {
        HStack(spacing: 7) {
            if let color {
                Circle().fill(color).frame(width: 6, height: 6)
            }
            Text(text).font(.system(size: 12.5, weight: .semibold))
        }
        .foregroundColor(MColor.text(night).opacity(0.85))
        .padding(.horizontal, 11).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 9).fill(night ? Color.white.opacity(0.05) : .white)
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(MColor.line(night), lineWidth: 1)))
    }

    // MARK: - 开锁 / 上锁

    private var actions: some View {
        HStack(spacing: 12) {
            Button {
                show("正在解锁…")
                ble.send(.unlock) { ok in
                    if ok { state.isUnlocked = true; show("已发送解锁") }
                    else { show("链路未就绪，正在重连并补发") }
                }
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "lock.open.fill").font(.system(size: 17))
                    Text("解锁").font(.system(size: 16.5, weight: .semibold))
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity).frame(height: 60)
                .background(RoundedRectangle(cornerRadius: 16).fill(
                    LinearGradient(colors: [Color(hex: 0x2F80E8), Color(hex: 0x1C63CB)],
                                   startPoint: .top, endPoint: .bottom)))
                .shadow(color: MColor.blue.opacity(0.35), radius: 14, x: 0, y: 8)
            }

            Button {
                show("正在上锁…")
                ble.send(.lock) { ok in
                    if ok { state.isUnlocked = false; show("已发送上锁") }
                    else { show("链路未就绪，正在重连并补发") }
                }
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "lock.fill").font(.system(size: 17))
                    Text("上锁").font(.system(size: 16.5, weight: .semibold))
                }
                .foregroundColor(MColor.text(night))
                .frame(maxWidth: .infinity).frame(height: 60)
                .background(RoundedRectangle(cornerRadius: 16)
                    .fill(night ? Color(hex: 0x161D26) : .white)
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(MColor.line(night), lineWidth: 1)))
            }
        }
        .padding(.horizontal, 26)
        .padding(.top, 18)
    }

    // MARK: - 四宫格

    private var quad: some View {
        HStack(spacing: 10) {
            qButton("尾箱", "shippingbox", .trunk)
            qButton("寻车", "bolt.fill", .find)
            qButton("空调", "snowflake", nil)
            qButton("车窗", "square.grid.3x3", nil)
        }
        .padding(.horizontal, 26)
        .padding(.top, 16)
    }

    private func qButton(_ title: String, _ icon: String, _ cmd: CarCommand?) -> some View {
        Button {
            if let cmd {
                show("正在发送\(title)…")
                ble.send(cmd) { ok in
                    show(ok ? "\(title) 已发送" : "链路未就绪，正在重连并补发")
                }
            } else { show("\(title) 后续版本接入") }
        } label: {
            VStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 20, weight: .light))
                Text(title).font(.system(size: 11.5))
            }
            .foregroundColor(MColor.text(night).opacity(0.8))
            .frame(maxWidth: .infinity).frame(height: 76)
            .background(RoundedRectangle(cornerRadius: 14)
                .fill(night ? Color(hex: 0x121821) : .white)
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(MColor.line(night), lineWidth: 1)))
        }
    }

    // MARK: - 靠近解锁卡

    private var pkeCard: some View {
        Button { showPke = true } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11)
                        .fill(MColor.blueLight.opacity(0.16))
                        .frame(width: 38, height: 38)
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(MColor.blueLight)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("靠近解锁 / 远离上锁")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundColor(MColor.text(night))
                    Text(state.pkeEnabled
                         ? "监听中 · 信号 \(ble.rssi) dBm · 约 \(String(format: "%.1f", state.pkeEngine.meters)) m"
                         : "已关闭 · 点这里设置距离")
                        .font(.system(size: 11.5))
                        .foregroundColor(MColor.sub(night))
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { state.pkeEnabled },
                    set: { on in
                        state.setPke(on)
                        if on { ble.connectBest() }
                        else { ble.setPKE(false, unlockRssi: -65, lockRssi: -80) }
                    }))
                    .labelsHidden()
                    .tint(MColor.blue)
            }
            .padding(15)
            .background(RoundedRectangle(cornerRadius: 16)
                .fill(LinearGradient(colors: [MColor.blue.opacity(0.16), MColor.card(night)],
                                     startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 16)
                    .stroke(MColor.blueLight.opacity(0.28), lineWidth: 1)))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 26)
        .padding(.top, 16)
    }

    private func show(_ s: String) {
        withAnimation { toast = s }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            withAnimation { toast = nil }
        }
    }
}