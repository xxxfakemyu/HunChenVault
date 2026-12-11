import Foundation
import SwiftUI

/// 链接下载。走后台 URLSession，App 切走也能继续下；下完先丢进 Inbox，再由 VaultStore 自动识别入库。
@MainActor
final class DownloadCenter: NSObject, ObservableObject {

    enum State: Equatable {
        case running
        case done
        case failed(String)
    }

    struct Job: Identifiable, Equatable {
        let id: UUID
        var url: URL
        var fileName: String
        var expected: Int64
        var received: Int64
        var state: State
        var speed: Double

        var progress: Double {
            if state == .done { return 1 }
            guard expected > 0 else { return 0 }
            return min(1, Double(received) / Double(expected))
        }

        var totalText: String {
            ByteCountFormatter.string(fromByteCount: expected > 0 ? expected : received, countStyle: .file)
        }

        var speedText: String {
            guard state == .running, speed > 1 else { return "" }
            return ByteCountFormatter.string(fromByteCount: Int64(speed), countStyle: .file) + "/s"
        }
    }

    struct Probe: Equatable {
        var url: URL
        var name: String
        var size: Int64
        var categoryID: String
        var categoryName: String
    }

    @Published private(set) var jobs: [Job] = []
    @Published private(set) var probing = false

    /// 下完落地后通知外面入库
    var onFileReady: ((URL) -> Void)?
    /// 后台任务收尾，用来交还系统的事件完成回调
    var onBackgroundEventsDone: (() -> Void)?

    private var session: URLSession!
    private var lastSample: [UUID: (Date, Int64)] = [:]

    private static let identifier = "app.hunchen.vault.download"

    /// 系统唤起 App 处理后台下载事件时，把 completionHandler 交过来
    nonisolated(unsafe) static var backgroundCompletion: (() -> Void)?

    override init() {
        super.init()
        let cfg = URLSessionConfiguration.background(withIdentifier: Self.identifier)
        cfg.sessionSendsLaunchEvents = true
        cfg.isDiscretionary = false
        cfg.httpMaximumConnectionsPerHost = 3
        cfg.timeoutIntervalForRequest = 60
        cfg.timeoutIntervalForResource = 60 * 60 * 6
        session = URLSession(configuration: cfg, delegate: self, delegateQueue: nil)
    }

    var hasActive: Bool {
        jobs.contains { if case .running = $0.state { return true }; return false }
    }

    // MARK: - 解析链接

    func inspect(_ text: String) async -> Probe? {
        guard let url = Self.normalize(text) else { return nil }
        probing = true
        defer { probing = false }

        var size: Int64 = 0
        var name: String?

        var req = URLRequest(url: url, timeoutInterval: 15)
        req.httpMethod = "HEAD"
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")

        if let (_, resp) = try? await URLSession.shared.data(for: req),
           let http = resp as? HTTPURLResponse,
           http.statusCode < 400 {
            size = http.expectedContentLength
            name = Self.fileName(from: http.value(forHTTPHeaderField: "Content-Disposition"), url: url)
        } else {
            // 有些站点不认 HEAD，退一步至少把名字猜出来
            name = Self.fileName(from: nil, url: url)
        }

        guard let finalName = name, !finalName.isEmpty else { return nil }
        let ext = (finalName as NSString).pathExtension.lowercased()
        let kind = VaultKind.detect(ext.isEmpty ? "bin" : ext)
        return Probe(
            url: url,
            name: finalName,
            size: max(size, 0),
            categoryID: kind.rawValue,
            categoryName: kind.title
        )
    }

    // MARK: - 开始下载

    func start(_ probe: Probe) {
        var req = URLRequest(url: probe.url)
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        let job = Job(
            id: UUID(),
            url: probe.url,
            fileName: probe.name,
            expected: probe.size,
            received: 0,
            state: .running,
            speed: 0
        )
        jobs.insert(job, at: 0)

        let task = session.downloadTask(with: req)
        task.taskDescription = job.id.uuidString
        task.resume()
    }

    func cancel(_ id: UUID) {
        session.getAllTasks { tasks in
            for task in tasks where task.taskDescription == id.uuidString {
                task.cancel()
            }
        }
        jobs.removeAll { $0.id == id }
        lastSample[id] = nil
    }

    func clearFinished() {
        jobs.removeAll {
            switch $0.state {
            case .done, .failed: return true
            case .running: return false
            }
        }
    }

    // MARK: - 进度

    private func update(_ id: UUID, received: Int64, expected: Int64) {
        guard let idx = jobs.firstIndex(where: { $0.id == id }) else { return }
        jobs[idx].received = received
        if expected > 0 { jobs[idx].expected = expected }

        if let (time, bytes) = lastSample[id] {
            let dt = Date().timeIntervalSince(time)
            if dt > 0.4 {
                let instant = Double(received - bytes) / dt
                let smoothed = jobs[idx].speed > 1 ? jobs[idx].speed * 0.6 + instant * 0.4 : instant
                jobs[idx].speed = max(0, smoothed)
                lastSample[id] = (Date(), received)
            }
        } else {
            lastSample[id] = (Date(), received)
        }
    }

    private func finish(_ id: UUID, bytes: Int64) {
        guard let idx = jobs.firstIndex(where: { $0.id == id }) else { return }
        jobs[idx].state = .done
        jobs[idx].received = bytes
        if jobs[idx].expected <= 0 { jobs[idx].expected = bytes }
        jobs[idx].speed = 0
        lastSample[id] = nil
    }

    private func fail(_ id: UUID, message: String) {
        guard let idx = jobs.firstIndex(where: { $0.id == id }) else { return }
        jobs[idx].state = .failed(message)
        jobs[idx].speed = 0
        lastSample[id] = nil
    }

    // MARK: - 工具

    nonisolated private static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) HunChenVault/0.3.1"

    static func normalize(_ text: String) -> URL? {
        var raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        if !raw.lowercased().hasPrefix("http://") && !raw.lowercased().hasPrefix("https://") {
            raw = "https://" + raw
        }
        guard let url = URL(string: raw), let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    static func fileName(from header: String?, url: URL) -> String? {
        if let header {
            if let range = header.range(of: "filename*=UTF-8''") {
                let raw = header[range.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: "\"; "))
                if let decoded = raw.removingPercentEncoding, !decoded.isEmpty { return decoded }
            }
            if let range = header.range(of: "filename=") {
                var raw = header[range.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: "\"; "))
                if raw.hasPrefix("\"") { raw.removeFirst() }
                if !raw.isEmpty { return raw.removingPercentEncoding ?? raw }
            }
        }
        var last = url.lastPathComponent.removingPercentEncoding ?? url.lastPathComponent
        if last.isEmpty || last == "/" { last = "下载文件-\(Int(Date().timeIntervalSince1970))" }
        return last
    }

    nonisolated private static func uniqueURL(in dir: URL, name: String) -> URL {
        let fm = FileManager.default
        var dest = dir.appendingPathComponent(name)
        if !fm.fileExists(atPath: dest.path) { return dest }
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var n = 2
        while fm.fileExists(atPath: dest.path) {
            let candidate = ext.isEmpty ? "\(base)-\(n)" : "\(base)-\(n).\(ext)"
            dest = dir.appendingPathComponent(candidate)
            n += 1
        }
        return dest
    }

    nonisolated private static func describe(_ error: Error) -> String {
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain {
            switch ns.code {
            case NSURLErrorNotConnectedToInternet: return "没有网络"
            case NSURLErrorTimedOut: return "连接超时"
            case NSURLErrorCannotFindHost: return "域名找不到"
            case NSURLErrorCancelled: return "已取消"
            default: return "下载失败（\(ns.code)）"
            }
        }
        return "下载失败"
    }
}

extension DownloadCenter: URLSessionDownloadDelegate {

    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        // 这个回调一返回系统就删临时文件，必须当场搬进 Inbox
        let fm = FileManager.default
        try? fm.createDirectory(at: VaultPaths.inbox, withIntermediateDirectories: true)

        let rawName = downloadTask.response?.suggestedFilename
            ?? downloadTask.originalRequest?.url?.lastPathComponent
            ?? "下载文件"
        let dest = Self.uniqueURL(in: VaultPaths.inbox, name: rawName)

        do {
            try fm.copyItem(at: location, to: dest)
        } catch {
            let id = downloadTask.taskDescription.flatMap(UUID.init(uuidString:))
            Task { @MainActor in
                if let id { self.fail(id, message: "存不下这个文件") }
            }
            return
        }

        let size = (try? fm.attributesOfItem(atPath: dest.path)[.size] as? Int64) ?? 0
        let id = downloadTask.taskDescription.flatMap(UUID.init(uuidString:))

        Task { @MainActor in
            if let id { self.finish(id, bytes: size) }
            self.onFileReady?(dest)
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard let id = downloadTask.taskDescription.flatMap(UUID.init(uuidString:)) else { return }
        Task { @MainActor in
            self.update(id, received: totalBytesWritten, expected: totalBytesExpectedToWrite)
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        guard let error,
              let id = task.taskDescription.flatMap(UUID.init(uuidString:)) else { return }
        let message = Self.describe(error)
        Task { @MainActor in
            self.fail(id, message: message)
        }
    }

    nonisolated func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        let handler = DownloadCenter.backgroundCompletion
        DownloadCenter.backgroundCompletion = nil
        Task { @MainActor in
            self.onBackgroundEventsDone?()
            handler?()
        }
    }
}