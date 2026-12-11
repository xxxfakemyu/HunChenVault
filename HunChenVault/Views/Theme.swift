import SwiftUI

// MARK: - 色调

/// 用户可调的整套色调。存的是几个直观量，具体颜色在下面换算。
struct ThemeSettings: Codable, Equatable {
    /// 强调色色相 0-360
    var hue: Double = 205
    /// 强调色饱和度 0-100
    var saturation: Double = 82
    /// 背景亮度 0.02-0.3
    var bgLightness: Double = 0.075
    /// 卡片亮度 0.05-0.4
    var cardLightness: Double = 0.125
    /// 文字亮度 0.65-1.0
    var textLightness: Double = 0.94

    static let presets: [(name: String, hue: Double, saturation: Double)] = [
        ("青蓝", 205, 82),
        ("紫罗", 268, 68),
        ("青绿", 168, 60),
        ("暖沙", 32, 48),
        ("品红", 330, 62),
        ("灰阶", 210, 0)
    ]

    var key: String {
        String(format: "%.1f-%.1f-%.3f-%.3f-%.3f", hue, saturation, bgLightness, cardLightness, textLightness)
    }
}

private func hsl(_ h: Double, _ s: Double, _ l: Double) -> Color {
    let hue = (h.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) / 360
    let sat = min(max(s, 0), 1)
    let light = min(max(l, 0), 1)
    if sat <= 0.001 {
        return Color(.sRGB, red: light, green: light, blue: light, opacity: 1)
    }
    let q = light < 0.5 ? light * (1 + sat) : light + sat - light * sat
    let p = 2 * light - q
    func channel(_ t0: Double) -> Double {
        var t = t0
        if t < 0 { t += 1 }
        if t > 1 { t -= 1 }
        if t < 1.0 / 6 { return p + (q - p) * 6 * t }
        if t < 1.0 / 2 { return q }
        if t < 2.0 / 3 { return p + (q - p) * (2.0 / 3 - t) * 6 }
        return p
    }
    return Color(.sRGB, red: channel(hue + 1.0 / 3), green: channel(hue), blue: channel(hue - 1.0 / 3), opacity: 1)
}

struct VaultPalette {
    var bg: Color
    var bgLift: Color
    var card: Color
    var cardLift: Color
    var stroke: Color
    var accent: Color
    var text: Color
    var sub: Color
    var danger: Color
    var ok: Color
}

extension ThemeSettings {
    func palette() -> VaultPalette {
        let s = saturation / 100
        // 背景只带一点点色相，不然整屏会发脏
        let tint = s * 0.22
        let accentL = 0.52 + (1 - s) * 0.12
        return VaultPalette(
            bg: hsl(hue, tint, bgLightness),
            bgLift: hsl(hue, tint, bgLightness + 0.045),
            card: hsl(hue, tint, cardLightness),
            cardLift: hsl(hue, tint, cardLightness + 0.035),
            stroke: hsl(hue, tint, cardLightness + 0.07),
            accent: hsl(hue, s, accentL),
            text: hsl(hue, 0.06, textLightness),
            sub: hsl(hue, 0.12, max(0.30, textLightness - 0.34)),
            danger: Color(hex: 0xFF7A7A),
            ok: Color(hex: 0x4CD6A0)
        )
    }
}

enum Palette {
    static var current: VaultPalette = ThemeSettings().palette()

    static var bg: Color { current.bg }
    static var bgLift: Color { current.bgLift }
    static var card: Color { current.card }
    static var cardLift: Color { current.cardLift }
    static var stroke: Color { current.stroke }
    static var accent: Color { current.accent }
    static var text: Color { current.text }
    static var sub: Color { current.sub }
    static var danger: Color { current.danger }
    static var ok: Color { current.ok }

    static func apply(_ theme: ThemeSettings) {
        current = theme.palette()
    }
}

// MARK: - 字体

/// 全局字体开关，由 UISettings 写入。
/// 注意：.custom() 认的是 PostScript 名，不是家族名，传家族名会静默回退成系统字体。
enum Typo {
    static var postScript: String?
}

func vFont(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
    if let postScript = Typo.postScript {
        return .custom(postScript, size: size).weight(weight)
    }
    return .system(size: size, weight: weight)
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}

struct VaultChip: View {
    let text: String
    let selected: Bool
    var count: Int? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(text)
                    .font(vFont(13, selected ? .semibold : .regular))
                if let count, count > 0 {
                    Text("\(count)")
                        .font(vFont(11, .medium))
                        .foregroundStyle(selected ? Palette.bg.opacity(0.65) : Palette.sub)
                }
            }
            .foregroundStyle(selected ? Palette.bg : Palette.sub)
            .padding(.horizontal, 13)
            .padding(.vertical, 7)
            .background(
                Capsule().fill(selected ? Palette.accent : Palette.card)
            )
        }
        .buttonStyle(.plain)
    }
}

struct IconButton: View {
    let symbol: String
    var tint: Color = Palette.sub
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 34, height: 34)
                .background(Circle().fill(Palette.card))
        }
        .buttonStyle(.plain)
    }
}