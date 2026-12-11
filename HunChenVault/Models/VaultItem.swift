import Foundation
import SwiftUI

/// 匣里的五个分区。加东西不用想放哪，导入时按类型自动归位。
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

    /// 沙盒里对应的子目录
    var folder: String {
        switch self {
        case .music: return "Music"
        case .wallpaper: return "Wallpaper"
        case .package: return "Package"
        case .save: return "Save"
        case .other: return "Other"
        }
    }

    /// 扩展名 → 分区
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

struct VaultItem: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var kind: VaultKind
    /// 相对 Documents/Vault 的路径
    var path: String
    var title: String
    var ext: String
    var byteSize: Int64
    /// SHA256 前 16 位，用来判重和比对
    var digest: String
    var addedAt: Date = Date()
    var tags: [String] = []
    var note: String = ""
    var version: String?
    var pixelWidth: Int?
    var pixelHeight: Int?
    var duration: Double?
    /// 缓存的封面图文件名（Covers 目录下）
    var cover: String?

    var fileURL: URL { VaultPaths.vault.appendingPathComponent(path) }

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

enum VaultPaths {
    static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
    static var vault: URL { documents.appendingPathComponent("Vault", isDirectory: true) }
    static var covers: URL { documents.appendingPathComponent("Covers", isDirectory: true) }
    static var inbox: URL { documents.appendingPathComponent("Inbox", isDirectory: true) }
    static var indexFile: URL { documents.appendingPathComponent("vault_index.json") }

    static func prepare() {
        for url in [vault, covers, inbox] {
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