import SwiftUI

/// 配色：跟设计稿一致，深浅两套，按时间自动切
struct MColor {
    static let blue = Color(hex: 0x1C69D4)
    static let blueLight = Color(hex: 0x4A9EFF)
    static let m1 = Color(hex: 0x00A0DE)
    static let m2 = Color(hex: 0x1C69D4)
    static let m3 = Color(hex: 0xE4002B)

    // 深色
    static let darkText = Color(hex: 0xF2F5F8)
    static let darkSub = Color(hex: 0x8B97A5)
    static let darkCard = Color(hex: 0x12181F)
    static let darkCard2 = Color(hex: 0x161D26)
    static let darkLine = Color.white.opacity(0.07)

    // 浅色
    static let lightText = Color(hex: 0x0C131B)
    static let lightSub = Color(hex: 0x64717F)
    static let lightCard = Color.white
    static let lightLine = Color(hex: 0x0C131B).opacity(0.07)

    static func bg(isNight: Bool) -> LinearGradient {
        if isNight {
            return LinearGradient(colors: [Color(hex: 0x080B10), Color(hex: 0x0A0F15), Color(hex: 0x070A0E)],
                                  startPoint: .top, endPoint: .bottom)
        }
        return LinearGradient(colors: [Color(hex: 0xF8FAFD), Color(hex: 0xF1F4F9), Color(hex: 0xE9EEF6)],
                              startPoint: .top, endPoint: .bottom)
    }

    static func text(_ night: Bool) -> Color { night ? darkText : lightText }
    static func sub(_ night: Bool) -> Color { night ? darkSub : lightSub }
    static func card(_ night: Bool) -> Color { night ? darkCard : lightCard }
    static func line(_ night: Bool) -> Color { night ? darkLine : lightLine }
}

/// 卡片容器
struct MCard<Content: View>: View {
    let night: Bool
    var padding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(MColor.card(night))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(MColor.line(night), lineWidth: 1)
                    )
            )
    }
}

/// 顶部 M 三色条
struct MStripe: View {
    var width: CGFloat = 20
    var height: CGFloat = 3
    var body: some View {
        HStack(spacing: 3) {
            Capsule().fill(MColor.m1).frame(width: width, height: height)
            Capsule().fill(MColor.m2).frame(width: width, height: height)
            Capsule().fill(MColor.m3).frame(width: width, height: height)
        }
    }
}