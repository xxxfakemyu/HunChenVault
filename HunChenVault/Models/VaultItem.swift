import Foundation
import SwiftUI

/// 内置五类的模板定义。用户的分类以 VaultCategory 为准，这个枚举只负责初始值和自动识别。
enum VaultKind: String, Codable, CaseIterable, Identifiable {
    case music
    case wallpaper
    case package
    case save
    case other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .music: return "音乐"
        case .wallpaper: return "壁纸"
        case .package: return "包"
        case .save: return "存档"
        case .other: return "其他"
        }
    }

    var symbol: String {
        switch self {
        case .music: return "music.note"
        case .wallpaper: return "photo"
        case .package: return "shippingbox"
        case .save: return "externaldrive"
        case .other: return "doc"
        }
    }

    /// 内置分类的目录名。改名不动这里，所以老数据不会丢。
    var folder: String {
        switch self {
        case .music: return "Music"
        case .wallpaper: return "Wallpaper"
        case .package: return "Package"
        case .save: return "Save"
        case .other: return "Other"
        }
    }

    var template: VaultCategory {
        VaultCategory(id: rawValue, name: title, symbol: symbol, folder: folder, builtin: true)
    }

    /// 扩展名 → 内置分类，只在没有指定分类时用来兜底
    static func detect(_ ext: String) -> VaultKind {
        switch ext.lowercased() {
        case "mp3", "m4a", "flac", "wav", "aac", "aiff", "alac", "ogg", "opus", "wma":
            return .music
        case "png", "jpg", "jpeg", "heic", "heif", "webp", "gif", "tiff", "tendies", "bdi":
            return .wallpaper
        case "ipa", "apk", "deb", "dylib", "lua", "tweak", "framework", "zip", "7z", "rar", "tar", "gz", "mobileconfig":
            return .package
        case "sav", "sgta", "sgtb", "save", "wld", "plr", "bak", "dat", "slot":
            return .save
        default:
            return .other
        }
    }
}

/// 用户可改名、可新增的分类
struct VaultCategory: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var symbol: String
    /// 相对 Documents/Vault 的目录。内置五类固定，自定义是 Custom/<id>，改名也不动文件夹。
    var folder: String
    var builtin: Bool

    static var allBuiltin: [VaultCategory] { VaultKind.allCases.map { $0.template } }
}

struct VaultItem: Codable, Identifiable, Hashable {
    var id: UUID
    /// 分类 id，对应 VaultCategory.id
    var category: String
    /// 相对 Documents/Vault 的路径
    var path: String
    var title: String
    var ext: String
    var byteSize: Int64
    /// SHA256 前 16 位，用来判重和比对
    var digest: String
    var addedAt: Date
    var tags: [String]
    var note: String
    var version: String?
    var pixelWidth: Int?
    var pixelHeight: Int?
    var duration: Double?
    /// 缓存的封面图文件名（Covers 目录下）
    var cover: String?

    init(
        id: UUID = UUID(),
        category: String = VaultKind.other.rawValue,
        path: String,
        title: String,
        ext: String,
        byteSize: Int64,
        digest: String,
        addedAt: Date = Date(),
        tags: [String] = [],
        note: String = "",
        version: String? = nil,
        pixelWidth: Int? = nil,
        pixelHeight: Int? = nil,
        duration: Double? = nil,
        cover: String? = nil
    ) {
        self.id = id
        self.category = category
        self.path = path
        self.title = title
        self.ext = ext
        self.byteSize = byteSize
        self.digest = digest
        self.addedAt = addedAt
        self.tags = tags
        self.note = note
        self.version = version
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.duration = duration
        self.cover = cover
    }

    var fileURL: URL { VaultPaths.vault.appendingPathComponent(path) }

    var isAudio: Bool { Self.audioExts.contains(ext.lowercased()) }
    var isImage: Bool { Self.imageExts.contains(ext.lowercased()) }
    var isPackage: Bool { Self.packageExts.contains(ext.lowercased()) }

    static let audioExts: Set<String> = ["mp3", "m4a", "flac", "wav", "aac", "aiff", "alac", "ogg", "opus", "wma"]
    static let imageExts: Set<String> = ["png", "jpg", "jpeg", "heic", "heif", "webp", "gif", "tiff", "tendies", "bdi"]
    static let packageExts: Set<String> = ["ipa", "apk", "deb", "dylib", "lua", "tweak", "framework", "mobileconfig"]

    var sizeText: String {
        let f = ByteCountFormatter()
        f.countStyle = .file
        return f.string(fromByteCount: byteSize)
    }

    var subtitle: String {
        if let v = version, !v.isEmpty { return "v\(v) · \(sizeText)" }
        if let d = duration, d > 0 { return "\(Self.timeText(d)) · \(sizeText)" }
        if let w = pixelWidth, let h = pixelHeight { return "\(w)×\(h) · \(sizeText)" }
        return sizeText
    }

    static func timeText(_ s: Double) -> String {
        guard s.isFinite, s > 0 else { return "0:00" }
        let total = Int(s.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

extension VaultItem {
    enum CodingKeys: String, CodingKey {
        case id, category, kind, path, title, ext, byteSize, digest
        case addedAt, tags, note, version, pixelWidth, pixelHeight, duration, cover
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        // 老索引里只有 kind，迁到 category
        if let cat = try c.decodeIfPresent(String.self, forKey: .category) {
            category = cat
        } else if let legacy = try c.decodeIfPresent(VaultKind.self, forKey: .kind) {
            category = legacy.rawValue
        } else {
            category = VaultKind.other.rawValue
        }
        path = try c.decode(String.self, forKey: .path)
        title = try c.decode(String.self, forKey: .title)
        ext = try c.decode(String.self, forKey: .ext)
        byteSize = try c.decode(Int64.self, forKey: .byteSize)
        digest = try c.decode(String.self, forKey: .digest)
        addedAt = try c.decode(Date.self, forKey: .addedAt)
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        version = try c.decodeIfPresent(String.self, forKey: .version)
        pixelWidth = try c.decodeIfPresent(Int.self, forKey: .pixelWidth)
        pixelHeight = try c.decodeIfPresent(Int.self, forKey: .pixelHeight)
        duration = try c.decodeIfPresent(Double.self, forKey: .duration)
        cover = try c.decodeIfPresent(String.self, forKey: .cover)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(category, forKey: .category)
        try c.encode(path, forKey: .path)
        try c.encode(title, forKey: .title)
        try c.encode(ext, forKey: .ext)
        try c.encode(byteSize, forKey: .byteSize)
        try c.encode(digest, forKey: .digest)
        try c.encode(addedAt, forKey: .addedAt)
        try c.encode(tags, forKey: .tags)
        try c.encode(note, forKey: .note)
        try c.encodeIfPresent(version, forKey: .version)
        try c.encodeIfPresent(pixelWidth, forKey: .pixelWidth)
        try c.encodeIfPresent(pixelHeight, forKey: .pixelHeight)
        try c.encodeIfPresent(duration, forKey: .duration)
        try c.encodeIfPresent(cover, forKey: .cover)
    }
}

enum VaultPaths {
    static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
    static var vault: URL { documents.appendingPathComponent("Vault", isDirectory: true) }
    static var covers: URL { documents.appendingPathComponent("Covers", isDirectory: true) }
    static var inbox: URL { documents.appendingPathComponent("Inbox", isDirectory: true) }
    static var indexFile: URL { documents.appendingPathComponent("vault_index.json") }
    static var categoriesFile: URL { documents.appendingPathComponent("categories.json") }
    static var customRoot: URL { vault.appendingPathComponent("Custom", isDirectory: true) }

    static func prepare() {
        for url in [vault, covers, inbox, customRoot] {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        for kind in VaultKind.allCases {
            try? FileManager.default.createDirectory(
                at: vault.appendingPathComponent(kind.folder, isDirectory: true),
                withIntermediateDirectories: true
            )
        }
    }
}