import Foundation

struct EpubInfo {
    var title: String
    var author: String
    var language: String
    var cover: Data?
}

private struct XMLNode {
    var name: String
    var attributes: [String: String]
    var text = ""

    var cleanText: String { text.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
}

private final class XMLNodes: NSObject, XMLParserDelegate {
    private(set) var nodes: [XMLNode] = []
    private var open: [Int] = []

    static func read(_ data: Data?) -> [XMLNode]? {
        guard let data else { return nil }
        let reader = XMLNodes()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.delegate = reader
        return parser.parse() ? reader.nodes : nil
    }

    func parser(
        _ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
        qualifiedName: String?, attributes: [String: String]
    ) {
        open.append(nodes.count)
        nodes.append(XMLNode(name: elementName, attributes: attributes))
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if let last = open.last { nodes[last].text += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
        open.removeLast()
    }
}

enum EpubFile {
    private static let maxXML = 10_000_000
    private static let maxCover = 30_000_000
    private static let fontMethods: Set = [
        "http://www.idpf.org/2008/embedding",
        "http://ns.adobe.com/pdf/enc#RC",
    ]

    static func read(_ zip: ZipArchive) throws -> EpubInfo {
        try rejectProtected(zip)
        let unreadable = ReaderError("This is not a readable epub file.")
        guard let container = XMLNodes.read(zip.read("META-INF/container.xml", limit: maxXML)),
              let path = container.first(where: { $0.name == "rootfile" })?.attributes["full-path"],
              let nodes = XMLNodes.read(zip.read(path, limit: maxXML))
        else { throw unreadable }
        let texts = { (name: String) in nodes.filter { $0.name == name }.map(\.cleanText).filter { !$0.isEmpty } }
        return EpubInfo(
            title: texts("title").first ?? "",
            author: texts("creator").joined(separator: ", "),
            language: texts("language").first ?? "",
            cover: coverPath(nodes, base: path).flatMap { zip.read($0, limit: maxCover) }
        )
    }

    private static func coverPath(_ nodes: [XMLNode], base: String) -> String? {
        let items = nodes.filter { $0.name == "item" }
        let coverId = nodes.first { $0.name == "meta" && $0.attributes["name"] == "cover" }?.attributes["content"]
        let item = items.first { ($0.attributes["properties"] ?? "").split(separator: " ").contains("cover-image") }
            ?? items.first {
                coverId != nil && $0.attributes["id"] == coverId
                    && ($0.attributes["media-type"] ?? "").hasPrefix("image/")
            }
        return item?.attributes["href"].map { resolve($0, base: base) }
    }

    private static func resolve(_ href: String, base: String) -> String {
        let path = href.split(separator: "#", omittingEmptySubsequences: false).first.map(String.init) ?? ""
        var parts = base.split(separator: "/").dropLast().map(String.init)
        for part in (path.removingPercentEncoding ?? path).split(separator: "/") where part != "." {
            if part == ".." { _ = parts.popLast() } else { parts.append(String(part)) }
        }
        return parts.joined(separator: "/")
    }

    private static func rejectProtected(_ zip: ZipArchive) throws {
        guard let nodes = XMLNodes.read(zip.read("META-INF/encryption.xml", limit: maxXML)) else { return }
        var waiting = false
        for node in nodes {
            if node.name == "EncryptedData" { waiting = true }
            guard waiting, node.name == "EncryptionMethod" else { continue }
            waiting = false
            if !fontMethods.contains(node.attributes["Algorithm"] ?? "") {
                throw ReaderError("This epub is copy protected and cannot be opened.")
            }
        }
    }
}
