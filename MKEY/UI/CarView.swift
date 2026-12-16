import SwiftUI
import UIKit

struct CarView: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var ble: BLEKeyManager
    @State private var showPke = false
    @State private var toast: String?
    @State private var showTopDown = false

    private var night: Bool { state.isNight }

    // 车模与接地面的几何常量
    private static let heroH: CGFloat = 238
    private static let carW: CGFloat = 340
    private static let groundY: CGFloat = 214      // 接地面（hero 内坐标）
    private static let carPadRatio: CGFloat = 0.165 // 车图底部透明留白占高度的比例

    var body: some View {
        ZStack {
            MColor.bg(isNight: night).ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    hero
                    colors
                    topHint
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
        .fullScreenCover(isPresented: $showTopDown) {
            TopDownView(onClose: { showTopDown = false })
                .environmentObject(state)
                .environmentObject(ble)
        }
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
        GeometryReader { geo in
            let w = geo.size.width
            let carH = Self.carW * 0.5
            // 车图内容底部对齐接地面：把底部透明留白补回来，车就不会飘
            let carTop = Self.groundY - carH * (1 - Self.carPadRatio)
            ZStack(alignment: .topLeading) {
                // 实景背景：只加边缘羽化 + 轻微压角，照片保持通透
                Image(state.bgName)
                    .resizable()
                    .scaledToFill()
                    .frame(width: w, height: Self.heroH)
                    .blur(radius: 0.8)
                    .clipped()
                    .overlay(bgTint)
                    .mask(bgFeather)

                weatherAnimation
                    .frame(width: w, height: Self.heroH)
                    .mask(bgFeather)

                // 地面暖光池（开灯时才有）
                if state.isUnlocked {
                    Ellipse()
                        .fill(RadialGradient(colors: [Color(hex: 0xFFE9C0).opacity(night ? 0.40 : 0.18), .clear],
                                             center: .center, startRadius: 2, endRadius: 130))
                        .frame(width: 300, height: 76)
                        .position(x: w * 0.5 - 62, y: Self.groundY - 18)
                        .blendMode(.screen)
                        .allowsHitTesting(false)
                }

                contactShadow(width: w)

                // 地面倒影：车模翻转、压暗、向下渐隐，做出抛光地面的质感
                Image(state.paint.image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: Self.carW)
                    .scaleEffect(y: -1)
                    .opacity(night ? 0.26 : 0.16)
                    .blur(radius: 2.5)
                    .mask(LinearGradient(colors: [.white, .clear],
                                         startPoint: .top, endPoint: .bottom))
                    .offset(x: (w - Self.carW) / 2, y: Self.groundY - carH * Self.carPadRatio)

                Image(state.paint.image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: Self.carW)
                    .overlay(headlightOverlay)
                    .offset(x: (w - Self.carW) / 2, y: carTop)
            }
            .frame(width: w, height: Self.heroH)
            .contentShape(Rectangle())
            // 用 highPriorityGesture，否则竖向拖动会被外层 ScrollView 抢走，上滑进不去俯视图
            .highPriorityGesture(
                DragGesture(minimumDistance: 12)
                    .onEnded { v in
                        if v.translation.height < -40, abs(v.translation.width) < 90 {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            withAnimation(.easeOut(duration: 0.2)) { showTopDown = true }
                        }
                    }
            )
        }
        .frame(height: Self.heroH + 6)
        .padding(.top, 6)
    }

    /// 轻微主题蒙版：只压一点色温 + 收个角，照片本体不动
    private var bgTint: some View {
        ZStack {
            (night ? Color.black : Color.white).opacity(night ? 0.10 : 0.05)
            RadialGradient(colors: [.clear, Color.black.opacity(night ? 0.45 : 0.16)],
                           center: .center, startRadius: 100, endRadius: 330)
        }
        .allowsHitTesting(false)
    }

    /// 上下羽化，让照片自然过渡进页面底色，不再是硬邦邦的一条横幅
    private var bgFeather: LinearGradient {
        LinearGradient(stops: [
            .init(color: .clear, location: 0.00),
            .init(color: .black, location: 0.12),
            .init(color: .black, location: 0.92),
            .init(color: .clear, location: 1.00)
        ], startPoint: .top, endPoint: .bottom)
    }

    /// 接地阴影：环境软阴影 + 贴地硬阴影 + 轮胎暗斑，车才像压在地上
    private func contactShadow(width: CGFloat) -> some View {
        ZStack {
            Ellipse()
                .fill(Color.black.opacity(0.26))
                .frame(width: Self.carW * 0.95, height: 30)
                .blur(radius: 18)
                .position(x: width * 0.5, y: Self.groundY - 12)
            Ellipse()
                .fill(Color.black.opacity(0.5))
                .frame(width: Self.carW * 0.80, height: 13)
                .blur(radius: 7)
                .position(x: width * 0.5, y: Self.groundY - 2)
            HStack(spacing: Self.carW * 0.42) {
                Ellipse().fill(Color.black.opacity(0.55)).frame(width: 66, height: 9).blur(radius: 5)
                Ellipse().fill(Color.black.opacity(0.55)).frame(width: 66, height: 9).blur(radius: 5)
            }
            .position(x: width * 0.5, y: Self.groundY - 3)
        }
        .allowsHitTesting(false)
    }

    /// 大灯：解锁/启动时亮，上锁时灭
    @ViewBuilder
    private var headlightOverlay: some View {
        if state.isUnlocked {
            ZStack {
                RadialGradient(colors: [Color(hex: 0xFFF4DA).opacity(0.55), .clear],
                               center: .center, startRadius: 4, endRadius: 74)
                    .frame(width: 160, height: 118)
                    .offset(x: -52, y: -6)
                    .blendMode(.screen)
                Circle().fill(Color.white).frame(width: 13).blur(radius: 3.5)
                    .offset(x: -74, y: -8)
                Circle().fill(Color.white.opacity(0.85)).frame(width: 9).blur(radius: 2.5)
                    .offset(x: -46, y: -6)
            }
            .allowsHitTesting(false)
            .transaction { $0.animation = nil }
        }
    }

    /// 动态天气层：雨丝下落、雪点飘、夜里星星闪；晴天什么都不画
    @ViewBuilder
    private var weatherAnimation: some View {
        switch state.weatherEffect {
        case "rain":
            TimelineView(.animation(minimumInterval: 1.0 / 26.0)) { ctx in
                Canvas { g, size in
                    WeatherDraw.rain(g, size, ctx.date.timeIntervalSinceReferenceDate)
                }
            }
            .allowsHitTesting(false)

        case "snow":
            TimelineView(.animation(minimumInterval: 1.0 / 14.0)) { ctx in
                Canvas { g, size in
                    WeatherDraw.snow(g, size, ctx.date.timeIntervalSinceReferenceDate)
                }
            }
            .allowsHitTesting(false)

        default:
            if night {
                TimelineView(.animation(minimumInterval: 1.0 / 8.0)) { ctx in
                    Canvas { g, size in
                        WeatherDraw.stars(g, size, ctx.date.timeIntervalSinceReferenceDate)
                    }
                }
                .allowsHitTesting(false)
            }
        }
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

    /// 上滑入口：点也行、往上拖也行
    private var topHint: some View {
        Button {
            withAnimation(.easeOut(duration: 0.2)) { showTopDown = true }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "chevron.up").font(.system(size: 9, weight: .bold))
                Text("上滑查看胎压与快捷控制")
            }
            .font(.system(size: 11))
            .foregroundColor(MColor.sub(night).opacity(0.85))
            .frame(maxWidth: .infinity, alignment: .center)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .highPriorityGesture(
            DragGesture(minimumDistance: 12)
                .onEnded { v in
                    if v.translation.height < -40, abs(v.translation.width) < 90 {
                        withAnimation(.easeOut(duration: 0.2)) { showTopDown = true }
                    }
                }
        )
        .padding(.top, 10)
        .padding(.horizontal, 26)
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
            actionButton(title: "解锁", icon: "lock.open.fill", active: state.isUnlocked) {
                show("正在解锁…")
                ble.send(.unlock) { ok in
                    if ok { state.isUnlocked = true; show("已发送解锁") }
                    else { show("链路未就绪，正在重连并补发") }
                }
            }
            actionButton(title: "上锁", icon: "lock.fill", active: !state.isUnlocked) {
                show("正在上锁…")
                ble.send(.lock) { ok in
                    if ok { state.isUnlocked = false; show("已发送上锁") }
                    else { show("链路未就绪，正在重连并补发") }
                }
            }
        }
        .padding(.horizontal, 26)
        .padding(.top, 18)
    }

    /// 当前状态的那个键亮蓝，另一个退回描边，一眼就知道车是开是锁
    private func actionButton(title: String, icon: String, active: Bool,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: icon).font(.system(size: 17))
                Text(title).font(.system(size: 16.5, weight: .semibold))
            }
            .foregroundColor(active ? .white : MColor.text(night))
            .frame(maxWidth: .infinity).frame(height: 60)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(active
                          ? AnyShapeStyle(LinearGradient(colors: [Color(hex: 0x2F80E8), Color(hex: 0x1C63CB)],
                                                         startPoint: .top, endPoint: .bottom))
                          : AnyShapeStyle(night ? Color(hex: 0x161D26) : Color.white))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16)
                            .stroke(active ? Color.clear : MColor.line(night), lineWidth: 1)
                    )
            )
            .shadow(color: active ? MColor.blue.opacity(0.35) : .clear, radius: 14, x: 0, y: 8)
        }
        .animation(.easeOut(duration: 0.22), value: active)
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

/// 雨天/雪天/星空的逐帧绘制
enum WeatherDraw {

    /// 稳定伪随机（同一个 i 每帧一样，雨丝才有固定轨迹）
    private static func rnd(_ i: Int, _ salt: Int) -> Double {
        let x = sin(Double(i) * 12.9898 + Double(salt) * 78.233) * 43758.5453
        return x - floor(x)
    }

    static func rain(_ g: GraphicsContext, _ size: CGSize, _ t: Double) {
        guard size.width > 1, size.height > 1 else { return }
        let n = 46
        for i in 0..<n {
            let speed = 300 + rnd(i, 2) * 280
            let len = 18 + rnd(i, 3) * 26
            let baseX = rnd(i, 1) * (size.width + 80) - 40
            let y = (rnd(i, 4) * size.height + t * speed)
                .truncatingRemainder(dividingBy: size.height + len) - len
            var p = Path()
            p.move(to: CGPoint(x: baseX, y: y))
            p.addLine(to: CGPoint(x: baseX - len * 0.28, y: y + len))
            g.stroke(p, with: .color(.white.opacity(0.16 + rnd(i, 5) * 0.14)), lineWidth: 1.2)
        }
    }

    static func snow(_ g: GraphicsContext, _ size: CGSize, _ t: Double) {
        guard size.width > 1, size.height > 1 else { return }
        for i in 0..<54 {
            let speed = 26 + rnd(i, 2) * 30
            let y = (rnd(i, 4) * size.height + t * speed)
                .truncatingRemainder(dividingBy: size.height) - 6
            let x = rnd(i, 1) * size.width + sin(t * 0.8 + Double(i)) * 9
            let r = 1.2 + rnd(i, 3) * 1.6
            g.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r * 2, height: r * 2)),
                   with: .color(.white.opacity(0.75)))
        }
    }

    static func stars(_ g: GraphicsContext, _ size: CGSize, _ t: Double) {
        guard size.width > 1, size.height > 1 else { return }
        let sky = size.height * 0.58
        for i in 0..<70 {
            let x = rnd(i, 1) * size.width
            let y = rnd(i, 2) * sky
            let tw = 0.35 + 0.65 * abs(sin(t * 1.1 + Double(i) * 0.7))
            let r = 0.7 + rnd(i, 3) * 1.1
            g.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r * 2, height: r * 2)),
                   with: .color(.white.opacity(0.45 * tw)))
        }
    }
}