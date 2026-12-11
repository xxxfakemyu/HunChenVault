import SwiftUI
import UIKit

struct DetailView: View {
    let item: VaultItem
    var onAction: (Bool) -> Void
    var onDelete: () -> Void

    @EnvironmentObject private var store: VaultStore
    @EnvironmentObject private var player: AudioEngine
    @Environment(\.dismiss) private var dismiss

    @State private var showShare = false
    @State private var confirmDelete = false
    @State private var showRename = false
    @State private var newName = ""
    @State private var tagsText = ""
    @State private var noteText = ""
    @State private var hint: String?

    private var isMusic: Bool { item.kind == .music }
    private var isWallpaper: Bool { item.kind == .wallpaper }

    var body: some View {
        ZStack {
            Palette.bg.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 18) {
                    topCard
                    actionRow
                    infoCard
                    tagCard
                    noteCard
                    deleteButton
                }
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 40)
            }
        }
        .overlay(alignment: .top) { hintBar }
        .onAppear {
            tagsText = item.tags.joined(separator: " ")
            noteText = item.note
            newName = item.title
        }
        .sheet(isPresented: $showShare) {
            ShareSheet(items: [item.fileURL])
        }
        .alert("改名", isPresented: $showRename) {
            TextField("新名字", text: $newName)
            Button("取消", role: .cancel) {}
            Button("改") {
                store.rename(item, to: newName)
                dismiss()
            }
        }
        .alert("删除", isPresented: $confirmDelete) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) { onDelete() }
        } message: {
            Text("文件会一起删掉，不可恢复。")
        }
    }

    private var topCard: some View {
        HStack(alignment: .top, spacing: 14) {
            VaultCover(item: item, size: 86, corner: 14)
            VStack(alignment: .leading, spacing: 6) {
                Text(item.title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Palette.text)
                    .lineLimit(3)
                Text(item.kind.title + " · " + item.ext.uppercased())
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.sub)
                if !item.tags.isEmpty {
                    HStack(spacing: 5) {
                        ForEach(item.tags.prefix(3), id: \.self) { tag in
                            Text(tag)
                                .font(.system(size: 10))
                                .foregroundStyle(Palette.accent)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Palette.accent.opacity(0.12)))
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var actionRow: some View {
        HStack(spacing: 10) {
            if isMusic {
                primaryButton("播放", symbol: "play.fill") {
                    onAction(true)
                }
            } else if isWallpaper {
                primaryButton("存到相册", symbol: "square.and.arrow.down") {
                    saveToPhotos()
                }
            } else if item.kind == .package {
                primaryButton("发送到全能签", symbol: "shippingbox") {
                    showShare = true
                }
            } else {
                primaryButton("分享", symbol: "square.and.arrow.up") {
                    showShare = true
                }
            }
            secondaryButton(symbol: "square.and.arrow.up", title: "分享") {
                showShare = true
            }
            secondaryButton(symbol: "pencil", title: "改名") {
                showRename = true
            }
        }
    }

    private func primaryButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
                Text(title).font(.system(size: 14, weight: .semibold))
            }
            .foregroundStyle(Palette.bg)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background(RoundedRectangle(cornerRadius: 12).fill(Palette.accent))
        }
        .buttonStyle(.plain)
    }

    private func secondaryButton(symbol: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 15))
                Text(title).font(.system(size: 10))
            }
            .foregroundStyle(Palette.sub)
            .frame(width: 56, height: 44)
            .background(RoundedRectangle(cornerRadius: 12).fill(Palette.card))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Palette.stroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var infoCard: some View {
        VStack(spacing: 0) {
            infoRow("大小", item.sizeText)
            if let w = item.pixelWidth, let h = item.pixelHeight {
                infoRow("尺寸", "\(w) × \(h)")
            }
            if let d = item.duration, d > 0 {
                infoRow("时长", VaultItem.timeText(d))
            }
            if let v = item.version, !v.isEmpty {
                infoRow("版本", v)
            }
            if !item.digest.isEmpty {
                infoRow("指纹", item.digest)
            }
            infoRow("加入", item.addedAt.formatted(date: .abbreviated, time: .shortened))
            infoRow("位置", item.path, mono: true)
        }
        .padding(.horizontal, 14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Palette.card))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Palette.stroke, lineWidth: 1))
    }

    private func infoRow(_ key: String, _ value: String, mono: Bool = false) -> some View {
        HStack(alignment: .top) {
            Text(key)
                .font(.system(size: 12))
                .foregroundStyle(Palette.sub)
                .frame(width: 52, alignment: .leading)
            Text(value)
                .font(.system(size: 12, design: mono ? .monospaced : .default))
                .foregroundStyle(Palette.text)
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 11)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Palette.stroke.opacity(0.6)).frame(height: 0.5)
        }
    }

    private var tagCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("标签")
                .font(.system(size: 12))
                .foregroundStyle(Palette.sub)
            TextField("空格分隔，比如 泰拉 自用", text: $tagsText)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(Palette.text)
                .padding(.horizontal, 10)
                .padding(.vertical, 9)
                .background(RoundedRectangle(cornerRadius: 9).fill(Palette.bgLift))
                .onSubmit { saveTags() }
            Button("保存标签") { saveTags() }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Palette.accent)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Palette.card))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Palette.stroke, lineWidth: 1))
    }

    private var noteCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("备注")
                .font(.system(size: 12))
                .foregroundStyle(Palette.sub)
            TextEditor(text: $noteText)
                .font(.system(size: 13))
                .foregroundStyle(Palette.text)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 72)
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 9).fill(Palette.bgLift))
            Button("保存备注") {
                store.update(item, note: noteText)
                showHint("记下了")
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Palette.accent)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Palette.card))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Palette.stroke, lineWidth: 1))
    }

    private var deleteButton: some View {
        Button {
            confirmDelete = true
        } label: {
            Text("从匣子里删掉")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Palette.danger)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(RoundedRectangle(cornerRadius: 12).fill(Palette.danger.opacity(0.1)))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var hintBar: some View {
        if let hint {
            Text(hint)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Palette.text)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Capsule().fill(Palette.card))
                .overlay(Capsule().stroke(Palette.stroke, lineWidth: 1))
                .padding(.top, 8)
        }
    }

    private func saveTags() {
        let tags = tagsText
            .split(whereSeparator: { $0 == " " || $0 == "," || $0 == "，" })
            .map(String.init)
            .filter { !$0.isEmpty }
        store.update(item, tags: Array(tags.prefix(6)))
        showHint("标签已存")
    }

    private func saveToPhotos() {
        guard let img = UIImage(contentsOfFile: item.fileURL.path) else {
            showHint("这张读不出来")
            return
        }
        UIImageWriteToSavedPhotosAlbum(img, nil, nil, nil)
        showHint("已存到相册")
    }

    private func showHint(_ text: String) {
        hint = text
        Task {
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if hint == text { hint = nil }
        }
    }
}