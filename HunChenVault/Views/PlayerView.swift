import SwiftUI

struct PlayerView: View {
    @EnvironmentObject private var player: AudioEngine
    @EnvironmentObject private var store: VaultStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Palette.bg.ignoresSafeArea()

            VStack(spacing: 0) {
                HStack {
                    IconButton(symbol: "chevron.down") { dismiss() }
                    Spacer()
                    Text("正在播放")
                        .font(vFont(12))
                        .foregroundStyle(Palette.sub)
                    Spacer()
                    IconButton(symbol: "xmark") {
                        player.stop()
                        dismiss()
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)

                Spacer(minLength: 12)

                if let item = player.current {
                    VaultCover(item: item, size: 260, corner: 24)
                        .shadow(color: Palette.accent.opacity(0.18), radius: 28, y: 10)

                    VStack(spacing: 6) {
                        Text(item.title)
                            .font(vFont(19, .semibold))
                            .foregroundStyle(Palette.text)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                        Text("\(store.name(of: item.category)) · \(item.sizeText)")
                            .font(vFont(12))
                            .foregroundStyle(Palette.sub)
                    }
                    .padding(.top, 26)
                    .padding(.horizontal, 24)

                    VStack(spacing: 4) {
                        Slider(
                            value: Binding(
                                get: { player.progress },
                                set: { player.seek(to: $0) }
                            ),
                            in: 0...max(player.duration, 1)
                        )
                        .tint(Palette.accent)

                        HStack {
                            Text(VaultItem.timeText(player.progress))
                            Spacer()
                            Text(VaultItem.timeText(max(player.duration - player.progress, 0)))
                        }
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Palette.sub)
                    }
                    .padding(.horizontal, 26)
                    .padding(.top, 18)

                    HStack(spacing: 34) {
                        Button {
                            player.seek(to: max(player.progress - 15, 0))
                        } label: {
                            Image(systemName: "gobackward.15")
                                .font(.system(size: 26))
                                .foregroundStyle(Palette.sub)
                        }
                        Button {
                            player.toggle()
                        } label: {
                            Image(systemName: player.playing ? "pause.fill" : "play.fill")
                                .font(.system(size: 30))
                                .foregroundStyle(Palette.bg)
                                .frame(width: 72, height: 72)
                                .background(Circle().fill(Palette.accent))
                        }
                        Button {
                            player.seek(to: min(player.progress + 15, max(player.duration, 0)))
                        } label: {
                            Image(systemName: "goforward.15")
                                .font(.system(size: 26))
                                .foregroundStyle(Palette.sub)
                        }
                    }
                    .padding(.top, 26)

                    Spacer(minLength: 30)
                }
            }
        }
    }
}