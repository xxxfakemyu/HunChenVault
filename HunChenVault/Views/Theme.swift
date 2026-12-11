import SwiftUI

enum Palette {
    static let bg = Color(hex: 0x08111F)
    static let bgLift = Color(hex: 0x0D1A2A)
    /// 卡片靠亮度分层，不画线
    static let card = Color(hex: 0x102033)
    static let cardLift = Color(hex: 0x16293D)
    static let stroke = Color(hex: 0x1B2E44)
    static let accent = Color(hex: 0x13B0F3)
    static let text = Color(hex: 0xE9F2FB)
    static let sub = Color(hex: 0x8298AE)
    static let danger = Color(hex: 0xFF7A7A)
    static let ok = Color(hex: 0x4CD6A0)
}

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