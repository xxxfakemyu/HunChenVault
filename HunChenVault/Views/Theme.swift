import SwiftUI

enum Palette {
    static let bg = Color(hex: 0x08111F)
    static let bgLift = Color(hex: 0x0C1828)
    static let card = Color(hex: 0x0E1B2C)
    static let stroke = Color(hex: 0x1B2E44)
    static let accent = Color(hex: 0x13B0F3)
    static let text = Color(hex: 0xE9F2FB)
    static let sub = Color(hex: 0x7D93AB)
    static let danger = Color(hex: 0xFF7A7A)
    static let ok = Color(hex: 0x4CD6A0)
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
                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                if let count, count > 0 {
                    Text("\(count)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(selected ? Palette.bg.opacity(0.7) : Palette.sub)
                }
            }
            .foregroundStyle(selected ? Palette.bg : Palette.sub)
            .padding(.horizontal, 13)
            .padding(.vertical, 7)
            .background(
                Capsule().fill(selected ? Palette.accent : Palette.card)
            )
            .overlay(
                Capsule().stroke(selected ? Color.clear : Palette.stroke, lineWidth: 1)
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
                .overlay(Circle().stroke(Palette.stroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}