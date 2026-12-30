import CryptoKit
import Foundation
import UIKit

enum BookFormat {
    static let epub = "epub"
    private static let imageTypes: Set = ["jpg", "jpeg", "png", "gif", "webp"]

    static func of(_ file: URL) throws -> (format: String, zip: ZipArchive?) {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let head = try handle.read(upToCount: 4096) ?? Data()
        let text = String(data: head, encoding: .isoLatin1) ?? ""
        if text.hasPrefix("PK") {
            let zip = try ZipArchive(file: file)
            return (try archive(zip.names), zip)
        }
        if head.count >= 68, ["BOOKMOBI", "TEXtREAd"].contains(String(text.dropFirst(60).prefix(8))) { return ("mobi", nil) }
        if text.contains("<FictionBook") { return ("fb2", nil) }
        if text.hasPrefix("%PDF") { throw ReaderError("PDF files are not supported.") }
        throw ReaderError("This file is not a supported book.")
    }

    private static func archive(_ names: [String]) throws -> String {
        if names.contains("META-INF/container.xml") { return epub }
        if names.contains(where: { $0.lowercased().hasSuffix(".fb2") }) { return "fb2.zip" }
        if names.contains(where: { imageTypes.contains(($0 as NSString).pathExtension.lowercased()) }) { return "cbz" }
        throw ReaderError("This file is not a supported book.")
    }
}

struct BookFiles: Sendable {
    let root: URL

    func book(_ id: String, _ format: String) -> URL { directory(id).appendingPathComponent("book.\(format)") }

    func cover(_ id: String) -> URL { directory(id).appendingPathComponent("cover.jpg") }

    func add(_ source: URL, id: String, format: String) throws {
        try FileManager.default.createDirectory(at: directory(id), withIntermediateDirectories: true)
        let target = book(id, format)
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.copyItem(at: source, to: target)
    }

    func remove(_ id: String) { try? FileManager.default.removeItem(at: directory(id)) }

    func saveCover(_ id: String, _ data: Data) {
        guard let image = UIImage(data: data), image.size.width > 0 else { return }
        let width = min(image.size.width, 240)
        let size = CGSize(width: width, height: image.size.height * width / image.size.width)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let small = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.85) { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        try? small.write(to: cover(id))
    }

    static func localId(_ file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = SHA256()
        while let part = try handle.read(upToCount: 65_536), !part.isEmpty { hash.update(data: part) }
        return "book:sha256:" + hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private func directory(_ id: String) -> URL {
        let name = String(id.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" })
        return root.appendingPathComponent(name, isDirectory: true)
    }
}
