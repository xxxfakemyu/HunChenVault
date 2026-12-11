import SwiftUI
import UIKit
import CoreText

@MainActor
final class UISettings: ObservableObject {
    @Published var background: UIImage?
    @Published var dim: Double {
        didSet { defaults.set(dim, forKey: Key.dim) }
    }
    @Published var blur: Double {
        didSet { defaults.set(blur, forKey: Key.blur) }
    }
    @Published var fontFamily: String? {
        didSet {
            Typo.family = fontFamily
            if let fontFamily {
                defaults.set(fontFamily, forKey: Key.font)
            } else {
                defaults.removeObject(forKey: Key.font)
            }
        }
    }
    @Published private(set) var installedFonts: [String] = []

    private enum Key {
        static let dim = "bg.dim"
        static let blur = "bg.blur"
        static let font = "ui.font"
    }

    private let defaults = UserDefaults.standard

    static var backgroundURL: URL {
        VaultPaths.documents.appendingPathComponent("background.jpg")
    }
    static var fontsDir: URL {
        VaultPaths.documents.appendingPathComponent("Fonts", isDirectory: true)
    }

    init() {
        dim = (UserDefaults.standard.object(forKey: Key.dim) as? Double) ?? 0.42
        blur = (UserDefaults.standard.object(forKey: Key.blur) as? Double) ?? 4
        fontFamily = UserDefaults.standard.string(forKey: Key.font)
        Typo.family = fontFamily
        if let data = try? Data(contentsOf: Self.backgroundURL) {
            background = UIImage(data: data)
        }
        registerStoredFonts()
    }

    // MARK: - 背景

    func setBackground(_ image: UIImage?) {
        guard let image else {
            background = nil
            try? FileManager.default.removeItem(at: Self.backgroundURL)
            return
        }
        // 压到 1800 宽，够铺满也不用几十兆
        let maxSide: CGFloat = 1800
        let w = image.size.width, h = image.size.height
        let scale = min(1, maxSide / max(w, h))
        let size = CGSize(width: w * scale, height: h * scale)
        let renderer = UIGraphicsImageRenderer(size: size)
        let out = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        if let data = out.jpegData(compressionQuality: 0.9) {
            try? data.write(to: Self.backgroundURL, options: .atomic)
        }
        background = out
    }

    // MARK: - 字体

    func importFont(from url: URL) -> String? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        let fm = FileManager.default
        try? fm.createDirectory(at: Self.fontsDir, withIntermediateDirectories: true)
        let dest = Self.fontsDir.appendingPathComponent(url.lastPathComponent)
        try? fm.removeItem(at: dest)
        guard (try? fm.copyItem(at: url, to: dest)) != nil else { return nil }
        return register(file: dest)
    }

    @discardableResult
    private func register(file: URL) -> String? {
        var error: Unmanaged<CFError>?
        CTFontManagerRegisterFontsForURL(file as CFURL, .process, &error)
        guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(file as CFURL) as? [CTFontDescriptor],
              let first = descriptors.first,
              let family = CTFontDescriptorCopyAttribute(first, kCTFontFamilyNameAttribute) as? String
        else { return nil }
        if !installedFonts.contains(family) {
            installedFonts.append(family)
        }
        return family
    }

    private func registerStoredFonts() {
        let fm = FileManager.default
        try? fm.createDirectory(at: Self.fontsDir, withIntermediateDirectories: true)
        guard let names = try? fm.contentsOfDirectory(atPath: Self.fontsDir.path) else { return }
        for name in names.sorted() where ["ttf", "otf", "ttc"].contains((name as NSString).pathExtension.lowercased()) {
            register(file: Self.fontsDir.appendingPathComponent(name))
        }
    }

    func removeFont(_ family: String) {
        if fontFamily == family { fontFamily = nil }
        installedFonts.removeAll { $0 == family }
    }
}