import Foundation

/// Minimal ZIP reader for uncompressed (method 0) archives. The Alpine rootfs
/// is repacked store-only in CI, so no inflate implementation is needed.
enum SimpleZip {
    struct Entry {
        let name: String
        let method: UInt16
        let flags: UInt16
        let crc: UInt32
        let compressedSize: UInt32
        let uncompressedSize: UInt32
        let localHeaderOffset: UInt32
        let externalAttributes: UInt32
    }

    static func extractStored(archive url: URL, to destination: URL) throws {
        let data = try Data(contentsOf: url, options: [.mappedIfSafe])
        guard let eocd = findEOCD(in: data) else {
            throw NSError(domain: "SimpleZip", code: 1, userInfo: [NSLocalizedDescriptionKey: "无效的 ZIP 文件"])
        }
        let count = Int(data.u16(eocd + 10))
        var cursor = Int(data.u32(eocd + 16))
        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        for _ in 0..<count {
            guard data.u32(cursor) == 0x02014b50 else { break }
            let flags = data.u16(cursor + 8)
            let method = data.u16(cursor + 10)
            let crc = data.u32(cursor + 16)
            let compressed = data.u32(cursor + 20)
            let uncompressed = data.u32(cursor + 24)
            let nameLen = Int(data.u16(cursor + 28))
            let extraLen = Int(data.u16(cursor + 30))
            let commentLen = Int(data.u16(cursor + 32))
            let external = data.u32(cursor + 38)
            let localOffset = data.u32(cursor + 42)
            guard cursor + 46 + nameLen <= data.count else { break }
            let name = String(decoding: data[(cursor + 46)..<(cursor + 46 + nameLen)], as: UTF8.self)
            cursor += 46 + nameLen + extraLen + commentLen

            guard !name.hasPrefix("__MACOSX/"), !name.hasSuffix(".DS_Store") else { continue }
            let local = Int(localOffset)
            guard data.u32(local) == 0x04034b50 else { continue }
            let lName = Int(data.u16(local + 26))
            let lExtra = Int(data.u16(local + 28))
            let start = local + 30 + lName + lExtra
            let end = start + Int(compressed)
            guard end <= data.count else { continue }

            let relative = name.replacingOccurrences(of: "alpine-rootfs/", with: "", options: [.anchored])
            if relative.isEmpty { continue }
            let target = destination.appendingPathComponent(relative)
            let unixMode = (external >> 16) & 0xF000
            let isDirectory = name.hasSuffix("/") || unixMode == 0x4000
            let isSymlink = unixMode == 0xA000
            if isDirectory {
                try fm.createDirectory(at: target, withIntermediateDirectories: true)
                continue
            }
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            if method != 0 {
                throw NSError(domain: "SimpleZip", code: 2, userInfo: [NSLocalizedDescriptionKey: "ZIP 使用了不支持的压缩方式 \(method)"])
            }
            let payload = data.subdata(in: start..<end)
            if crc != 0 && CRC32.checksum(payload) != crc {
                throw NSError(domain: "SimpleZip", code: 3, userInfo: [NSLocalizedDescriptionKey: "ZIP 校验失败：\(name)"])
            }
            _ = flags; _ = uncompressed
            if isSymlink {
                try? fm.removeItem(at: target)
                let link = String(decoding: payload, as: UTF8.self)
                try fm.createSymbolicLink(atPath: target.path, withDestinationPath: link)
            } else {
                try payload.write(to: target, options: .atomic)
                if unixMode != 0 {
                    try? fm.setAttributes([.posixPermissions: NSNumber(value: (external >> 16) & 0o7777)], ofItemAtPath: target.path)
                }
            }
        }
    }

    private static func findEOCD(in data: Data) -> Int? {
        guard data.count >= 22 else { return nil }
        let lower = max(0, data.count - 65557)
        var i = data.count - 22
        while i >= lower {
            if data.u32(i) == 0x06054b50 { return i }
            i -= 1
        }
        return nil
    }
}

private extension Data {
    func u16(_ offset: Int) -> UInt16 {
        guard offset + 2 <= count else { return 0 }
        return UInt16(self[offset]) | (UInt16(self[offset + 1]) << 8)
    }
    func u32(_ offset: Int) -> UInt32 {
        guard offset + 4 <= count else { return 0 }
        return UInt32(self[offset]) | (UInt32(self[offset + 1]) << 8) |
            (UInt32(self[offset + 2]) << 16) | (UInt32(self[offset + 3]) << 24)
    }
}

enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 { c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1) }
        return c
    }
    static func checksum(_ data: Data) -> UInt32 {
        var c: UInt32 = 0xFFFFFFFF
        for byte in data { c = table[Int((c ^ UInt32(byte)) & 0xFF)] ^ (c >> 8) }
        return c ^ 0xFFFFFFFF
    }
}
