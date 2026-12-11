import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var settings: UISettings
    @EnvironmentObject private var store: VaultStore
    @Environment(\.dismiss) private var dismiss

    @State private var hint: String?
    @State private var prompt: CategoryPrompt?
    @State private var promptText = ""
    @State private var deleteID: String?

    private enum CategoryPrompt {
        case create
        case rename(String)
    }

    private var promptTitle: String {
        switch prompt {
        case .rename: return "改分类名"
        case .create: return "新建分类"
        case .none: return "分类"
        }
    }

    private var fontTypes: [UTType] {
        var types: [UTType] = []
        for ext in ["ttf", "otf", "ttc"] {
            if let t = UTType(filenameExtension: ext) { types.append(t) }
        }
        return types.isEmpty ? [.data] : types
    }

    var body: some View {
        ZStack(alignment: .top) {
            Palette.bg.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    appearanceSection
                    backgroundSection
                    categorySection
                    fontSection
                    maintenanceSection
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 40)
            }
            if let hint {
                Text(hint)
                    .font(vFont(12, .medium))
                    .foregroundStyle(Palette.text)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Palette.cardLift))
                    .padding(.top, 8)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.16), value: hint)
        .alert(promptTitle, isPresented: Binding(
            get: { prompt != nil },
            set: { if !$0 { prompt = nil } }
        )) {
            TextField("分类名字", text: $promptText)
            Button("取消", role: .cancel) { prompt = nil }
            Button("好") { commitPrompt() }
        }
        .confirmationDialog("删掉这个分类？", isPresented: Binding(
            get: { deleteID != nil },
            set: { if !$0 { deleteID = nil } }
        ), titleVisibility: .visible) {
            Button("删掉，里面的东西移到「其他」", role: .destructive) { commitDelete() }
            Button("取消", role: .cancel) { deleteID = nil }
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

    // MARK: - 外观

    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                sectionTitle("外观")
                Spacer()
                Button {
                    settings.theme = ThemeSettings()
                    flash("已恢复默认色调")
                } label: {
                    Text("恢复默认")
                        .font(vFont(11))
                        .foregroundStyle(Palette.sub)
                }
                .buttonStyle(.plain)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ThemeSettings.presets, id: \.name) { preset in
                        let on = abs(settings.theme.hue - preset.hue) < 1
                            && abs(settings.theme.saturation - preset.saturation) < 1
                        Button {
                            settings.theme.hue = preset.hue
                            settings.theme.saturation = preset.saturation
                        } label: {
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(swatch(hue: preset.hue, saturation: preset.saturation))
                                    .frame(width: 10, height: 10)
                                Text(preset.name)
                                    .font(vFont(12, on ? .semibold : .regular))
                            }
                            .foregroundStyle(on ? Palette.bg : Palette.text)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(on ? swatch(hue: preset.hue, saturation: preset.saturation) : Palette.cardLift))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 1)
            }

            // 实时预览
            ZStack {
                RoundedRectangle(cornerRadius: 12).fill(Palette.bg)
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 9)
                        .fill(Palette.card)
                        .frame(width: 56, height: 56)
                        .overlay(
                            Image(systemName: "music.note")
                                .foregroundStyle(Palette.accent)
                        )
                    VStack(alignment: .leading, spacing: 4) {
                        Text("文字能不能看清")
                            .font(vFont(13, .medium))
                            .foregroundStyle(Palette.text)
                        Text("次要说明文字")
                            .font(vFont(11))
                            .foregroundStyle(Palette.sub)
                        HStack(spacing: 6) {
                            Text("强调色")
                                .font(vFont(10, .semibold))
                                .foregroundStyle(Palette.bg)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(Palette.accent))
                            Capsule()
                                .fill(Palette.cardLift)
                                .frame(width: 46, height: 16)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(10)
            }
            .frame(height: 92)

            sliderRow("色相", value: Binding(
                get: { settings.theme.hue },
                set: { settings.theme.hue = $0 }
            ), range: 0...360, text: "\(Int(settings.theme.hue))°")

            sliderRow("饱和度", value: Binding(
                get: { settings.theme.saturation },
                set: { settings.theme.saturation = $0 }
            ), range: 0...100, text: "\(Int(settings.theme.saturation))")

            sliderRow("背景亮度", value: Binding(
                get: { settings.theme.bgLightness },
                set: { settings.theme.bgLightness = $0 }
            ), range: 0.02...0.26, text: String(format: "%.0f%%", settings.theme.bgLightness * 100))

            sliderRow("卡片亮度", value: Binding(
                get: { settings.theme.cardLightness },
                set: { settings.theme.cardLightness = $0 }
            ), range: 0.06...0.34, text: String(format: "%.0f%%", settings.theme.cardLightness * 100))

            sliderRow("文字亮度", value: Binding(
                get: { settings.theme.textLightness },
                set: { settings.theme.textLightness = $0 }
            ), range: 0.70...1.0, text: String(format: "%.0f%%", settings.theme.textLightness * 100))

            Text("背景和卡片会自动按这个色相走一点偏色，不会只剩死黑一片。")
                .font(vFont(10.5))
                .foregroundStyle(Palette.sub.opacity(0.75))
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Palette.card))
    }

    private func swatch(hue: Double, saturation: Double) -> Color {
        var temp = settings.theme
        temp.hue = hue
        temp.saturation = saturation
        return temp.palette().accent
    }

    // MARK: - 背景

    private var backgroundSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("背景")

            HStack(spacing: 10) {
                Button {
                    MediaPicker.shared.pickPhoto { image in
                        guard let image else { return }
                        settings.setBackground(image)
                        flash("背景已更新")
                    }
                } label: {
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
                .buttonStyle(.plain)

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

            sliderRow("暗化", value: $settings.dim, range: 0...0.85,
                      text: String(format: "%.0f%%", settings.dim * 100))
            sliderRow("模糊", value: $settings.blur, range: 0...20,
                      text: String(format: "%.0f", settings.blur))
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Palette.card))
    }

    // MARK: - 分类

    private var categorySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("分类")

            ForEach(store.categories) { cat in
                HStack(spacing: 8) {
                    Image(systemName: cat.symbol)
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.sub)
                        .frame(width: 16)

                    Text(cat.name)
                        .font(vFont(14, cat.builtin ? .medium : .semibold))
                        .foregroundStyle(Palette.text)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    Text("\(store.count(of: cat.id)) 件")
                        .font(vFont(11))
                        .foregroundStyle(Palette.sub)

                    Button {
                        promptText = cat.name
                        prompt = .rename(cat.id)
                    } label: {
                        Image(systemName: "pencil")
                            .font(.system(size: 11))
                            .foregroundStyle(Palette.sub)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(Palette.cardLift))
                    }
                    .buttonStyle(.plain)

                    if !cat.builtin {
                        Button {
                            deleteID = cat.id
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 11))
                                .foregroundStyle(Palette.danger)
                                .frame(width: 28, height: 28)
                                .background(Circle().fill(Palette.cardLift))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: 46)
                .background(RoundedRectangle(cornerRadius: 11).fill(Palette.cardLift))
            }

            Button {
                promptText = ""
                prompt = .create
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                    Text("新建分类")
                }
                .font(vFont(13, .medium))
                .foregroundStyle(Palette.accent)
                .frame(maxWidth: .infinity)
                .frame(height: 42)
                .background(RoundedRectangle(cornerRadius: 12).fill(Palette.cardLift))
            }
            .buttonStyle(.plain)

            Text("内置五类只能改名，自定义分类可以删；删的时候里面的东西会挪到「其他」。")
                .font(vFont(10.5))
                .foregroundStyle(Palette.sub.opacity(0.75))
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Palette.card))
    }

    // MARK: - 字体

    private var fontSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("字体")

            Button {
                if settings.fontPostScript == nil {
                    return
                }
                settings.fontPostScript = nil
                flash("已切回系统字体")
            } label: {
                HStack {
                    Text("系统默认")
                        .font(.system(size: 15))
                        .foregroundStyle(Palette.text)
                    Spacer()
                    if settings.fontPostScript == nil {
                        Image(systemName: "checkmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Palette.accent)
                    }
                }
                .padding(.horizontal, 14)
                .frame(height: 46)
                .background(RoundedRectangle(cornerRadius: 10).fill(Palette.cardLift))
            }
            .buttonStyle(.plain)

            ForEach(settings.fonts) { font in
                fontRow(font)
            }

            if settings.fonts.isEmpty {
                Text("还没装字体。支持 ttf / otf / ttc，装完这里会按字体本身的样子显示。")
                    .font(vFont(11))
                    .foregroundStyle(Palette.sub.opacity(0.8))
                    .padding(.horizontal, 2)
            }

            Button {
                MediaPicker.shared.pickDocuments(types: fontTypes) { urls in
                    guard let url = urls.first else { return }
                    let faces = settings.importFont(from: url)
                    if let first = faces.first {
                        settings.fontPostScript = first.postScript
                        flash("已导入 \(faces.count) 个字重，已启用")
                    } else {
                        flash("这个字体读不出来")
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "textformat")
                    Text("导入字体文件（ttf / otf / ttc）")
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

    private func fontRow(_ font: VaultFont) -> some View {
        HStack(spacing: 8) {
            Button {
                settings.fontPostScript = font.postScript
                flash("已切换字体")
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(font.family)
                        .font(.custom(font.postScript, size: 16))
                        .foregroundStyle(Palette.text)
                        .lineLimit(1)
                    Text(font.postScript)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Palette.sub.opacity(0.7))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(RoundedRectangle(cornerRadius: 10).fill(Palette.cardLift))
            }
            .buttonStyle(.plain)

            if settings.fontPostScript == font.postScript {
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Palette.accent)
                    .frame(width: 18)
            }

            Button {
                settings.removeFont(font)
                flash("已移除")
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Palette.sub)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Palette.cardLift))
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - 维护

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

            Text("昏沉匣 0.4.0 · HunChen")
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

    private func commitPrompt() {
        defer { prompt = nil }
        switch prompt {
        case .create:
            if let cat = store.addCategory(promptText) {
                store.selectedCategory = cat.id
                flash("已建「\(cat.name)」")
            } else {
                flash("名字不能空着")
            }
        case .rename(let id):
            store.renameCategory(id, to: promptText)
            flash("名字改了")
        case .none:
            break
        }
    }

    private func commitDelete() {
        guard let id = deleteID else { return }
        let count = store.count(of: id)
        if store.selectedCategory == id { store.selectedCategory = nil }
        store.deleteCategory(id)
        deleteID = nil
        flash(count > 0 ? "\(count) 件已移到「其他」" : "已删掉")
    }

    private func flash(_ text: String) {
        hint = text
        Task {
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if hint == text { hint = nil }
        }
    }
}