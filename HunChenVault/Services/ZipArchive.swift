import Foundation
import Compression

/// zip 里的一条记录
struct ZipEntryInfo: Identifiable, Hashable {
    var name: String
    var method: Int
    var crc: UInt32
    var compressedSize: Int
    var size: Int
    var localOffset: UInt64

    var id: String { name }
    var isDir: Bool { name.hasSuffix("/") }
    var fileName: String { (name as NSString).lastPathComponent }
    var ext: String { (fileName as NSString).pathExtension.lowercased() }

    var sizeText: String {
        ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
    }
}

private let zipCRCTable: [UInt32] = (0...255).map { i -> UInt32 in
    var c = UInt32(i)
    for _ in 0..<8 {
        c = (c & 1) == 1 ? (0xEDB8_8320 ^ (c >> 1)) : (c >> 1)
    }
    return c
}

func zipCRC32(_ data: Data) -> UInt32 {
    var c: UInt32 = 0xFFFF_FFFF
    for byte in data {
        c = zipCRCTable[Int((c ^ UInt32(byte)) & 0xFF)] ^ (c >> 8)
    }
    return c ^ 0xFFFF_FFFF
}

private func le16(_ b: [UInt8], _ o: Int) -> UInt16 {
    guard o + 2 <= b.count else { return 0 }
    return UInt16(b[o]) | (UInt16(b[o + 1]) << 8)
}

private func le32(_ b: [UInt8], _ o: Int) -> UInt32 {
    guard o + 4 <= b.count else { return 0 }
    return UInt32(b[o]) | (UInt32(b[o + 1]) << 8) | (UInt32(b[o + 2]) << 16) | (UInt32(b[o + 3]) << 24)
}

/// 只读的 zip 解析。ipa 就是 zip，用它来浏览包内文件。
final class ZipReader: @unchecked Sendable {
    let url: URL
    private(set) var entries: [ZipEntryInfo] = []

    enum ZipError: LocalizedError {
        case badArchive
        case encrypted
        case unsupported
        case tooLarge

        var errorDescription: String? {
            switch self {
            case .badArchive: return "这个包读不出来"
            case .encrypted: return "加密的包解不开"
            case .unsupported: return "这个压缩方式不支持"
            case .tooLarge: return "文件太大，先不支持"
            }
        }
    }

    private let handle: FileHandle
    private let total: UInt64

    init?(url: URL) {
        guard let h = try? FileHandle(forReadingFrom: url),
              let size = try? h.seekToEnd(), size > 128 else { return nil }
        self.url = url
        self.handle = h
        self.total = size

        let tailLen = min(size, 66_000)
        guard (try? h.seek(toOffset: size - tailLen)) != nil,
              let tailData = try? h.read(upToCount: Int(tailLen)) else { return nil }
        let tail = [UInt8](tailData)

        var eocd = -1
        var i = tail.count - 22
        while i >= 0 {
            if le32(tail, i) == 0x0605_4B50 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { return nil }

        let count = Int(le16(tail, eocd + 10))
        let cdSize = Int(le32(tail, eocd + 12))
        let cdOffset = UInt64(le32(tail, eocd + 16))
        guard count > 0, cdOffset > 0, cdOffset < size, cdSize > 0 else { return nil }
        guard cdOffset != 0xFFFF_FFFF, cdSize != 0xFFFF_FFFF else { return nil }

        guard (try? h.seek(toOffset: cdOffset)) != nil,
              let cdData = try? h.read(upToCount: min(cdSize, 16 << 20)) else { return nil }
        let cd = [UInt8](cdData)

        var p = 0
        var parsed: [ZipEntryInfo] = []
        while p + 46 <= cd.count, le32(cd, p) == 0x0201_4B50 {
            let method = Int(le16(cd, p + 10))
            let compSize = Int(le32(cd, p + 20))
            let rawSize = Int(le32(cd, p + 24))
            let nameLen = Int(le16(cd, p + 28))
            let extraLen = Int(le16(cd, p + 30))
            let commentLen = Int(le16(cd, p + 32))
            let offset = UInt64(le32(cd, p + 42))
            let crc = le32(cd, p + 16)

            guard p + 46 + nameLen <= cd.count else { break }
            let name = String(decoding: cd[(p + 46)..<(p + 46 + nameLen)], as: UTF8.self)
            parsed.append(ZipEntryInfo(
                name: name,
                method: method,
                crc: crc,
                compressedSize: compSize,
                size: rawSize,
                localOffset: offset
            ))
            p += 46 + nameLen + extraLen + commentLen
        }
        guard !parsed.isEmpty else { return nil }
        entries = parsed
    }

    /// 数据在文件里的起始位置（跳过本地头）
    func dataStart(_ entry: ZipEntryInfo) throws -> UInt64 {
        guard (try? handle.seek(toOffset: entry.localOffset)) != nil,
              let head = try? handle.read(upToCount: 30), head.count >= 30 else {
            throw ZipError.badArchive
        }
        let b = [UInt8](head)
        let nameLen = Int(le16(b, 26))
        let extraLen = Int(le16(b, 28))
        return entry.localOffset + 30 + UInt64(nameLen + extraLen)
    }

    /// 解出单个文件（限 160MB，够改 plist / 图标 / 脚本）
    func data(for entry: ZipEntryInfo) -> Data? {
        guard entry.size < 160 << 20 else { return nil }
        guard let start = try? dataStart(entry),
              (try? handle.seek(toOffset: start)) != nil,
              let payload = try? handle.read(upToCount: max(entry.compressedSize, 1)) else {
            return nil
        }
        if entry.method == 0 {
            return payload
        }
        guard entry.method == 8, entry.size > 0 else { return nil }
        var dst = [UInt8](repeating: 0, count: entry.size)
        let written = payload.withUnsafeBytes { src -> Int in
            guard let base = src.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return compression_decode_buffer(&dst, entry.size, base, payload.count, nil, COMPRESSION_ZLIB)
        }
        guard written > 0 else { return nil }
        return Data(dst[0..<written])
    }

    /// 原样搬运压缩字节，不解压不重压
    func copyRaw(_ entry: ZipEntryInfo, to out: FileHandle, progress: (Int) -> Void = { _ in }) throws {
        let start = try dataStart(entry)
        guard (try? handle.seek(toOffset: start)) != nil else { throw ZipError.badArchive }
        var remain = entry.compressedSize
        while remain > 0 {
            let chunk = min(remain, 1 << 20)
            guard let data = try? handle.read(upToCount: chunk), !data.isEmpty else {
                throw ZipError.badArchive
            }
            try out.write(contentsOf: data)
            remain -= data.count
            progress(data.count)
        }
    }
}

/// 重新打包。没改过的条目原样搬，改过的才重新压缩。
final class ZipWriter {
    private let handle: FileHandle
    private var offset: UInt64 = 0

    private struct Rec {
        var name: [UInt8]
        var crc: UInt32
        var compSize: UInt32
        var size: UInt32
        var method: UInt16
        var offset: UInt64
    }
    private var recs: [Rec] = []

    enum ZipWriteError: LocalizedError {
        case tooLarge
        case writeFailed
        var errorDescription: String? {
            switch self {
            case .tooLarge: return "包太大了（超过 4GB）"
            case .writeFailed: return "写不进去，检查一下存储空间"
            }
        }
    }

    init(dest: URL) throws {
        FileManager.default.createFile(atPath: dest.path, contents: nil)
        handle = try FileHandle(forWritingTo: dest)
    }

    func addData(name: String, data: Data) throws {
        var method: UInt16 = 0
        var payload = data
        if let deflated = Self.deflate(data), deflated.count < data.count {
            method = 8
            payload = deflated
        }
        try writeEntry(name: name, method: method, crc: zipCRC32(data),
                       payload: payload, size: data.count)
    }

    func addCopied(name: String, from reader: ZipReader, entry: ZipEntryInfo) throws {
        let method = UInt16(entry.method)
        guard method == 0 || method == 8 else {
            // 不支持的方式直接跳过，避免产出坏包
            return
        }
        let headerStart = try writeLocalHeader(
            name: name,
            method: method,
            crc: entry.crc,
            compSize: entry.compressedSize,
            size: entry.size
        )
        try reader.copyRaw(entry, to: handle) { _ in }
        offset += UInt64(entry.compressedSize)
        recs.append(Rec(
            name: Array(name.utf8),
            crc: entry.crc,
            compSize: UInt32(entry.compressedSize),
            size: UInt32(entry.size),
            method: method,
            offset: headerStart
        ))
    }

    func close() throws {
        let cdStart = offset
        for rec in recs {
            var out = Data()
            out.append(contentsOf: [0x50, 0x4B, 0x01, 0x02])
            out.append(b16(20))            // version made by
            out.append(b16(20))            // version needed
            out.append(b16(0x0800))        // flags: UTF-8
            out.append(b16(rec.method))
            let dos = Self.dosStamp
            out.append(b16(dos.0))
            out.append(b16(dos.1))
            out.append(b32(rec.crc))
            out.append(b32(rec.compSize))
            out.append(b32(rec.size))
            out.append(b16(UInt16(rec.name.count)))
            out.append(b16(0))             // extra
            out.append(b16(0))             // comment
            out.append(b16(0))             // disk
            out.append(b16(0))             // internal attr
            out.append(b32(0))             // external attr
            out.append(b32(UInt32(rec.offset & 0xFFFF_FFFF)))
            out.append(contentsOf: rec.name)
            try handle.write(contentsOf: out)
        }
        let cdSize = UInt64(recs.reduce(0) { $0 + 46 + $1.name.count })
        let cdEnd = cdStart + cdSize

        var eocd = Data()
        eocd.append(contentsOf: [0x50, 0x4B, 0x05, 0x06])
        eocd.append(b16(0))
        eocd.append(b16(0))
        eocd.append(b16(UInt16(recs.count)))
        eocd.append(b16(UInt16(recs.count)))
        eocd.append(b32(UInt32(cdSize & 0xFFFF_FFFF)))
        eocd.append(b32(UInt32(cdStart & 0xFFFF_FFFF)))
        eocd.append(b16(0))
        try handle.write(contentsOf: eocd)
        try handle.close()
    }

    // MARK: - 底层

    private func writeEntry(name: String, method: UInt16, crc: UInt32, payload: Data, size: Int) throws {
        let headerStart = try writeLocalHeader(
            name: name,
            method: method,
            crc: crc,
            compSize: payload.count,
            size: size
        )
        try handle.write(contentsOf: payload)
        offset += UInt64(payload.count)
        recs.append(Rec(
            name: Array(name.utf8),
            crc: crc,
            compSize: UInt32(payload.count),
            size: UInt32(size),
            method: method,
            offset: headerStart
        ))
    }

    private func writeLocalHeader(name: String, method: UInt16, crc: UInt32, compSize: Int, size: Int) throws -> UInt64 {
        guard size < 0xFFFF_FFFF, compSize < 0xFFFF_FFFF else { throw ZipWriteError.tooLarge }
        let nameBytes = Array(name.utf8)
        let start = offset
        var out = Data()
        out.append(contentsOf: [0x50, 0x4B, 0x03, 0x04])
        out.append(b16(20))
        out.append(b16(0x0800))
        out.append(b16(method))
        let dos = Self.dosStamp
        out.append(b16(dos.0))
        out.append(b16(dos.1))
        out.append(b32(crc))
        out.append(b32(UInt32(compSize)))
        out.append(b32(UInt32(size)))
        out.append(b16(UInt16(nameBytes.count)))
        out.append(b16(0))
        out.append(contentsOf: nameBytes)
        try handle.write(contentsOf: out)
        offset += UInt64(out.count)
        return start
    }

    private func b16(_ value: UInt16) -> Data {
        var v = value.littleEndian
        return Data(bytes: &v, count: 2)
    }

    private func b32(_ value: UInt32) -> Data {
        var v = value.littleEndian
        return Data(bytes: &v, count: 4)
    }

    /// zip 的 DOS 时间戳，写 0 有些解包器会报错
    private static var dosStamp: (UInt16, UInt16) {
        let c = Calendar(identifier: .gregorian)
            .dateComponents([.year, .month, .day, .hour, .minute, .second], from: Date())
        let year: Int = max(1980, min(2107, c.year ?? 2026))
        let month: Int = max(1, min(12, c.month ?? 1))
        let day: Int = max(1, min(31, c.day ?? 1))
        let hour: Int = c.hour ?? 0
        let minute: Int = c.minute ?? 0
        let second: Int = c.second ?? 0

        let timeValue: Int = (hour << 11) + (minute << 5) + (second / 2)
        let dateValue: Int = ((year - 1980) << 9) + (month << 5) + day
        return (UInt16(truncatingIfNeeded: timeValue), UInt16(truncatingIfNeeded: dateValue))
    }

    private static func deflate(_ data: Data) -> Data? {
        guard !data.isEmpty, data.count < 200 << 20 else { return nil }
        let capacity = data.count + data.count / 8 + 65536
        var dst = [UInt8](repeating: 0, count: capacity)
        let written = data.withUnsafeBytes { src -> Int in
            guard let base = src.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return compression_encode_buffer(&dst, capacity, base, data.count, nil, COMPRESSION_ZLIB)
        }
        guard written > 0 else { return nil }
        return Data(dst[0..<written])
    }
}