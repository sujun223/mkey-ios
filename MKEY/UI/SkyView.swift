import SwiftUI

/// 全虚拟车棚天空：渐变天幕 + 日/月柔光 + 缓慢飘动的云 + 虚拟地面反射。
/// 不用实拍照片，色值和页面主题同源，所以永远是“设计过的背景”，不会像监控画面。
struct VirtualSky: View {
    let effect: String        // clear / cloudy / rain / snow
    let night: Bool

    @State private var drift = false

    /// 地平线高度占比
    private let horizon: CGFloat = 0.70

    private var pal: SkyPalette { SkyPalette(effect: effect, night: night) }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack(alignment: .top) {
                // 天幕
                LinearGradient(colors: pal.sky,
                               startPoint: .top,
                               endPoint: .bottom)
                    .frame(width: w, height: h * horizon + 2)

                // 日 / 月光晕
                RadialGradient(colors: [pal.glow.opacity(pal.glowAlpha), .clear],
                               center: .center, startRadius: 2, endRadius: 150)
                    .frame(width: 300, height: 300)
                    .position(x: w * pal.glowX, y: h * horizon * 0.30)
                    .blendMode(night ? .screen : .normal)

                // 日 / 月本体：阴雨天被云挡住，opacity 很低
                Circle()
                    .fill(pal.disc)
                    .frame(width: pal.discSize, height: pal.discSize)
                    .blur(radius: 3)
                    .opacity(pal.discAlpha)
                    .position(x: w * pal.glowX, y: h * horizon * 0.30)

                // 云：三团模糊椭圆，慢慢横移，雨天换成一整片灰霾
                cloudLayer(w: w, h: h * horizon)
                    .opacity(pal.cloudAlpha)
                    .blur(radius: 14)

                // 地平线柔光带，让天地交界不生硬
                LinearGradient(colors: [.clear, pal.horizonGlow.opacity(pal.horizonAlpha), .clear],
                               startPoint: .top, endPoint: .bottom)
                    .frame(width: w, height: h * 0.16)
                    .position(x: w / 2, y: h * horizon)

                // 虚拟地面
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    ZStack(alignment: .top) {
                        LinearGradient(colors: pal.ground, startPoint: .top, endPoint: .bottom)
                        // 地面上的光泽反射（车身倒影的基底）
                        Ellipse()
                            .fill(RadialGradient(colors: [pal.reflect.opacity(pal.reflectAlpha), .clear],
                                                 center: .center, startRadius: 2, endRadius: 170))
                            .frame(width: w * 1.15, height: 70)
                            .offset(y: -18)
                            .blur(radius: 6)
                    }
                    .frame(height: h * (1 - horizon))
                }
            }
            .clipped()
            .onAppear { withAnimation(.easeInOut(duration: 26).repeatForever(autoreverses: true)) { drift = true } }
        }
        .allowsHitTesting(false)
    }

    private func cloudLayer(w: CGFloat, h: CGFloat) -> some View {
        ZStack {
            cloud(w: w * 0.62, h: h * 0.30, x: w * 0.26, y: h * 0.30, dx: drift ? w * 0.06 : -w * 0.04)
            cloud(w: w * 0.50, h: h * 0.22, x: w * 0.74, y: h * 0.46, dx: drift ? -w * 0.07 : w * 0.05)
            cloud(w: w * 0.34, h: h * 0.16, x: w * 0.48, y: h * 0.16, dx: drift ? w * 0.05 : -w * 0.05)
        }
    }

    private func cloud(w: CGFloat, h: CGFloat, x: CGFloat, y: CGFloat, dx: CGFloat) -> some View {
        Ellipse()
            .fill(pal.cloud)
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
    let reflect: Color
    let reflectAlpha: Double
    /// 日 / 月本体
    var disc: Color = Color(hex: 0xFFFDF2)
    var discAlpha: Double = 0
    var discSize: CGFloat = 32

    init(effect: String, night: Bool) {
        switch (effect, night) {
        case ("rain", false):
            sky = [Color(hex: 0x8FA1B6), Color(hex: 0xAEBECD), Color(hex: 0xCBD6E1)]
            ground = [Color(hex: 0xC6D2DE), Color(hex: 0xDCE4EC), Color(hex: 0xEFF4FA)]
            glow = Color(hex: 0xFFFFFF); glowAlpha = 0.10; glowX = 0.50
            cloud = Color(hex: 0x6C7C8E); cloudAlpha = 0.55
            horizonGlow = Color(hex: 0xFFFFFF); horizonAlpha = 0.20
            reflect = Color(hex: 0xE8EFF7); reflectAlpha = 0.45

        case ("cloudy", false), ("snow", false):
            sky = [Color(hex: 0xA9BACD), Color(hex: 0xC8D5E2), Color(hex: 0xE2EAF2)]
            ground = [Color(hex: 0xE6ECF3), Color(hex: 0xEFF4FA), Color(hex: 0xF7FAFD)]
            glow = Color(hex: 0xFFFFFF); glowAlpha = 0.22; glowX = 0.62
            cloud = Color(hex: 0xFFFFFF); cloudAlpha = 0.65
            horizonGlow = Color(hex: 0xFFFFFF); horizonAlpha = 0.30
            reflect = Color(hex: 0xFFFFFF); reflectAlpha = 0.40
            disc = Color(hex: 0xFFFFFF); discAlpha = 0.22; discSize = 30

        case ("rain", true):
            sky = [Color(hex: 0x03060B), Color(hex: 0x081019), Color(hex: 0x101B26)]
            ground = [Color(hex: 0x0C141C), Color(hex: 0x080D14), Color(hex: 0x05080D)]
            glow = Color(hex: 0x3E6E9E); glowAlpha = 0.22; glowX = 0.30
            cloud = Color(hex: 0x16222F); cloudAlpha = 0.70
            horizonGlow = Color(hex: 0x2A4C70); horizonAlpha = 0.30
            reflect = Color(hex: 0x3E6E9E); reflectAlpha = 0.28

        case ("cloudy", true), ("snow", true):
            sky = [Color(hex: 0x04070D), Color(hex: 0x0A121D), Color(hex: 0x141F2C)]
            ground = [Color(hex: 0x0A1017), Color(hex: 0x060A10), Color(hex: 0x04070B)]
            glow = Color(hex: 0x6E8BB0); glowAlpha = 0.18; glowX = 0.66
            cloud = Color(hex: 0x1A2634); cloudAlpha = 0.55
            horizonGlow = Color(hex: 0x2E4A68); horizonAlpha = 0.26
            reflect = Color(hex: 0x33547A); reflectAlpha = 0.22

        default: // clear
            if night {
                sky = [Color(hex: 0x02050A), Color(hex: 0x061021), Color(hex: 0x0C1A2D)]
                ground = [Color(hex: 0x0A1119), Color(hex: 0x060A10), Color(hex: 0x03060A)]
                glow = Color(hex: 0x9EC4FF); glowAlpha = 0.28; glowX = 0.80
                cloud = Color(hex: 0x101C2C); cloudAlpha = 0.45
                horizonGlow = Color(hex: 0x27456B); horizonAlpha = 0.30
                reflect = Color(hex: 0x36618F); reflectAlpha = 0.22
                disc = Color(hex: 0xEAF2FF); discAlpha = 0.92; discSize = 26
            } else {
                sky = [Color(hex: 0x8FB6E0), Color(hex: 0xB9D3EE), Color(hex: 0xDDECFA)]
                ground = [Color(hex: 0xE8EFF7), Color(hex: 0xF1F5FB), Color(hex: 0xF8FAFD)]
                glow = Color(hex: 0xFFF6E2); glowAlpha = 0.60; glowX = 0.78
                cloud = Color(hex: 0xFFFFFF); cloudAlpha = 0.40
                horizonGlow = Color(hex: 0xFFFFFF); horizonAlpha = 0.45
                reflect = Color(hex: 0xFFFFFF); reflectAlpha = 0.55
                disc = Color(hex: 0xFFFDF0); discAlpha = 0.88; discSize = 34
            }
        }
    }
}