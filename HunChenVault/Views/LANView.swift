import SwiftUI

struct LANView: View {
    @EnvironmentObject private var lan: LANServer
    @EnvironmentObject private var store: VaultStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Palette.bg.ignoresSafeArea()

            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Text("电脑传文件")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(Palette.text)
                    Spacer()
                    IconButton(symbol: "xmark") { dismiss() }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("1. 手机和电脑连同一个 WiFi")
                    Text("2. 电脑浏览器打开下面的地址")
                    Text("3. 把文件拖进去，传完自动进匣子")
                }
                .font(.system(size: 13))
                .foregroundStyle(Palette.sub)

                VStack(alignment: .leading, spacing: 6) {
                    Text(lan.running ? lan.address : "未开启")
                        .font(.system(size: 19, weight: .semibold, design: .monospaced))
                        .foregroundStyle(lan.running ? Palette.accent : Palette.sub)
                        .textSelection(.enabled)
                    Text(lan.running ? "服务已开启，离开此页不影响传输" : "点下面按钮开启")
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.sub)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(RoundedRectangle(cornerRadius: 14).fill(Palette.card))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Palette.stroke, lineWidth: 1))

                Button {
                    if lan.running {
                        lan.stop()
                    } else {
                        lan.start()
                    }
                } label: {
                    Text(lan.running ? "停止服务" : "开启服务")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(lan.running ? Palette.danger : Palette.bg)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(
                            RoundedRectangle(cornerRadius: 13)
                                .fill(lan.running ? Palette.danger.opacity(0.12) : Palette.accent)
                        )
                }
                .buttonStyle(.plain)

                if !lan.lastFile.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Palette.ok)
                        Text("刚收到：\(lan.lastFile)")
                            .font(.system(size: 12))
                            .foregroundStyle(Palette.text)
                            .lineLimit(1)
                    }
                }

                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
        }
        .onAppear {
            lan.onUpload = {
                store.drainInbox()
            }
            store.drainInbox()
        }
        .onDisappear {
            // 服务保持运行，回到列表也能继续收
        }
    }
}