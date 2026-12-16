import SwiftUI

/// 俯视车辆页：主页面车模区域上滑进入，下滑返回
struct TopDownView: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var ble: BLEKeyManager
    var onClose: () -> Void

    @State private var toast: String?
    @State private var showTireEdit = false

    private var night: Bool { state.isNight }

    var body: some View {
        ZStack {
            MColor.bg(isNight: night).ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    carBlock
                    suggestBar
                    quickRow
                    secondaryRow
                    hint
                }
                .padding(.bottom, 26)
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
        .sheet(isPresented: $showTireEdit) { TireEditView() }
    }

    // MARK: - 头部

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                MStripe()
                Spacer()
                Button { onClose() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(MColor.sub(night))
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(night ? Color.white.opacity(0.07) : Color.black.opacity(0.05)))
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 6)

            Text("M Y   B M W")
                .font(.system(size: 11, weight: .semibold))
                .tracking(3.4)
                .foregroundColor(MColor.sub(night))
                .padding(.top, 14)

            Text(state.carName)
                .font(.system(size: 24, weight: .bold))
                .foregroundColor(MColor.text(night))
                .padding(.top, 6)

            Text("\(ble.phase.rawValue) · 信号 \(ble.rssi) dBm · 更新于 \(state.clockText)")
                .font(.system(size: 12))
                .foregroundColor(MColor.sub(night))
                .padding(.top, 6)
        }
        .padding(.horizontal, 24)
    }

    // MARK: - 俯视车模 + 四轮胎压

    private var carBlock: some View {
        let carH: CGFloat = 352
        let carW: CGFloat = carH * (640.0 / 1200.0)

        return HStack(alignment: .center, spacing: 4) {
            VStack(alignment: .trailing, spacing: 0) {
                tireCell("前左", state.tireFL, trailing: true).padding(.top, 26)
                Spacer(minLength: 0)
                tireCell("后左", state.tireRL, trailing: true).padding(.bottom, 40)
            }
            .frame(maxWidth: .infinity)

            ZStack {
                Ellipse()
                    .fill(RadialGradient(colors: [MColor.blue.opacity(night ? 0.26 : 0.14), .clear],
                                         center: .center, startRadius: 10, endRadius: carW * 0.95))
                    .frame(width: carW * 1.9, height: carH * 0.92)
                    .blur(radius: 12)

                Image(state.paint.topImage)
                    .resizable()
                    .scaledToFit()
                    .frame(width: carW, height: carH)
                    .shadow(color: .black.opacity(night ? 0.5 : 0.18), radius: 16, x: 0, y: 8)
            }
            .frame(width: carW + 16, height: carH)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 14)
                    .onEnded { v in
                        if v.translation.height > 90 { onClose() }
                    }
            )

            VStack(alignment: .leading, spacing: 0) {
                tireCell("前右", state.tireFR, trailing: false).padding(.top, 26)
                Spacer(minLength: 0)
                tireCell("后右", state.tireRR, trailing: false).padding(.bottom, 40)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .frame(height: carH + 10)
    }

    private func tireCell(_ name: String, _ value: Int, trailing: Bool) -> some View {
        VStack(alignment: trailing ? .trailing : .leading, spacing: 1) {
            Text(name)
                .font(.system(size: 11))
                .foregroundColor(MColor.sub(night))
            Text("\(value)")
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .foregroundColor(MColor.text(night))
                .monospacedDigit()
            Text("kPa")
                .font(.system(size: 10.5))
                .foregroundColor(MColor.sub(night).opacity(0.85))
        }
    }

    // MARK: - 胎压建议条

    private var suggestBar: some View {
        Button { showTireEdit = true } label: {
            HStack(spacing: 6) {
                Text("冷胎压建议  前 240 / 后 260 kPa")
                Text("·")
                Text(state.tireStamp)
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 10, weight: .semibold))
            }
            .font(.system(size: 11.5))
            .foregroundColor(MColor.sub(night))
            .padding(.horizontal, 15).padding(.vertical, 9)
            .background(Capsule().fill(night ? Color.white.opacity(0.06) : Color.black.opacity(0.045)))
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.top, 6)
    }

    // MARK: - 快捷控制

    private var quickRow: some View {
        HStack(spacing: 6) {
            circle("解锁", "lock.open.fill", highlighted: state.isUnlocked) {
                ping("正在解锁…")
                ble.send(.unlock) { ok in
                    if ok { state.isUnlocked = true; ping("已发送解锁") }
                    else { ping("链路未就绪，正在重连并补发") }
                }
            }
            circle("上锁", "lock.fill", highlighted: !state.isUnlocked) {
                ping("正在上锁…")
                ble.send(.lock) { ok in
                    if ok { state.isUnlocked = false; ping("已发送上锁") }
                    else { ping("链路未就绪，正在重连并补发") }
                }
            }
            circle("尾箱", "shippingbox") {
                ping("正在发送尾箱…")
                ble.send(.trunk) { ok in ping(ok ? "尾箱 已发送" : "链路未就绪，正在重连并补发") }
            }
            circle("寻车", "bolt.fill") {
                ping("正在发送寻车…")
                ble.send(.find) { ok in ping(ok ? "寻车 已发送" : "链路未就绪，正在重连并补发") }
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 22)
    }

    private var secondaryRow: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                circle("启动", "power", highlighted: false, dimmed: true) { ping("启动需原厂车联网，暂未接入") }
                circle("车窗", "rectangle.split.3x1", highlighted: false, dimmed: true) { ping("车窗需原厂车联网，暂未接入") }
                circle("空调", "snowflake", highlighted: false, dimmed: true) { ping("空调需原厂车联网，暂未接入") }
                circle("更多", "ellipsis", highlighted: false, dimmed: true) { ping("后续版本接入") }
            }
            .padding(.horizontal, 18)

            Text("启动 / 车窗 / 空调 需原厂车联网，当前版本未接入")
                .font(.system(size: 10.5))
                .foregroundColor(MColor.sub(night).opacity(0.7))
        }
        .padding(.top, 18)
    }

    private func circle(_ title: String, _ icon: String,
                        highlighted: Bool = false, dimmed: Bool = false,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 7) {
                ZStack {
                    Circle()
                        .fill(highlighted
                              ? AnyShapeStyle(LinearGradient(colors: [Color(hex: 0x2F80E8), Color(hex: 0x1C63CB)],
                                                             startPoint: .top, endPoint: .bottom))
                              : AnyShapeStyle(dimmed
                                              ? (night ? Color.white.opacity(0.03) : Color.black.opacity(0.03))
                                              : (night ? Color(hex: 0x161D26) : Color.white)))
                        .overlay(Circle().stroke(highlighted ? Color.clear : MColor.line(night), lineWidth: 1))
                        .frame(width: 54, height: 54)
                        .shadow(color: highlighted ? MColor.blue.opacity(0.35) : .clear, radius: 12, x: 0, y: 6)

                    Image(systemName: icon)
                        .font(.system(size: 18, weight: .regular))
                        .foregroundColor(highlighted ? .white : MColor.text(night).opacity(dimmed ? 0.3 : 0.85))
                }
                Text(title)
                    .font(.system(size: 11.5))
                    .foregroundColor(MColor.text(night).opacity(dimmed ? 0.32 : 0.85))
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.2), value: highlighted)
    }

    private var hint: some View {
        HStack(spacing: 5) {
            Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
            Text("下滑返回车辆页")
        }
        .font(.system(size: 11))
        .foregroundColor(MColor.sub(night).opacity(0.65))
        .frame(maxWidth: .infinity)
        .padding(.top, 18)
    }

    private func ping(_ s: String) {
        withAnimation { toast = s }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            withAnimation { toast = nil }
        }
    }
}

/// 手动录入四轮胎压（当前没接 OBD / 车联网，数值以记录为准）
struct TireEditView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var fl = ""
    @State private var fr = ""
    @State private var rl = ""
    @State private var rr = ""

    private var night: Bool { state.isNight }

    var body: some View {
        ZStack {
            MColor.bg(isNight: night).ignoresSafeArea()

            VStack(alignment: .leading, spacing: 14) {
                Text("记录四轮胎压")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(MColor.text(night))
                    .padding(.top, 12)

                Text("当前版本没有读取车辆数据的通道，这里填你从车机或充气泵上看到的值，俯视图会显示这份记录。")
                    .font(.system(size: 12))
                    .foregroundColor(MColor.sub(night))

                MCard(night: night, padding: 0) {
                    VStack(spacing: 0) {
                        field("前左", $fl)
                        Divider().background(MColor.line(night))
                        field("前右", $fr)
                        Divider().background(MColor.line(night))
                        field("后左", $rl)
                        Divider().background(MColor.line(night))
                        field("后右", $rr)
                    }
                }

                Text("冷胎压建议：前 240 kPa / 后 260 kPa")
                    .font(.system(size: 11.5))
                    .foregroundColor(MColor.sub(night))

                Button {
                    state.saveTires(Int(fl) ?? state.tireFL,
                                    Int(fr) ?? state.tireFR,
                                    Int(rl) ?? state.tireRL,
                                    Int(rr) ?? state.tireRR)
                    dismiss()
                } label: {
                    Text("保存")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity).frame(height: 52)
                        .background(RoundedRectangle(cornerRadius: 15)
                            .fill(LinearGradient(colors: [Color(hex: 0x2F80E8), Color(hex: 0x1C63CB)],
                                                 startPoint: .top, endPoint: .bottom)))
                }
                .buttonStyle(.plain)
                .padding(.top, 4)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 22)
        }
        .onAppear {
            fl = "\(state.tireFL)"; fr = "\(state.tireFR)"
            rl = "\(state.tireRL)"; rr = "\(state.tireRR)"
        }
    }

    private func field(_ title: String, _ text: Binding<String>) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 14.5, weight: .medium))
                .foregroundColor(MColor.text(night))
            Spacer()
            TextField("", text: text)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .foregroundColor(MColor.text(night))
                .frame(width: 90)
            Text("kPa")
                .font(.system(size: 12))
                .foregroundColor(MColor.sub(night))
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
    }
}