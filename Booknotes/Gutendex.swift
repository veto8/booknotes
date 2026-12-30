import Foundation

enum Gutendex {
    static func searchURL(_ query: String) -> URL {
        var parts = URLComponents(string: "https://gutendex.com/books/")!
        parts.queryItems = [
            URLQueryItem(name: "mime_type", value: "application/epub+zip"),
            URLQueryItem(name: "search", value: query),
        ]
        return parts.url!
    }

    static func page(_ url: URL) async throws -> (books: [CatalogBook], next: URL?) {
        let (data, response) = try await URLSession.shared.data(from: secure(url))
        try check(response)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = json["results"] as? [[String: Any]]
        else { throw ReaderError("The answer from the server is not valid.") }
        let books = results.compactMap { item -> CatalogBook? in
            guard let id = item["id"] as? Int, let title = item["title"] as? String,
                  let formats = item["formats"] as? [String: String],
                  let epub = formats["application/epub+zip"].flatMap(URL.init(string:))
            else { return nil }
            let authors = (item["authors"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
            return CatalogBook(
                id: id, title: title, author: authors.joined(separator: "; "),
                languages: (item["languages"] as? [String] ?? []).joined(separator: ", "), epubURL: epub
            )
        }
        return (books, (json["next"] as? String).flatMap(URL.init(string:)))
    }

    static func download(_ url: URL) async throws -> URL {
        let (file, response) = try await URLSession.shared.download(from: secure(url))
        do {
            try check(response)
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
        return file
    }

    private static func secure(_ url: URL) -> URL {
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        parts?.scheme = "https"
        return parts?.url ?? url
    }

    private static func check(_ response: URLResponse) throws {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status != 200 { throw ReaderError("The server answered with status \(status).") }
    }
}
