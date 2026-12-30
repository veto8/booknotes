import Foundation

enum Invite {
    static let scheme = "booknotes"

    static func link(id: String, name: String) -> String {
        var parts = URLComponents()
        parts.scheme = scheme
        parts.host = "friend"
        parts.path = "/\(id)"
        parts.queryItems = [URLQueryItem(name: "name", value: name)]
        return parts.string ?? ""
    }

    static func friend(_ text: String) -> Friend? {
        guard let range = text.range(of: #"booknotes://friend/\S+"#, options: .regularExpression),
              let parts = URLComponents(string: String(text[range]))
        else { return nil }
        let id = String(parts.path.dropFirst())
        let name = parts.queryItems?.first { $0.name == "name" }?.value?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard id.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil, !name.isEmpty else { return nil }
        return Friend(id: id, name: String(name.prefix(40)))
    }
}
