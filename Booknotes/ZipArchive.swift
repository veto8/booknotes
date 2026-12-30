import Compression
import Foundation

struct ZipArchive {
    private struct Entry {
        var method: Int
        var packedSize: Int
        var size: Int
        var offset: Int
    }

    private let data: Data
    private let entries: [String: Entry]

    var names: [String] { Array(entries.keys) }

    init(file: URL) throws {
        let damaged = ReaderError("The book file is damaged.")
        data = try Data(contentsOf: file, options: .mappedIfSafe)
        guard data.count >= 22 else { throw damaged }
        var end = data.count - 22
        let lowest = max(0, end - 65_535)
        while end >= lowest, Self.number(data, end, 4) != 0x0605_4b50 { end -= 1 }
        guard end >= lowest else { throw damaged }

        var found: [String: Entry] = [:]
        var at = Self.number(data, end + 16, 4)
        for _ in 0..<Self.number(data, end + 10, 2) {
            guard at + 46 <= data.count, Self.number(data, at, 4) == 0x0201_4b50 else { throw damaged }
            let nameLength = Self.number(data, at + 28, 2)
            guard at + 46 + nameLength <= data.count else { throw damaged }
            let name = String(decoding: data[(at + 46)..<(at + 46 + nameLength)], as: UTF8.self)
            found[name] = Entry(
                method: Self.number(data, at + 10, 2),
                packedSize: Self.number(data, at + 20, 4),
                size: Self.number(data, at + 24, 4),
                offset: Self.number(data, at + 42, 4)
            )
            at += 46 + nameLength + Self.number(data, at + 30, 2) + Self.number(data, at + 32, 2)
        }
        entries = found
    }

    func read(_ name: String, limit: Int) -> Data? {
        guard let entry = entries[name], entry.size <= limit, entry.offset + 30 <= data.count else { return nil }
        let start = entry.offset + 30 + Self.number(data, entry.offset + 26, 2) + Self.number(data, entry.offset + 28, 2)
        guard start + entry.packedSize <= data.count else { return nil }
        let packed = Data(data[start..<(start + entry.packedSize)])
        if entry.method == 0 || entry.size == 0 { return packed }
        guard entry.method == 8 else { return nil }
        var output = [UInt8](repeating: 0, count: entry.size)
        let count = packed.withUnsafeBytes { source in
            compression_decode_buffer(
                &output, entry.size,
                source.bindMemory(to: UInt8.self).baseAddress!, packed.count,
                nil, COMPRESSION_ZLIB
            )
        }
        return count == entry.size ? Data(output) : nil
    }

    private static func number(_ data: Data, _ offset: Int, _ count: Int) -> Int {
        guard offset >= 0, offset + count <= data.count else { return 0 }
        return (0..<count).reduce(0) { $0 | Int(data[offset + $1]) << (8 * $1) }
    }
}
