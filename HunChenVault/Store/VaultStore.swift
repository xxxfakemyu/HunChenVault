import Foundation
import SwiftUI
import UIKit
import Combine

@MainActor
final class VaultStore: ObservableObject {
    @Published private(set) var items: [VaultItem] = []
    @Published private(set) var categories: [VaultCategory] = VaultCategory.allBuiltin
    @Published var query: String = ""
    @Published var selectedCategory: String? = nil
    @Published var importing = false
    @Published var lastMessage: String?

    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }()
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    init() {
        VaultPaths.prepare()
        loadCategories()
        load()
        rebuildIfNeeded()
    }

    // MARK: - 分类

    func category(_ id: String) -> VaultCategory? {
        categories.first { $0.id == id }
    }

    func name(of id: String) -> String {
        category(id)?.name ?? VaultKind.other.title
    }

    func symbol(of id: String) -> String {
        category(id)?.symbol ?? "doc"
    }

    func folder(of id: String) -> String {
        category(id)?.folder ?? VaultKind.other.folder
    }

    func count(of id: String) -> Int {
        items.filter { $0.category == id }.count
    }

    @discardableResult
    func addCategory(_ rawName: String) -> VaultCategory? {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let raw = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let id = "c" + String(raw.prefix(8))
        let cat = VaultCategory(id: id, name: name, symbol: "folder", folder: "Custom/\(id)", builtin: false)
        let dir = VaultPaths.vault.appendingPathComponent(cat.folder, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        categories.append(cat)
        saveCategories()
        return cat
    }

    func renameCategory(_ id: String, to rawName: String) {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let idx = categories.firstIndex(where: { $0.id == id }) else { return }
        // 只改显示名，文件夹不动，文件不会跟着搬家
        categories[idx].name = name
        saveCategories()
    }

    /// 删自定义分类：里面的东西先归到「其他」，不会跟着消失
    func deleteCategory(_ id: String) -> Bool {
        guard let idx = categories.firstIndex(where: { $0.id == id }), !categories[idx].builtin else { return false }
        let fallback = VaultKind.other.rawValue
        for item in items where item.category == id {
            move(item, to: fallback)
        }
        let folder = categories[idx].folder
        categories.remove(at: idx)
        saveCategories()
        let dir = VaultPaths.vault.appendingPathComponent(folder, isDirectory: true)
        if let left = try? FileManager.default.contentsOfDirectory(atPath: dir.path), left.isEmpty {
            try? FileManager.default.removeItem(at: dir)
        }
        return true
    }

    private func loadCategories() {
        var stored: [VaultCategory] = []
        if let data = try? Data(contentsOf: VaultPaths.categoriesFile),
           let list = try? decoder.decode([VaultCategory].self, from: data) {
            stored = list
        }
        // 内置五类永远在场，名字用用户改过的
        var merged: [VaultCategory] = []
        for template in VaultCategory.allBuiltin {
            if let s = stored.first(where: { $0.id == template.id }) {
                merged.append(VaultCategory(id: template.id, name: s.name, symbol: template.symbol,
                                            folder: template.folder, builtin: true))
            } else {
                merged.append(template)
            }
        }
        merged += stored.filter { $0.builtin == false && !$0.id.isEmpty }

        // 目录里存在但索引里没有的自定义分类，捡回来
        if let subs = try? FileManager.default.contentsOfDirectory(atPath: VaultPaths.customRoot.path) {
            for sub in subs where !sub.hasPrefix(".") {
                let rel = "Custom/\(sub)"
                if !merged.contains(where: { $0.folder == rel }) {
                    merged.append(VaultCategory(id: sub, name: sub, symbol: "folder", folder: rel, builtin: false))
                }
            }
        }
        categories = merged
        ensureFolders()
        saveCategories()
    }

    private func ensureFolders() {
        for cat in categories {
            try? FileManager.default.createDirectory(
                at: VaultPaths.vault.appendingPathComponent(cat.folder, isDirectory: true),
                withIntermediateDirectories: true
            )
        }
    }

    private func saveCategories() {
        guard let data = try? encoder.encode(categories) else { return }
        try? data.write(to: VaultPaths.categoriesFile, options: .atomic)
    }

    // MARK: - 过滤

    var filtered: [VaultItem] {
        var list = items
        if let cat = selectedCategory {
            list = list.filter { $0.category == cat }
        }
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        if !q.isEmpty {
            list = list.filter {
                $0.title.lowercased().contains(q)
                || $0.tags.joined(separator: " ").lowercased().contains(q)
                || $0.note.lowercased().contains(q)
                || $0.ext.contains(q)
            }
        }
        return list.sorted { $0.addedAt > $1.addedAt }
    }

    /// 当前该往哪个分类导：分类页里就进这一类，首页就按扩展名自动识别
    var importTargetCategory: String {
        if let selectedCategory { return selectedCategory }
        return VaultKind.other.rawValue
    }

    // MARK: - 持久化

    private func load() {
        guard let data = try? Data(contentsOf: VaultPaths.indexFile),
              let list = try? decoder.decode([VaultItem].self, from: data) else { return }
        items = list
    }

    private func save() {
        guard let data = try? encoder.encode(items) else { return }
        try? data.write(to: VaultPaths.indexFile, options: .atomic)
    }

    // MARK: - 导入

    func importFiles(_ urls: [URL], into categoryID: String? = nil) {
        guard !urls.isEmpty else { return }
        importing = true
        Task {
            var added = 0
            for url in urls {
                let ext = url.pathExtension.lowercased()
                let guess = categoryID ?? VaultKind.detect(ext.isEmpty ? "bin" : ext).rawValue
                let target = category(guess)?.id ?? VaultKind.other.rawValue
                guard let item = await VaultImporter.ingest(
                    url: url,
                    categoryID: target,
                    folder: folder(of: target)
                ) else { continue }
                // 同一指纹视为重复
                if items.contains(where: { $0.digest == item.digest && !item.digest.isEmpty }) {
                    try? FileManager.default.removeItem(at: item.fileURL)
                    continue
                }
                items.append(item)
                added += 1
            }
            importing = false
            save()
            lastMessage = added > 0 ? "已收下 \(added) 件" : "没有新增"
        }
    }

    /// 局域网传进来的文件先落在 Inbox，再统一入库
    func drainInbox() {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: VaultPaths.inbox.path), !names.isEmpty else { return }
        let urls = names.map { VaultPaths.inbox.appendingPathComponent($0) }
        importFiles(urls, into: nil)
    }

    // MARK: - 维护

    func delete(_ item: VaultItem) {
        try? FileManager.default.removeItem(at: item.fileURL)
        if let cover = item.cover {
            try? FileManager.default.removeItem(at: VaultPaths.covers.appendingPathComponent(cover))
        }
        items.removeAll { $0.id == item.id }
        save()
    }

    func rename(_ item: VaultItem, to newTitle: String) {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != item.title,
              let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
        var target = items[idx]
        let folderRel = folder(of: target.category)
        let folderURL = VaultPaths.vault.appendingPathComponent(folderRel, isDirectory: true)
        let newURL = folderURL.appendingPathComponent("\(trimmed).\(target.ext)")
        do {
            try FileManager.default.moveItem(at: target.fileURL, to: newURL)
            target.title = trimmed
            target.path = "\(folderRel)/\(newURL.lastPathComponent)"
            items[idx] = target
            save()
        } catch {
            lastMessage = "改名失败"
        }
    }

    /// 把一件东西挪到另一个分类
    func move(_ item: VaultItem, to categoryID: String) {
        guard item.category != categoryID,
              let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
        let fm = FileManager.default
        let folderRel = folder(of: categoryID)
        let dir = VaultPaths.vault.appendingPathComponent(folderRel, isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)

        let base = item.fileURL.deletingPathExtension().lastPathComponent
        var dest = dir.appendingPathComponent(item.fileURL.lastPathComponent)
        var n = 2
        while fm.fileExists(atPath: dest.path) {
            dest = dir.appendingPathComponent("\(base)-\(n).\(item.ext)")
            n += 1
        }
        do {
            try fm.moveItem(at: item.fileURL, to: dest)
            items[idx].category = categoryID
            items[idx].path = "\(folderRel)/\(dest.lastPathComponent)"
            save()
            lastMessage = "已移到「\(name(of: categoryID))」"
        } catch {
            lastMessage = "移动失败"
        }
    }

    func update(_ item: VaultItem, tags: [String]? = nil, note: String? = nil) {
        guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
        if let tags { items[idx].tags = tags }
        if let note { items[idx].note = note }
        save()
    }

    /// 索引丢了也能从文件重建——文件本体永远不动
    func rebuildIndex() {
        let fm = FileManager.default
        ensureFolders()
        var found: [VaultItem] = []
        for cat in categories {
            let dir = VaultPaths.vault.appendingPathComponent(cat.folder, isDirectory: true)
            guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { continue }
            for name in names where !name.hasPrefix(".") {
                let url = dir.appendingPathComponent(name)
                let attrs = try? fm.attributesOfItem(atPath: url.path)
                let size = (attrs?[.size] as? Int64) ?? 0
                let ext = url.pathExtension.lowercased()
                found.append(VaultItem(
                    category: cat.id,
                    path: "\(cat.folder)/\(name)",
                    title: url.deletingPathExtension().lastPathComponent,
                    ext: ext,
                    byteSize: size,
                    digest: "",
                    addedAt: (attrs?[.creationDate] as? Date) ?? Date()
                ))
            }
        }
        items = found.sorted { $0.addedAt > $1.addedAt }
        save()
        lastMessage = "已重建索引，共 \(found.count) 件"
    }

    private var scanningIcons = false

    /// 老条目静默补应用图标：只在闲着的时候扫，扫到就补，不打断使用
    func scanMissingIcons() {
        guard !scanningIcons else { return }
        let pending = items.filter { $0.ext == "ipa" && $0.cover == nil }
        guard !pending.isEmpty else { return }
        scanningIcons = true
        Task {
            for item in pending {
                let url = item.fileURL
                let data = await Task.detached(priority: .utility) {
                    IPAIcon.iconData(from: url)
                }.value
                if let data, let image = UIImage(data: data),
                   let name = try? VaultImporter.saveIcon(image, id: item.id),
                   let idx = items.firstIndex(where: { $0.id == item.id }) {
                    items[idx].cover = name
                    save()
                }
                try? await Task.sleep(nanoseconds: 120_000_000)
            }
            scanningIcons = false
        }
    }

    private func rebuildIfNeeded() {
        if items.isEmpty && !((try? FileManager.default.contentsOfDirectory(atPath: VaultPaths.vault.path)) ?? []).isEmpty {
            rebuildIndex()
        }
    }

    var totalSizeText: String {
        let total = items.reduce(Int64(0)) { $0 + $1.byteSize }
        return ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
    }
}