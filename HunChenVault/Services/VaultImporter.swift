import Foundation
import CryptoKit
import AVFoundation
import ImageIO
import UIKit

/// 文件的搬运与识别：算指纹、读元信息、归位到对应分区。
struct VaultImporter {

    static func digest(of url: URL) -> String {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return "" }
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = try? handle.read(upToCount: 1 << 20)
            guard let chunk, !chunk.isEmpty else { break }
            hasher.update(data: chunk)
        }
        let hex = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        return String(hex.prefix(16))
    }

    /// 把外部文件搬进匣子，返回落库条目（不含封面，封面稍后异步补）
    /// categoryID 决定落在哪个分类，folder 是它的相对目录（内置是 Music，自定义是 Custom/xxx）
    static func ingest(url: URL, categoryID: String, folder folderRel: String) async -> VaultItem? {
        let fm = FileManager.default
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        var ext = url.pathExtension.lowercased()
        if ext.isEmpty { ext = "bin" }
        let kind = VaultKind.detect(ext)

        let digest = digest(of: url)
        let size = (try? fm.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0

        // 落地目录 + 去重命名
        let folder = VaultPaths.vault.appendingPathComponent(folderRel, isDirectory: true)
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)

        var base = url.deletingPathExtension().lastPathComponent
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if base.isEmpty { base = "未命名" }
        var dest = folder.appendingPathComponent("\(base).\(ext)")
        var n = 2
        while fm.fileExists(atPath: dest.path) {
            dest = folder.appendingPathComponent("\(base)-\(n).\(ext)")
            n += 1
        }

        do {
            try fm.copyItem(at: url, to: dest)
            // 局域网收件箱里的原件，搬完就删，避免下次重复入库
            if url.path.hasPrefix(VaultPaths.inbox.path) {
                try? fm.removeItem(at: url)
            }
        } catch {
            return nil
        }

        var item = VaultItem(
            category: categoryID,
            path: "\(folderRel)/\(dest.lastPathComponent)",
            title: dest.deletingPathExtension().lastPathComponent,
            ext: ext,
            byteSize: size,
            digest: digest
        )
        item.version = versionGuess(from: url.lastPathComponent)

        switch kind {
        case .wallpaper:
            if let size = pixelSize(of: dest) {
                item.pixelWidth = size.width
                item.pixelHeight = size.height
            }
        case .music:
            let info = await audioInfo(of: dest)
            item.duration = info.duration
            item.version = nil
            if let art = info.artwork { item.cover = try? saveCover(art, id: item.id) }
        default:
            break
        }
        // ipa 顺带把 App 自己的图标抓出来当封面
        if ext == "ipa", item.cover == nil,
           let data = IPAIcon.iconData(from: dest),
           let icon = UIImage(data: data),
           let name = try? saveIcon(icon, id: item.id) {
            item.cover = name
        }
        return item
    }

    /// 从文件名里猜版本号，比如 泰拉瑞亚1.4.6.0_附魔重做.ipa → 1.4.6.0
    static func versionGuess(from name: String) -> String? {
        let pattern = #"(\d+\.\d+(?:\.\d+){0,2})"#
        guard let re = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(name.startIndex..., in: name)
        guard let m = re.firstMatch(in: name, range: range),
              let r = Range(m.range(at: 1), in: name) else { return nil }
        return String(name[r])
    }

    static func pixelSize(of url: URL) -> (width: Int, height: Int)? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return (w, h)
    }

    static func audioInfo(of url: URL) async -> (duration: Double?, artwork: UIImage?) {
        let asset = AVURLAsset(url: url)
        var duration: Double?
        if let d = try? await asset.load(.duration), d.isNumeric {
            duration = CMTimeGetSeconds(d)
        }
        var artwork: UIImage?
        if let metas = try? await asset.load(.commonMetadata) {
            for meta in metas where meta.commonKey == .commonKeyArtwork {
                if let data = try? await meta.load(.dataValue), let img = UIImage(data: data) {
                    artwork = img
                    break
                }
            }
        }
        return (duration, artwork)
    }

    static func saveCover(_ image: UIImage, id: UUID) throws -> String {
        let maxSide: CGFloat = 600
        let w = image.size.width, h = image.size.height
        let scale = min(1, maxSide / max(w, h))
        let newSize = CGSize(width: w * scale, height: h * scale)
        let renderer = UIGraphicsImageRenderer(size: newSize)
        let resized = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: newSize)) }
        guard let data = resized.jpegData(compressionQuality: 0.82) else {
            throw NSError(domain: "vault.cover", code: -1)
        }
        let name = "\(id.uuidString).jpg"
        try data.write(to: VaultPaths.covers.appendingPathComponent(name))
        return name
    }

    /// 应用图标保留透明通道，所以存 png
    static func saveIcon(_ image: UIImage, id: UUID) throws -> String {
        let maxSide: CGFloat = 256
        let w = image.size.width, h = image.size.height
        guard w > 0, h > 0 else { throw NSError(domain: "vault.icon", code: -1) }
        let scale = min(1, maxSide / max(w, h))
        let newSize = CGSize(width: max(w * scale, 1), height: max(h * scale, 1))
        let renderer = UIGraphicsImageRenderer(size: newSize)
        let resized = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: newSize)) }
        guard let data = resized.pngData() else {
            throw NSError(domain: "vault.icon", code: -2)
        }
        let name = "\(id.uuidString)-icon.png"
        try data.write(to: VaultPaths.covers.appendingPathComponent(name))
        return name
    }

    static func coverImage(named name: String?) -> UIImage? {
        guard let name else { return nil }
        return UIImage(contentsOfFile: VaultPaths.covers.appendingPathComponent(name).path)
    }
}