import Foundation
import Network
import Darwin
import Combine

/// 手机开一个地址，电脑浏览器拖文件进来。走原始字节流，不进内存，几百兆的包也吃得下。
@MainActor
final class LANServer: ObservableObject {
    @Published private(set) var running = false
    @Published private(set) var address: String = ""
    @Published private(set) var port: UInt16 = 0
    @Published private(set) var lastFile: String = ""

    /// 文件落盘后回调（主线程），交给 VaultStore 入库
    var onUpload: (() -> Void)?

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "app.hunchen.vault.lan")

    private static let preferredPorts: [UInt16] = [8787, 8080, 9000, 0]

    func start() {
        guard !running else { return }
        tryStart(index: 0)
    }

    private func tryStart(index: Int) {
        guard index < Self.preferredPorts.count else { return }
        let p = Self.preferredPorts[index]
        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            let listener = try NWListener(using: params, on: NWEndpoint.Port(rawValue: p) ?? .any)
            listener.service = NWListener.Service(name: "昏沉匣", type: "_hcvault._tcp")
            listener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        let actual = listener.port?.rawValue ?? p
                        self.port = actual
                        self.address = "http://\(Self.localIP()):\(actual)"
                        self.running = true
                    case .failed:
                        self.listener?.cancel()
                        self.listener = nil
                        self.tryStart(index: index + 1)
                    default:
                        break
                    }
                }
            }
            listener.newConnectionHandler = { [weak self] conn in
                guard let self else { conn.cancel(); return }
                Task { @MainActor in self.serve(conn) }
            }
            listener.start(queue: queue)
            self.listener = listener
        } catch {
            tryStart(index: index + 1)
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        running = false
        address = ""
        port = 0
    }

    // MARK: - 连接

    private func serve(_ conn: NWConnection) {
        conn.start(queue: queue)
        receive(conn, buffer: Data(), upload: nil)
    }

    private final class Upload {
        let handle: FileHandle
        var name: String
        var remaining: Int
        var written: Int = 0
        init(handle: FileHandle, name: String, remaining: Int) {
            self.handle = handle
            self.name = name
            self.remaining = remaining
        }
    }

    private func receive(_ conn: NWConnection, buffer: Data, upload: Upload?) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            guard error == nil else { conn.cancel(); return }

            var buf = buffer
            if let data, !data.isEmpty { buf.append(data) }

            Task { @MainActor in
                let next = self.process(conn: conn, buffer: buf, upload: upload)
                if isComplete {
                    if let up = next?.upload, up.remaining <= 0 { self.finish(upload: up, conn: conn) }
                    else { conn.cancel() }
                } else {
                    self.receive(conn, buffer: next?.buffer ?? Data(), upload: next?.upload)
                }
            }
        }
    }

    private struct Next {
        var buffer: Data
        var upload: Upload?
    }

    private func process(conn: NWConnection, buffer: Data, upload: Upload?) -> Next? {
        // 已经在收文件体
        if let up = upload {
            if !buffer.isEmpty {
                up.handle.write(buffer)
                up.written += buffer.count
                up.remaining -= buffer.count
            }
            if up.remaining <= 0 {
                finish(upload: up, conn: conn)
                return nil
            }
            return Next(buffer: Data(), upload: up)
        }

        // 找请求头结束
        guard let headerEnd = buffer.range(of: Data("\r\n\r\n".utf8)) else {
            if buffer.count > 64 * 1024 { conn.cancel(); return nil }
            return Next(buffer: buffer, upload: nil)
        }
        let headerData = buffer.subdata(in: 0..<headerEnd.lowerBound)
        var body = buffer.subdata(in: headerEnd.upperBound..<buffer.count)
        let header = String(decoding: headerData, as: UTF8.self)
        let lines = header.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { conn.cancel(); return nil }
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else { conn.cancel(); return nil }
        let method = String(parts[0])
        let target = String(parts[1])

        if method == "GET" {
            if target.hasPrefix("/api/list") {
                let json = listJSON()
                respond(conn: conn, body: json, type: "application/json; charset=utf-8")
            } else {
                respond(conn: conn, body: Data(Self.uploadPage.utf8), type: "text/html; charset=utf-8")
            }
            return nil
        }

        guard method == "POST", target.hasPrefix("/upload") else {
            respond(conn: conn, body: Data("bad request".utf8), type: "text/plain; charset=utf-8")
            return nil
        }

        var length = 0
        for line in lines.dropFirst() {
            let lower = line.lowercased()
            if lower.hasPrefix("content-length:") {
                length = Int(line.split(separator: ":").dropFirst().joined().trimmingCharacters(in: .whitespaces)) ?? 0
            }
        }

        guard let rawName = Self.fileName(from: target), !rawName.isEmpty else {
            respond(conn: conn, body: Data("no name".utf8), type: "text/plain; charset=utf-8")
            return nil
        }

        let safeName = Self.sanitize(rawName)
        let dest = Self.uniqueURL(in: VaultPaths.inbox, name: safeName)
        guard FileManager.default.createFile(atPath: dest.path, contents: nil),
              let handle = try? FileHandle(forWritingTo: dest) else {
            respond(conn: conn, body: Data("cannot write".utf8), type: "text/plain; charset=utf-8")
            return nil
        }

        let up = Upload(handle: handle, name: dest.lastPathComponent, remaining: length)
        if !body.isEmpty {
            handle.write(body)
            up.written += body.count
            up.remaining -= body.count
            body.removeAll()
        }
        if up.remaining <= 0 {
            finish(upload: up, conn: conn)
            return nil
        }
        return Next(buffer: Data(), upload: up)
    }

    private func finish(upload: Upload, conn: NWConnection) {
        try? upload.handle.close()
        lastFile = upload.name
        respond(conn: conn, body: Data("{\"ok\":true}".utf8), type: "application/json")
        onUpload?()
    }

    // MARK: - 工具

    private func respond(conn: NWConnection, body: Data, type: String) {
        var head = "HTTP/1.1 200 OK\r\n"
        head += "Content-Type: \(type)\r\n"
        head += "Content-Length: \(body.count)\r\n"
        head += "Connection: close\r\n\r\n"
        var packet = Data(head.utf8)
        packet.append(body)
        conn.send(content: packet, completion: .contentProcessed { _ in
            conn.cancel()
        })
    }

    private func listJSON() -> Data {
        // 只回文件名与数量，够浏览器确认连通
        "{\"ok\":true}".data(using: .utf8) ?? Data()
    }

    static func fileName(from target: String) -> String? {
        guard let qIndex = target.firstIndex(of: "?") else { return nil }
        let query = String(target[target.index(after: qIndex)...])
        for pair in query.split(separator: "&") {
            let kv = pair.split(separator: "=", maxSplits: 1)
            if kv.count == 2, kv[0] == "name" {
                return String(kv[1]).removingPercentEncoding
            }
        }
        return nil
    }

    static func sanitize(_ name: String) -> String {
        var s = name.replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
            .replacingOccurrences(of: ":", with: "_")
        if s.hasPrefix(".") { s = "file" + s }
        if s.count > 120 { s = String(s.prefix(120)) }
        return s.isEmpty ? "file" : s
    }

    static func uniqueURL(in dir: URL, name: String) -> URL {
        let url = dir.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: url.path) else { return url }
        let base = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        var i = 2
        while true {
            let candidate = dir.appendingPathComponent("\(base)-\(i)\(ext.isEmpty ? "" : ".\(ext)")")
            if !FileManager.default.fileExists(atPath: candidate.path) { return candidate }
            i += 1
        }
    }

    static func localIP() -> String {
        var address = "127.0.0.1"
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return address }
        defer { freeifaddrs(ifaddr) }
        var ptr = first
        while true {
            guard let ifa = ptr.pointee.ifa_addr else {
                guard let next = ptr.pointee.ifa_next else { break }
                ptr = next
                continue
            }
            let flags = Int32(ptr.pointee.ifa_flags)
            let addr = ifa.pointee
            if addr.sa_family == UInt8(AF_INET), (flags & Int32(IFF_UP)) != 0, (flags & Int32(IFF_LOOPBACK)) == 0 {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(ifa, socklen_t(addr.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let ip = String(cString: host)
                    if ip.hasPrefix("192.") || ip.hasPrefix("10.") || ip.hasPrefix("172.") {
                        address = ip
                        break
                    }
                    if address == "127.0.0.1" { address = ip }
                }
            }
            guard let next = ptr.pointee.ifa_next else { break }
            ptr = next
        }
        return address
    }

    static let uploadPage = """
    <!doctype html><html lang="zh"><head><meta charset="utf-8">
    <meta name="viewport" content="width=device-width,initial-scale=1">
    <title>昏沉匣 · 收件</title>
    <style>
    *{box-sizing:border-box}
    body{margin:0;background:#08111f;color:#e9f2fb;font:15px/1.6 -apple-system,"PingFang SC",sans-serif;
      display:flex;min-height:100vh;align-items:center;justify-content:center;padding:24px}
    .card{width:100%;max-width:520px}
    h1{font-size:22px;margin:0 0 4px}
    .sub{color:#7d93ab;font-size:13px;margin-bottom:24px}
    #drop{border:1.5px dashed #2b4a68;border-radius:16px;padding:44px 20px;text-align:center;
      background:#0d1a2b;transition:.2s}
    #drop.hot{border-color:#13b0f3;background:#0f2136}
    #drop b{color:#13b0f3}
    input{display:none}
    button{margin-top:16px;background:#13b0f3;color:#04141f;border:0;border-radius:10px;
      padding:11px 22px;font-size:15px;font-weight:600}
    #list{margin-top:20px;font-size:13px}
    .row{display:flex;justify-content:space-between;padding:8px 0;border-bottom:1px solid #14263a}
    .ok{color:#4cd6a0}.bad{color:#ff7a7a}.dim{color:#7d93ab}
    </style></head><body><div class="card">
    <h1>昏沉匣</h1>
    <div class="sub">把文件拖进来，或者点下面选。关掉这个页面不影响传输。</div>
    <div id="drop"><div>拖文件到这里</div><div class="dim" style="margin-top:6px">图片 · 音频 · ipa · lua · 存档 都行</div>
      <button onclick="document.getElementById('f').click()">选择文件</button></div>
    <input id="f" type="file" multiple>
    <div id="list"></div></div>
    <script>
    const drop=document.getElementById('drop'),list=document.getElementById('list');
    ['dragenter','dragover'].forEach(e=>drop.addEventListener(e,ev=>{ev.preventDefault();drop.classList.add('hot')}));
    ['dragleave','drop'].forEach(e=>drop.addEventListener(e,ev=>{ev.preventDefault();drop.classList.remove('hot')}));
    drop.addEventListener('drop',ev=>send([...ev.dataTransfer.files]));
    document.getElementById('f').addEventListener('change',ev=>send([...ev.target.files]));
    function row(name){const d=document.createElement('div');d.className='row';
      d.innerHTML='<span>'+name+'</span><span class="dim">等待</span>';list.prepend(d);return d;}
    async function send(files){
      for(const f of files){
        const d=row(f.name);const st=d.lastChild;
        try{
          const r=await fetch('/upload?name='+encodeURIComponent(f.name),{method:'POST',body:f});
          if(!r.ok) throw 0;
          st.textContent='已收下';st.className='ok';
        }catch(e){st.textContent='失败';st.className='bad'}
      }
    }
    </script></body></html>
    """
}