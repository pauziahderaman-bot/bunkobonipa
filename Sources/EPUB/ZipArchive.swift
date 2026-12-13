import Foundation
import Compression

struct ZipEntry {
    let name: String
    let method: Int
    let compressedSize: Int
    let uncompressedSize: Int
    let localHeaderOffset: Int
}

/// Minimal read-only ZIP reader (stored + deflate), enough for EPUB files.
final class ZipArchive {
    private let data: Data
    private(set) var entries: [ZipEntry] = []

    init(url: URL) throws {
        data = try Data(contentsOf: url, options: .mappedIfSafe)
        try readCentralDirectory()
    }

    private func u16(_ o: Int) -> Int {
        Int(data[o]) | (Int(data[o + 1]) << 8)
    }

    private func u32(_ o: Int) -> Int {
        u16(o) | (u16(o + 2) << 16)
    }

    private func readCentralDirectory() throws {
        guard data.count >= 22 else { throw EPUBError.notAnEPUB }
        var i = data.count - 22
        let lower = max(0, data.count - 22 - 65535)
        var eocd = -1
        while i >= lower {
            if u32(i) == 0x06054b50 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { throw EPUBError.notAnEPUB }

        let count = u16(eocd + 10)
        let cdOffset = u32(eocd + 16)
        if cdOffset == 0xFFFFFFFF || count == 0xFFFF {
            throw EPUBError.unsupported("ZIP64 archives are not supported.")
        }

        var p = cdOffset
        for _ in 0..<count {
            guard p + 46 <= data.count, u32(p) == 0x02014b50 else { throw EPUBError.notAnEPUB }
            let method = u16(p + 10)
            let csize = u32(p + 20)
            let usize = u32(p + 24)
            let nlen = u16(p + 28)
            let elen = u16(p + 30)
            let clen = u16(p + 32)
            let loff = u32(p + 42)
            guard p + 46 + nlen <= data.count else { throw EPUBError.notAnEPUB }
            let nameData = data.subdata(in: (p + 46)..<(p + 46 + nlen))
            var name = String(data: nameData, encoding: .utf8)
                ?? String(data: nameData, encoding: .isoLatin1) ?? ""
            name = name.replacingOccurrences(of: "\\", with: "/")
            entries.append(ZipEntry(name: name, method: method, compressedSize: csize,
                                    uncompressedSize: usize, localHeaderOffset: loff))
            p += 46 + nlen + elen + clen
        }
    }

    func read(_ e: ZipEntry) throws -> Data {
        let lo = e.localHeaderOffset
        guard lo + 30 <= data.count, u32(lo) == 0x04034b50 else { throw EPUBError.notAnEPUB }
        let nlen = u16(lo + 26)
        let elen = u16(lo + 28)
        let start = lo + 30 + nlen + elen
        let end = start + e.compressedSize
        guard start >= 0, end <= data.count else { throw EPUBError.notAnEPUB }
        let raw = data.subdata(in: start..<end)
        switch e.method {
        case 0:
            return raw
        case 8:
            return try inflate(raw, expected: e.uncompressedSize)
        default:
            throw EPUBError.unsupported("Unsupported ZIP compression method \(e.method).")
        }
    }

    private func inflate(_ src: Data, expected: Int) throws -> Data {
        if expected == 0 { return Data() }
        guard src.count > 0 else { throw EPUBError.notAnEPUB }
        var dst = Data(count: expected)
        let written: Int = dst.withUnsafeMutableBytes { dstRaw in
            src.withUnsafeBytes { srcRaw in
                compression_decode_buffer(
                    dstRaw.bindMemory(to: UInt8.self).baseAddress!, expected,
                    srcRaw.bindMemory(to: UInt8.self).baseAddress!, src.count,
                    nil, COMPRESSION_ZLIB)
            }
        }
        guard written == expected else { throw EPUBError.notAnEPUB }
        return dst
    }

    func extractAll(to dest: URL) throws {
        let fm = FileManager.default
        for e in entries {
            let name = e.name
            if name.hasSuffix("/") || name.isEmpty { continue }
            let parts = name.split(separator: "/")
            if name.hasPrefix("/") || parts.contains("..") { continue }   // zip-slip guard
            let out = dest.appendingPathComponent(name)
            try fm.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
            try autoreleasepool {
                let bytes = try read(e)
                try bytes.write(to: out)
            }
        }
    }
}
