import SwiftUI
import UIKit
import UniformTypeIdentifiers

private enum EditOutcome {
    case ok(URL)
    case fail(String)
}

/// 看 ipa 里面有什么，顺手改一改，再另存成一个新包。
struct IPAEditorView: View {
    let item: VaultItem
    var onClose: () -> Void

    @EnvironmentObject private var store: VaultStore
    @Environment(\.dismiss) private var dismiss

    @State private var reader: ZipReader?
    @State private var path = ""
    @State private var removed: Set<String> = []
    @State private var renamed: [String: String] = [:]
    @State private var replaced: [String: URL] = [:]
    @State private var busy = false
    @State private var hint: String?
    @State private var renameTarget: ZipEntryInfo?
    @State private var renameText = ""
    @State private var unreadable = false

    private var changes: Int { removed.count + renamed.count + replaced.count }

    var body: some View {
        ZStack(alignment: .top) {
            Palette.bg.ignoresSafeArea()

            VStack(spacing: 0) {
                header
                if unreadable {
                    emptyState
                } else {
                    breadcrumb
                    list
                    bottomBar
                }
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
            }
        }
        .task {
            reader = ZipReader(url: item.fileURL)
            unreadable = (reader == nil)
        }
        .alert("重命名", isPresented: Binding(
            get: { renameTarget != nil },
            set: { if !$0 { renameTarget = nil } }
        )) {
            TextField("新名字", text: $renameText)
            Button("取消", role: .cancel) { renameTarget = nil }
            Button("改") {
                if let target = renameTarget {
                    applyRename(target)
                }
                renameTarget = nil
            }
        }
    }

    // MARK: - 顶栏

    private var header: some View {
        HStack(spacing: 8) {
            IconButton(symbol: path.isEmpty ? "xmark" : "chevron.left") {
                if path.isEmpty {
                    dismiss()
                    onClose()
                } else {
                    path = parent(of: path)
                }
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(vFont(16, .semibold))
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                Text(reader.map { "\($0.entries.count) 个条目" } ?? "读不出来")
                    .font(vFont(10.5))
                    .foregroundStyle(Palette.sub)
            }
            Spacer(minLength: 4)
            if changes > 0 {
                Text("改动 \(changes)")
                    .font(vFont(10.5, .medium))
                    .foregroundStyle(Palette.accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Palette.accent.opacity(0.14)))
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    private var breadcrumb: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                Button {
                    path = ""
                } label: {
                    Text("根目录")
                        .font(vFont(11, path.isEmpty ? .semibold : .regular))
                        .foregroundStyle(path.isEmpty ? Palette.text : Palette.sub)
                }
                .buttonStyle(.plain)

                ForEach(crumbs) { crumb in
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8))
                        .foregroundStyle(Palette.sub.opacity(0.6))
                    Text(crumb.name)
                        .font(vFont(11, crumb.path == path ? .semibold : .regular))
                        .foregroundStyle(crumb.path == path ? Palette.text : Palette.sub)
                        .onTapGesture { path = crumb.path }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
    }

    private struct Crumb: Identifiable {
        var name: String
        var path: String
        var id: String { path }
    }

    private var crumbs: [Crumb] {
        guard !path.isEmpty else { return [] }
        var out: [Crumb] = []
        var acc = ""
        for part in path.split(separator: "/") {
            acc += part + "/"
            out.append(Crumb(name: String(part), path: acc))
        }
        return out
    }

    private var list: some View {
        let counts = dirCounts
        return ScrollView {
            LazyVStack(spacing: 6) {
                ForEach(children) { entry in
                    row(entry, counts: counts)
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 20)
        }
    }

    private func row(_ entry: ZipEntryInfo, counts: [String: Int]) -> some View {
        HStack(spacing: 10) {
            Image(systemName: entry.isDir ? "folder" : symbol(for: entry))
                .font(.system(size: 13))
                .foregroundStyle(entry.isDir ? Palette.accent : Palette.sub)
                .frame(width: 18)

            VStack(alignment: .leading, spacing: 1) {
                Text(entry.fileName)
                    .font(vFont(12.5))
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                HStack(spacing: 5) {
                    if renamed[entry.name] != nil {
                        Text("改自 \(entry.fileName)")
                            .foregroundStyle(Palette.accent)
                    } else if replaced[entry.name] != nil {
                        Text("已替换")
                            .foregroundStyle(Palette.ok)
                    } else if entry.isDir {
                        Text("\(counts[entry.name] ?? 0) 项")
                            .foregroundStyle(Palette.sub)
                    } else {
                        Text(entry.sizeText)
                            .foregroundStyle(Palette.sub)
                    }
                }
                .font(vFont(10))
            }

            Spacer(minLength: 0)

            if entry.isDir {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Palette.sub.opacity(0.7))
            } else {
                Menu {
                    Button {
                        export(entry)
                    } label: { Label("导出到匣子", systemImage: "square.and.arrow.down") }
                    Button {
                        pickReplacement(entry)
                    } label: { Label("替换为新文件…", systemImage: "arrow.triangle.2.circlepath") }
                    Button {
                        renameText = entry.fileName
                        renameTarget = entry
                    } label: { Label("重命名", systemImage: "pencil") }
                    Button(role: .destructive) {
                        deleteEntry(entry)
                    } label: { Label("删除", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Palette.sub)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Palette.cardLift))
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 11).fill(Palette.card))
        .contentShape(Rectangle())
        .onTapGesture {
            if entry.isDir { path = entry.name }
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 10) {
            Button {
                save()
            } label: {
                HStack(spacing: 6) {
                    if busy {
                        ProgressView().scaleEffect(0.7)
                    } else {
                        Image(systemName: "square.and.arrow.down.on.square")
                    }
                    Text(busy ? "正在打包…" : "另存为新包")
                }
                .font(vFont(14, .semibold))
                .foregroundStyle(Palette.bg)
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(RoundedRectangle(cornerRadius: 12).fill(Palette.accent.opacity(busy || changes == 0 ? 0.35 : 1)))
            }
            .buttonStyle(.plain)
            .disabled(busy || changes == 0 || reader == nil)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Palette.bgLift.opacity(0.9))
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: "archivebox")
                .font(.system(size: 38, weight: .thin))
                .foregroundStyle(Palette.sub.opacity(0.6))
            Text("这个包打不开")
                .font(vFont(14, .medium))
                .foregroundStyle(Palette.sub)
            Text("可能是加密包，或者不是标准 ipa")
                .font(vFont(11.5))
                .foregroundStyle(Palette.sub.opacity(0.7))
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 目录

    private var children: [ZipEntryInfo] {
        guard let reader else { return [] }
        var dirs: [ZipEntryInfo] = []
        var files: [ZipEntryInfo] = []
        var seen = Set<String>()

        for entry in reader.entries {
            guard entry.name.hasPrefix(path), !removed.contains(entry.name) else { continue }
            let rest = String(entry.name.dropFirst(path.count))
            guard !rest.isEmpty else { continue }
            if let slash = rest.firstIndex(of: "/") {
                let dirName = String(rest[...slash])
                let full = path + dirName
                guard seen.insert(full).inserted else { continue }
                dirs.append(ZipEntryInfo(name: full, method: 0, crc: 0, compressedSize: 0, size: 0, localOffset: 0))
            } else {
                files.append(entry)
            }
        }
        dirs.sort { $0.name < $1.name }
        files.sort { $0.name < $1.name }
        return dirs + files
    }

    /// 每个目录里有多少个文件，文件夹就不显示 0 KB 了
    private var dirCounts: [String: Int] {
        guard let reader else { return [:] }
        var counts: [String: Int] = [:]
        for entry in reader.entries where !entry.isDir && !removed.contains(entry.name) {
            var parts = entry.name.split(separator: "/").map(String.init)
            guard parts.count > 1 else { continue }
            parts.removeLast()
            var acc = ""
            for part in parts {
                acc += part + "/"
                counts[acc, default: 0] += 1
            }
        }
        return counts
    }

    private func parent(of p: String) -> String {
        var parts = p.split(separator: "/").map(String.init)
        guard !parts.isEmpty else { return "" }
        parts.removeLast()
        return parts.isEmpty ? "" : parts.joined(separator: "/") + "/"
    }

    private func symbol(for entry: ZipEntryInfo) -> String {
        switch entry.ext {
        case "plist", "strings", "json": return "doc.text"
        case "png", "jpg", "jpeg": return "photo"
        case "car": return "square.stack.3d.up"
        case "dylib", "framework": return "shippingbox"
        case "lua", "txt", "md": return "curlybraces"
        case "": return "gearshape"
        default: return "doc"
        }
    }

    // MARK: - 操作

    private func applyRename(_ target: ZipEntryInfo) {
        let trimmed = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != target.fileName else { return }
        let dir = (target.name as NSString).deletingLastPathComponent
        let newName = dir.isEmpty ? trimmed : dir + "/" + trimmed
        renamed[target.name] = newName
        showHint("改好了，另存后生效")
    }

    private func deleteEntry(_ entry: ZipEntryInfo) {
        guard let reader else { return }
        if entry.isDir {
            for e in reader.entries where e.name.hasPrefix(entry.name) {
                removed.insert(e.name)
                replaced[e.name] = nil
                renamed[e.name] = nil
            }
        } else {
            removed.insert(entry.name)
            replaced[entry.name] = nil
            renamed[entry.name] = nil
        }
        showHint("标了删除，另存后生效")
    }

    private func export(_ entry: ZipEntryInfo) {
        guard let reader else { return }
        Task {
            busy = true
            let result: EditOutcome = await Task.detached(priority: .userInitiated) { () -> EditOutcome in
                guard let data = reader.data(for: entry) else { return .fail("这个文件读不出来") }
                let fm = FileManager.default
                let dir = VaultPaths.inbox
                try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
                var dest = dir.appendingPathComponent(entry.fileName.isEmpty ? "解出文件" : entry.fileName)
                var n = 2
                let base = (entry.fileName as NSString).deletingPathExtension
                while fm.fileExists(atPath: dest.path) {
                    let name = entry.ext.isEmpty ? "\(base)-\(n)" : "\(base)-\(n).\(entry.ext)"
                    dest = dir.appendingPathComponent(name)
                    n += 1
                }
                do {
                    try data.write(to: dest)
                    return .ok(dest)
                } catch {
                    return .fail("存不下了，检查空间")
                }
            }.value
            busy = false
            switch result {
            case .ok(let url):
                store.importFiles([url])
                showHint("已导出，放进匣子了")
            case .fail(let message):
                showHint(message)
            }
        }
    }

    private func pickReplacement(_ entry: ZipEntryInfo) {
        MediaPicker.shared.pickDocuments(types: [.data]) { urls in
            guard let url = urls.first else { return }
            let cache = VaultPaths.documents.appendingPathComponent("EditCache", isDirectory: true)
            try? FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
            let ext = url.pathExtension.isEmpty ? "bin" : url.pathExtension
            let dest = cache.appendingPathComponent(UUID().uuidString + "." + ext)
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                try FileManager.default.copyItem(at: url, to: dest)
                replaced[entry.name] = dest
                showHint("换上了，另存后生效")
            } catch {
                showHint("这个文件读不出来")
            }
        }
    }

    private func save() {
        guard let reader else { return }
        busy = true
        let entries = reader.entries
        let removed = self.removed
        let renamed = self.renamed
        let replaced = self.replaced
        let title = item.title

        Task {
            let result: EditOutcome = await Task.detached(priority: .userInitiated) { () -> EditOutcome in
                do {
                    let fm = FileManager.default
                    let dir = VaultPaths.inbox
                    try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
                    var dest = dir.appendingPathComponent("\(title)-改.ipa")
                    var n = 2
                    while fm.fileExists(atPath: dest.path) {
                        dest = dir.appendingPathComponent("\(title)-改-\(n).ipa")
                        n += 1
                    }
                    let writer = try ZipWriter(dest: dest)
                    for entry in entries {
                        if removed.contains(entry.name) { continue }
                        let newName = renamed[entry.name] ?? entry.name
                        if let url = replaced[entry.name], let data = try? Data(contentsOf: url) {
                            try writer.addData(name: newName, data: data)
                        } else {
                            try writer.addCopied(name: newName, from: reader, entry: entry)
                        }
                    }
                    try writer.close()
                    return .ok(dest)
                } catch {
                    return .fail(error.localizedDescription)
                }
            }.value

            busy = false
            switch result {
            case .ok(let url):
                store.importFiles([url])
                showHint("已另存并入库")
                try? await Task.sleep(nanoseconds: 700_000_000)
                dismiss()
                onClose()
            case .fail(let message):
                showHint(message)
            }
        }
    }

    private func showHint(_ text: String) {
        hint = text
        Task {
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            if hint == text { hint = nil }
        }
    }
}