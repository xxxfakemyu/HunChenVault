import SwiftUI
import UIKit

struct VaultCell: View {
    let item: VaultItem

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            FlexibleCover(item: item)
            Text(item.title)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Palette.text)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(item.subtitle)
                .font(.system(size: 10.5))
                .foregroundStyle(Palette.sub)
                .lineLimit(1)
        }
    }
}

struct FlexibleCover: View {
    let item: VaultItem

    var body: some View {
        ZStack {
            if item.kind == .wallpaper,
               let img = UIImage(contentsOfFile: item.fileURL.path) {
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .overlay(
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            } else if let cover = VaultImporter.coverImage(named: item.cover) {
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .overlay(
                        Image(uiImage: cover)
                            .resizable()
                            .scaledToFill()
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Palette.card, Palette.bgLift],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .aspectRatio(1, contentMode: .fit)
                    .overlay(
                        Image(systemName: item.kind.symbol)
                            .font(.system(size: 24, weight: .light))
                            .foregroundStyle(Palette.accent.opacity(0.85))
                    )
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(Palette.stroke, lineWidth: 1)
        )
        .overlay(alignment: .bottomTrailing) {
            Text(item.ext.uppercased())
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(Palette.text.opacity(0.85))
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color.black.opacity(0.45)))
                .padding(6)
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}