import SwiftUI

/// 全虚拟车棚天空 v2：多层渐变天幕 + 日/月光斑 + 视差飘云 + 光泽地面 + 四角暗角。
/// 不用实拍照片，色值和页面主题同源，所以永远是“渲染出来的布景”。
struct VirtualSky: View {
    let effect: String        // clear / cloudy / rain / snow
    let night: Bool

    @State private var drift = false
    @State private var drift2 = false

    private let horizon: CGFloat = 0.72

    private var pal: SkyPalette { SkyPalette(effect: effect, night: night) }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let hy = h * horizon
            ZStack(alignment: .top) {
                // 天幕：多段渐变，顶部更深，靠地平线泛亮
                LinearGradient(colors: pal.sky, startPoint: .top, endPoint: .bottom)
                    .frame(width: w, height: hy + 2)

                // 顶部压深，模拟天光衰减
                LinearGradient(colors: [Color.black.opacity(night ? 0.35 : 0.06), .clear],
                               startPoint: .top, endPoint: .bottom)
                    .frame(width: w, height: hy * 0.55)

                // 日 / 月光斑
                RadialGradient(colors: [pal.glow.opacity(pal.glowAlpha), .clear],
                               center: .center, startRadius: 2, endRadius: 160)
                    .frame(width: 320, height: 320)
                    .position(x: w * pal.glowX, y: hy * 0.28)
                    .blendMode(night ? .screen : .normal)

                // 日 / 月本体
                Circle()
                    .fill(pal.disc)
                    .frame(width: pal.discSize, height: pal.discSize)
                    .blur(radius: 6)
                    .opacity(pal.discAlpha)
                    .position(x: w * pal.glowX, y: hy * 0.28)

                // 横向光带，镜头感
                Rectangle()
                    .fill(LinearGradient(colors: [.clear, pal.glow.opacity(pal.streakAlpha), .clear],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: w, height: 2.5)
                    .blur(radius: 3)
                    .position(x: w * 0.5, y: hy * 0.28)
                    .blendMode(.screen)

                // 云：两层不同速度，做出纵深
                cloudLayer(w: w, h: hy, drift: drift, alpha: pal.cloudAlpha, blur: 16)
                cloudLayer(w: w, h: hy, drift: drift2, alpha: pal.cloudAlpha * 0.55, blur: 30)

                // 地平线亮线 + 柔光带
                Rectangle()
                    .fill(LinearGradient(colors: [.clear, pal.horizonGlow.opacity(pal.horizonLineAlpha), .clear],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: w, height: 1.2)
                    .blur(radius: 2)
                    .position(x: w * 0.5, y: hy)
                LinearGradient(colors: [.clear, pal.horizonGlow.opacity(pal.horizonAlpha), .clear],
                               startPoint: .top, endPoint: .bottom)
                    .frame(width: w, height: h * 0.18)
                    .position(x: w / 2, y: hy)

                // 虚拟地面
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    ZStack(alignment: .top) {
                        LinearGradient(colors: pal.ground, startPoint: .top, endPoint: .bottom)
                        // 车下面的那块光泽面
                        Ellipse()
                            .fill(RadialGradient(colors: [pal.reflect.opacity(pal.reflectAlpha), .clear],
                                                 center: .center, startRadius: 2, endRadius: 190))
                            .frame(width: w * 1.25, height: 86)
                            .offset(y: -26)
                            .blur(radius: 8)
                    }
                    .frame(height: h - hy)
                }

                // 四角暗角，画面更收
                RadialGradient(colors: [.clear, Color.black.opacity(night ? 0.5 : 0.10)],
                               center: .center, startRadius: 70, endRadius: 280)
            }
            .clipped()
            .onAppear {
                withAnimation(.easeInOut(duration: 34).repeatForever(autoreverses: true)) { drift = true }
                withAnimation(.easeInOut(duration: 52).repeatForever(autoreverses: true)) { drift2 = true }
            }
        }
        .allowsHitTesting(false)
    }

    private func cloudLayer(w: CGFloat, h: CGFloat, drift: Bool, alpha: Double, blur: CGFloat) -> some View {
        ZStack {
            cloud(w: w * 0.66, h: h * 0.30, x: w * 0.24, y: h * 0.32, dx: drift ? w * 0.07 : -w * 0.05)
            cloud(w: w * 0.52, h: h * 0.24, x: w * 0.76, y: h * 0.50, dx: drift ? -w * 0.06 : w * 0.05)
            cloud(w: w * 0.38, h: h * 0.18, x: w * 0.50, y: h * 0.15, dx: drift ? w * 0.04 : -w * 0.04)
        }
        .foregroundColor(pal.cloud)
        .opacity(alpha)
        .blur(radius: blur)
    }

    private func cloud(w: CGFloat, h: CGFloat, x: CGFloat, y: CGFloat, dx: CGFloat) -> some View {
        Ellipse()
            .frame(width: w, height: h)
            .position(x: x + dx, y: y)
    }
}

/// 一套背景的配色
struct SkyPalette {
    let sky: [Color]
    let ground: [Color]
    let glow: Color
    let glowAlpha: Double
    let glowX: CGFloat
    let cloud: Color
    let cloudAlpha: Double
    let horizonGlow: Color
    let horizonAlpha: Double
    let horizonLineAlpha: Double
    let reflect: Color
    let reflectAlpha: Double
    let streakAlpha: Double
    /// 日 / 月本体
    var disc: Color = Color(hex: 0xFFFDF2)
    var discAlpha: Double = 0
    var discSize: CGFloat = 32

    init(effect: String, night: Bool) {
        switch (effect, night) {
        case ("rain", false):
            sky = [Color(hex: 0x76889E), Color(hex: 0x94A6B9), Color(hex: 0xB7C6D4), Color(hex: 0xD8E1E9)]
            ground = [Color(hex: 0xC2CEDB), Color(hex: 0xD6E0E9), Color(hex: 0xEDF3F9)]
            glow = Color(hex: 0xFFFFFF); glowAlpha = 0.12; glowX = 0.50
            cloud = Color(hex: 0x63738A); cloudAlpha = 0.5
            horizonGlow = Color(hex: 0xFFFFFF); horizonAlpha = 0.20; horizonLineAlpha = 0.25
            reflect = Color(hex: 0xEAF1F8); reflectAlpha = 0.5
            streakAlpha = 0.10

        case ("cloudy", false), ("snow", false):
            sky = [Color(hex: 0x8FA3B8), Color(hex: 0xB4C4D3), Color(hex: 0xD3DEE9), Color(hex: 0xEAF1F7)]
            ground = [Color(hex: 0xE3EAF2), Color(hex: 0xEEF3F9), Color(hex: 0xF9FBFD)]
            glow = Color(hex: 0xFFFFFF); glowAlpha = 0.26; glowX = 0.62
            cloud = Color(hex: 0xFFFFFF); cloudAlpha = 0.6
            horizonGlow = Color(hex: 0xFFFFFF); horizonAlpha = 0.32; horizonLineAlpha = 0.35
            reflect = Color(hex: 0xFFFFFF); reflectAlpha = 0.45
            streakAlpha = 0.18
            disc = Color(hex: 0xFFFFFF); discAlpha = 0.18; discSize = 30

        case ("rain", true):
            sky = [Color(hex: 0x020408), Color(hex: 0x050B12), Color(hex: 0x0B151F), Color(hex: 0x14212D)]
            ground = [Color(hex: 0x0D151D), Color(hex: 0x070C12), Color(hex: 0x040609)]
            glow = Color(hex: 0x4E7EA8); glowAlpha = 0.22; glowX = 0.28
            cloud = Color(hex: 0x141F2B); cloudAlpha = 0.65
            horizonGlow = Color(hex: 0x31587C); horizonAlpha = 0.28; horizonLineAlpha = 0.30
            reflect = Color(hex: 0x4E7EA8); reflectAlpha = 0.30
            streakAlpha = 0.10

        case ("cloudy", true), ("snow", true):
            sky = [Color(hex: 0x03060B), Color(hex: 0x070E18), Color(hex: 0x0D1825), Color(hex: 0x182633)]
            ground = [Color(hex: 0x0A1017), Color(hex: 0x05090E), Color(hex: 0x03050A)]
            glow = Color(hex: 0x7C9BC0); glowAlpha = 0.18; glowX = 0.66
            cloud = Color(hex: 0x18242F); cloudAlpha = 0.5
            horizonGlow = Color(hex: 0x365A78); horizonAlpha = 0.24; horizonLineAlpha = 0.25
            reflect = Color(hex: 0x3A5E80); reflectAlpha = 0.24
            streakAlpha = 0.08

        default: // clear
            if night {
                sky = [Color(hex: 0x010306), Color(hex: 0x03090F), Color(hex: 0x071223), Color(hex: 0x0D1E33)]
                ground = [Color(hex: 0x0A1119), Color(hex: 0x05080D), Color(hex: 0x020408)]
                glow = Color(hex: 0xA9CCFF); glowAlpha = 0.26; glowX = 0.80
                cloud = Color(hex: 0x0D1725); cloudAlpha = 0.4
                horizonGlow = Color(hex: 0x2B4C74); horizonAlpha = 0.30; horizonLineAlpha = 0.32
                reflect = Color(hex: 0x3A6A9C); reflectAlpha = 0.24
                streakAlpha = 0.12
                disc = Color(hex: 0xEAF2FF); discAlpha = 0.85; discSize = 26
            } else {
                sky = [Color(hex: 0x6E9DD1), Color(hex: 0x93B9E2), Color(hex: 0xBED8F0), Color(hex: 0xE3EFFA)]
                ground = [Color(hex: 0xE4ECF5), Color(hex: 0xF0F5FA), Color(hex: 0xFAFCFE)]
                glow = Color(hex: 0xFFF5DE); glowAlpha = 0.55; glowX = 0.78
                cloud = Color(hex: 0xFFFFFF); cloudAlpha = 0.38
                horizonGlow = Color(hex: 0xFFFFFF); horizonAlpha = 0.45; horizonLineAlpha = 0.45
                reflect = Color(hex: 0xFFFFFF); reflectAlpha = 0.6
                streakAlpha = 0.28
                disc = Color(hex: 0xFFFDF0); discAlpha = 0.70; discSize = 34
            }
        }
    }
}