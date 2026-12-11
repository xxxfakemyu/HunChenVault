import Foundation
import Compression

/// 从 ipa 里把 App 自带的应用图标取出来。
/// ipa 就是 zip，这里只读中央目录、只解压那一个 png，不整包展开。
enum IPAIcon {

    private static let eocdSig: UInt32 = 0x06054b50
    private static let cdSig: UInt32 = 0x02014b50

    static func iconData(from ipa: URL) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: ipa) else { return nil }
        defer { try? handle.close() }

        guard let total = try? handle.seekToEnd(), total > 128 else { return nil }

        // 1. 找目录结尾记录
        let tailLen = min(total, 66_000)
        guard (try? handle.seek(toOffset: total - tailLen)) != nil,
              let tailData = try? handle.read(upToCount: Int(tailLen)) else { return nil }
        let tail = [UInt8](tailData)

        var eocd = -1
        var i = tail.count - 22
        while i >= 0 {
            if u32(tail, i) == eocdSig { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0, eocd + 22 <= tail.count else { return nil }

        let entryCount = Int(u16(tail, eocd + 10))
        let cdSize = Int(u32(tail, eocd + 12))
        let cdOffset = UInt64(u32(tail, eocd + 16))
        guard entryCount > 0, cdSize > 0, cdOffset > 0, cdOffset < total else { return nil }
        guard cdOffset != 0xFFFF_FFFF else { return nil } // zip64 先不管

        guard (try? handle.seek(toOffset: cdOffset)) != nil,
              let cdData = try? handle.read(upToCount: min(cdSize, 8 << 20)) else { return nil }
        let cd = [UInt8](cdData)

        // 2. 挑最大的那张 AppIcon
        var best: (name: String, method: Int, compSize: Int, size: Int, offset: UInt64)?
        var p = 0
        while p + 46 <= cd.count, u32(cd, p) == cdSig {
            let method = Int(u16(cd, p + 10))
            let compSize = Int(u32(cd, p + 20))
            let rawSize = Int(u32(cd, p + 24))
            let nameLen = Int(u16(cd, p + 28))
            let extraLen = Int(u16(cd, p + 30))
            let commentLen = Int(u16(cd, p + 32))
            let localOffset = UInt64(u32(cd, p + 42))

            guard p + 46 + nameLen <= cd.count else { break }
            let name = String(decoding: cd[(p + 46)..<(p + 46 + nameLen)], as: UTF8.self)

            if isIcon(name), rawSize > 1024, rawSize < 8 << 20 {
                if best == nil || rawSize > best!.size {
                    best = (name, method, compSize, rawSize, localOffset)
                }
            }
            p += 46 + nameLen + extraLen + commentLen
        }
        guard let pick = best else { return nil }

        // 3. 读文件数据
        guard (try? handle.seek(toOffset: pick.offset)) != nil,
              let localData = try? handle.read(upToCount: 30) else { return nil }
        let local = [UInt8](localData)
        guard local.count >= 30, u32(local, 0) == 0x04034b50 else { return nil }
        let lNameLen = Int(u16(local, 26))
        let lExtraLen = Int(u16(local, 28))
        let dataStart = pick.offset + 30 + UInt64(lNameLen) + UInt64(lExtraLen)

        guard (try? handle.seek(toOffset: dataStart)) != nil,
              let payload = try? handle.read(upToCount: max(1, pick.compSize)) else { return nil }
        let bytes = [UInt8](payload)

        let raw: Data?
        if pick.method == 0 {
            raw = payload
        } else if pick.method == 8 {
            raw = inflate(bytes, expected: pick.size)
        } else {
            raw = nil
        }
        guard let raw else { return nil }
        return raw
    }

    /// 只看 Payload/*.app 根目录里的 AppIcon / iTunesArtwork
    private static func isIcon(_ name: String) -> Bool {
        guard name.hasPrefix("Payload/"), let slash = name.lastIndex(of: "/") else { return false }
        let dir = name[name.startIndex...slash]
        guard dir.filter({ $0 == "/" }).count == 2 else { return false }
        let file = String(name[name.index(after: slash)...])
        guard file.hasPrefix("AppIcon") || file == "iTunesArtwork" || file.hasPrefix("iTunesArtwork") else {
            return false
        }
        let ext = (file as NSString).pathExtension.lowercased()
        return ext == "png" || ext.isEmpty
    }

    private static func inflate(_ src: [UInt8], expected: Int) -> Data? {
        guard expected > 0, expected < 32 << 20 else { return nil }
        var dst = [UInt8](repeating: 0, count: expected)
        let written = compression_decode_buffer(&dst, expected, src, src.count, nil, COMPRESSION_ZLIB)
        guard written > 0 else { return nil }
        return Data(dst[0..<written])
    }

    private static func u16(_ b: [UInt8], _ o: Int) -> UInt16 {
        guard o + 2 <= b.count else { return 0 }
        return UInt16(b[o]) | (UInt16(b[o + 1]) << 8)
    }

    private static func u32(_ b: [UInt8], _ o: Int) -> UInt32 {
        guard o + 4 <= b.count else { return 0 }
        return UInt32(b[o]) | (UInt32(b[o + 1]) << 8) | (UInt32(b[o + 2]) << 16) | (UInt32(b[o + 3]) << 24)
    }
}