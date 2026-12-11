import SwiftUI
import PhotosUI
import UIKit
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var settings: UISettings
    @EnvironmentObject private var store: VaultStore
    @Environment(\.dismiss) private var dismiss

    @State private var picked: PhotosPickerItem?
    @State private var showFontImporter = false
    @State private var hint: String?

    private var fontTypes: [UTType] {
        var types: [UTType] = []
        for ext in ["ttf", "otf", "ttc"] {
            if let t = UTType(filenameExtension: ext) { types.append(t) }
        }
        return types.isEmpty ? [.data] : types
    }

    var body: some View {
        ZStack {
            Palette.bg.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    backgroundSection
                    fontSection
                    maintenanceSection
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 40)
            }
            if let hint {
                VStack {
                    Text(hint)
                        .font(vFont(12, .medium))
                        .foregroundStyle(Palette.text)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(Palette.cardLift))
                    Spacer()
                }
                .padding(.top, 8)
            }
        }
        .fileImporter(
            isPresented: $showFontImporter,
            allowedContentTypes: fontTypes,
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                if let family = settings.importFont(from: url) {
                    settings.fontFamily = family
                    flash("已导入并启用 \(family)")
                } else {
                    flash("这个字体读不出来")
                }
            case .failure:
                flash("导入失败")
            }
        }
        .onChange(of: picked) { _, newValue in
            guard let newValue else { return }
            Task {
                if let data = try? await newValue.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    settings.setBackground(image)
                    flash("背景已更新")
                }
                picked = nil
            }
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("设置")
                    .font(vFont(24, .bold))
                    .foregroundStyle(Palette.text)
                Text("背景 · 字体 · 维护")
                    .font(vFont(12))
                    .foregroundStyle(Palette.sub)
            }
            Spacer()
            IconButton(symbol: "xmark") { dismiss() }
        }
    }

    private var backgroundSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("背景")

            HStack(spacing: 12) {
                PhotosPicker(selection: $picked, matching: .images, photoLibrary: .shared()) {
                    HStack(spacing: 6) {
                        Image(systemName: "photo")
                        Text("从相册选择")
                    }
                    .font(vFont(14, .semibold))
                    .foregroundStyle(Palette.bg)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Palette.accent))
                }

                if settings.background != nil {
                    Button {
                        settings.setBackground(nil)
                        flash("背景已清掉")
                    } label: {
                        Text("清除")
                            .font(vFont(14, .medium))
                            .foregroundStyle(Palette.danger)
                            .frame(width: 72, height: 44)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Palette.card))
                    }
                    .buttonStyle(.plain)
                }
            }

            if let bg = settings.background {
                ZStack {
                    Image(uiImage: bg)
                        .resizable()
                        .scaledToFill()
                        .frame(height: 120)
                        .clipped()
                        .blur(radius: settings.blur)
                    Color.black.opacity(settings.dim)
                    VStack(spacing: 2) {
                        Text("昏沉匣")
                            .font(vFont(18, .bold))
                            .foregroundStyle(Palette.text)
                        Text("文字能不能看清，看这里")
                            .font(vFont(11))
                            .foregroundStyle(Palette.sub)
                    }
                }
                .frame(height: 120)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            sliderRow("暗化", value: $settings.dim, range: 0...0.85, text: String(format: "%.0f%%", settings.dim * 100))
            sliderRow("模糊", value: $settings.blur, range: 0...20, text: String(format: "%.0f", settings.blur))
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Palette.card))
    }

    private var fontSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("字体")

            fontRow(name: "系统默认", family: nil)
            ForEach(settings.installedFonts, id: \.self) { family in
                fontRow(name: family, family: family)
            }

            Button {
                showFontImporter = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "textformat")
                    Text("导入字体文件（ttf / otf）")
                }
                .font(vFont(13, .medium))
                .foregroundStyle(Palette.accent)
                .frame(maxWidth: .infinity)
                .frame(height: 42)
                .background(RoundedRectangle(cornerRadius: 12).fill(Palette.cardLift))
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Palette.card))
    }

    private var maintenanceSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("维护")
            Button {
                store.rebuildIndex()
                flash("索引已重建")
            } label: {
                HStack {
                    Text("重建索引")
                        .font(vFont(13, .medium))
                        .foregroundStyle(Palette.text)
                    Spacer()
                    Text("\(store.items.count) 件 · \(store.totalSizeText)")
                        .font(vFont(12))
                        .foregroundStyle(Palette.sub)
                }
                .padding(.horizontal, 14)
                .frame(height: 46)
                .background(RoundedRectangle(cornerRadius: 12).fill(Palette.cardLift))
            }
            .buttonStyle(.plain)

            Text("昏沉匣 0.2.0 · HunChen")
                .font(vFont(11))
                .foregroundStyle(Palette.sub.opacity(0.7))
                .padding(.top, 2)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Palette.card))
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(vFont(12, .semibold))
            .foregroundStyle(Palette.sub)
    }

    private func fontRow(name: String, family: String?) -> some View {
        Button {
            settings.fontFamily = family
            flash(family == nil ? "已切回系统字体" : "已切换字体")
        } label: {
            HStack {
                Text(name)
                    .font(family == nil ? .system(size: 14) : .custom(family!, size: 14))
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                Spacer()
                if settings.fontFamily == family {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Palette.accent)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
            .background(RoundedRectangle(cornerRadius: 10).fill(Palette.cardLift))
        }
        .buttonStyle(.plain)
    }

    private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, text: String) -> some View {
        VStack(spacing: 4) {
            HStack {
                Text(title)
                    .font(vFont(12))
                    .foregroundStyle(Palette.sub)
                Spacer()
                Text(text)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Palette.sub)
            }
            Slider(value: value, in: range)
                .tint(Palette.accent)
        }
    }

    private func flash(_ text: String) {
        hint = text
        Task {
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if hint == text { hint = nil }
        }
    }
}