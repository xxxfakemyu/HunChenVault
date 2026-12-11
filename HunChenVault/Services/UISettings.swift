import SwiftUI
import UIKit
import CoreText

/// 一个已装进匣子的字体脸（ttc 里可能有多张脸）
struct VaultFont: Codable, Hashable, Identifiable {
    var family: String
    /// SwiftUI .custom() 要的是这个，不是家族名
    var postScript: String
    var file: String

    var id: String { postScript }
}

@MainActor
final class UISettings: ObservableObject {
    @Published var background: UIImage?
    @Published var dim: Double {
        didSet { defaults.set(dim, forKey: Key.dim) }
    }
    @Published var blur: Double {
        didSet { defaults.set(blur, forKey: Key.blur) }
    }
    /// 当前使用的字体 PostScript 名
    @Published var fontPostScript: String? {
        didSet {
            Typo.postScript = fontPostScript
            if let fontPostScript {
                defaults.set(fontPostScript, forKey: Key.font)
            } else {
                defaults.removeObject(forKey: Key.font)
            }
        }
    }
    @Published private(set) var fonts: [VaultFont] = []
    @Published var theme: ThemeSettings {
        didSet {
            Palette.apply(theme)
            if let data = try? JSONEncoder().encode(theme) {
                defaults.set(data, forKey: Key.theme)
            }
        }
    }

    private enum Key {
        static let dim = "bg.dim"
        static let blur = "bg.blur"
        static let font = "ui.font"
        static let theme = "ui.theme"
    }

    private let defaults = UserDefaults.standard

    static var backgroundURL: URL {
        VaultPaths.documents.appendingPathComponent("background.jpg")
    }
    static var fontsDir: URL {
        VaultPaths.documents.appendingPathComponent("Fonts", isDirectory: true)
    }
    static var fontsIndexURL: URL {
        VaultPaths.documents.appendingPathComponent("fonts.json")
    }

    init() {
        dim = (UserDefaults.standard.object(forKey: Key.dim) as? Double) ?? 0.42
        blur = (UserDefaults.standard.object(forKey: Key.blur) as? Double) ?? 4
        fontPostScript = UserDefaults.standard.string(forKey: Key.font)
        Typo.postScript = UserDefaults.standard.string(forKey: Key.font)

        if let data = UserDefaults.standard.data(forKey: Key.theme),
           let saved = try? JSONDecoder().decode(ThemeSettings.self, from: data) {
            theme = saved
        } else {
            theme = ThemeSettings()
        }
        Palette.apply(theme)
        if let data = try? Data(contentsOf: Self.backgroundURL) {
            background = UIImage(data: data)
        }
        loadFonts()
    }

    // MARK: - 背景

    func setBackground(_ image: UIImage?) {
        guard let image else {
            background = nil
            try? FileManager.default.removeItem(at: Self.backgroundURL)
            return
        }
        let maxSide: CGFloat = 1800
        let w = image.size.width, h = image.size.height
        let scale = min(1, maxSide / max(w, h))
        let size = CGSize(width: max(w * scale, 1), height: max(h * scale, 1))
        let renderer = UIGraphicsImageRenderer(size: size)
        let out = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        if let data = out.jpegData(compressionQuality: 0.9) {
            try? data.write(to: Self.backgroundURL, options: .atomic)
        }
        background = out
    }

    // MARK: - 字体

    func importFont(from url: URL) -> [VaultFont] {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        let fm = FileManager.default
        try? fm.createDirectory(at: Self.fontsDir, withIntermediateDirectories: true)
        let dest = Self.fontsDir.appendingPathComponent(url.lastPathComponent)
        if dest.path != url.path {
            try? fm.removeItem(at: dest)
            guard (try? fm.copyItem(at: url, to: dest)) != nil else { return [] }
        }

        let faces = register(file: dest)
        guard !faces.isEmpty else { return [] }
        fonts.removeAll { $0.file == dest.lastPathComponent }
        fonts.append(contentsOf: faces)
        saveFonts()
        return faces
    }

    /// 注册并读出这张字体文件里所有脸；返回家族名 + PostScript 名
    private func register(file: URL) -> [VaultFont] {
        var error: Unmanaged<CFError>?
        CTFontManagerRegisterFontsForURL(file as CFURL, .process, &error)

        guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(file as CFURL) as? [CTFontDescriptor] else {
            return []
        }
        var result: [VaultFont] = []
        for descriptor in descriptors {
            let family = CTFontDescriptorCopyAttribute(descriptor, kCTFontFamilyNameAttribute) as? String
            let postScript = CTFontDescriptorCopyAttribute(descriptor, kCTFontNameAttribute) as? String
            guard let family, let postScript else { continue }
            result.append(VaultFont(family: family, postScript: postScript, file: file.lastPathComponent))
        }
        return result
    }

    private func loadFonts() {
        let fm = FileManager.default
        try? fm.createDirectory(at: Self.fontsDir, withIntermediateDirectories: true)

        if let data = try? Data(contentsOf: Self.fontsIndexURL),
           let list = try? JSONDecoder().decode([VaultFont].self, from: data) {
            fonts = list
        }
        // 启动时重新注册一遍，保证每次冷启都能用
        for font in fonts {
            let url = Self.fontsDir.appendingPathComponent(font.file)
            if fm.fileExists(atPath: url.path) {
                var err: Unmanaged<CFError>?
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, &err)
            }
        }
        // 索引丢了就按目录重建
        if fonts.isEmpty,
           let names = try? fm.contentsOfDirectory(atPath: Self.fontsDir.path) {
            for name in names where ["ttf", "otf", "ttc"].contains((name as NSString).pathExtension.lowercased()) {
                fonts.append(contentsOf: register(file: Self.fontsDir.appendingPathComponent(name)))
            }
            saveFonts()
        }
    }

    private func saveFonts() {
        if let data = try? JSONEncoder().encode(fonts) {
            try? data.write(to: Self.fontsIndexURL, options: .atomic)
        }
    }

    func removeFont(_ font: VaultFont) {
        if fontPostScript == font.postScript { fontPostScript = nil }
        fonts.removeAll { $0.postScript == font.postScript }
        saveFonts()
    }

    func fontName(for postScript: String) -> String {
        fonts.first { $0.postScript == postScript }?.family ?? postScript
    }
}