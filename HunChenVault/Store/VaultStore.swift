import Foundation
import SwiftUI
import Combine

@MainActor
final class VaultStore: ObservableObject {
    @Published private(set) var items: [VaultItem] = []
    @Published var query: String = ""
    @Published var selectedKind: VaultKind? = nil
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
        load()
        rebuildIfNeeded()
    }

    // MARK: - 过滤

    var filtered: [VaultItem] {
        var list = items
        if let kind = selectedKind {
            list = list.filter { $0.kind == kind }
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

    func count(of kind: VaultKind) -> Int {
        items.filter { $0.kind == kind }.count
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

    func importFiles(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        importing = true
        Task {
            var added = 0
            for url in urls {
                if let item = await VaultImporter.ingest(url: url) {
                    // 同一指纹视为重复
                    if items.contains(where: { $0.digest == item.digest && !item.digest.isEmpty }) {
                        try? FileManager.default.removeItem(at: item.fileURL)
                        continue
                    }
                    items.append(item)
                    added += 1
                }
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
        importFiles(urls)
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
        let folder = target.fileURL.deletingLastPathComponent()
        let newURL = folder.appendingPathComponent("\(trimmed).\(target.ext)")
        do {
            try FileManager.default.moveItem(at: target.fileURL, to: newURL)
            target.title = trimmed
            target.path = "\(target.kind.folder)/\(newURL.lastPathComponent)"
            items[idx] = target
            save()
        } catch {
            lastMessage = "改名失败"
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
        var found: [VaultItem] = []
        for kind in VaultKind.allCases {
            let dir = VaultPaths.vault.appendingPathComponent(kind.folder, isDirectory: true)
            guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { continue }
            for name in names where !name.hasPrefix(".") {
                let url = dir.appendingPathComponent(name)
                let attrs = try? fm.attributesOfItem(atPath: url.path)
                let size = (attrs?[.size] as? Int64) ?? 0
                let ext = url.pathExtension.lowercased()
                found.append(VaultItem(
                    kind: kind,
                    path: "\(kind.folder)/\(name)",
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