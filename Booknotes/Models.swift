import Foundation

struct Position: Hashable {
    var cfi: String
    var fraction: Double
    var updatedAt: Int
}

struct Book: Identifiable, Hashable {
    var id: String
    var title: String
    var author: String
    var format: String
    var addedAt: Int
    var position: Position?

    var lastUsedAt: Int { max(addedAt, position?.updatedAt ?? 0) }
}

struct Note: Identifiable, Hashable {
    var id: String
    var book: String
    var cfi: String
    var quote: String
    var text: String
    var chapter: String
    var fraction: Double
    var createdAt: Int
}

struct SavedNote: Identifiable, Hashable {
    var note: Note
    var book: Book
    var inLibrary: Bool

    var id: String { note.id }

    func contains(_ query: String) -> Bool {
        query.isEmpty || [note.quote, note.text, note.chapter, book.title, book.author]
            .contains { $0.localizedCaseInsensitiveContains(query) }
    }
}

struct NoteDraft: Identifiable {
    let id = UUID()
    var cfi: String
    var quote: String
    var chapter: String
    var fraction: Double
    var existing: Note?
}

struct ContentsEntry: Identifiable {
    let id = UUID()
    var label: String
    var href: String
    var level: Int
}

struct CatalogBook: Identifiable, Hashable {
    var id: Int
    var title: String
    var author: String
    var languages: String
    var epubURL: URL
}

struct Friend: Identifiable, Hashable {
    var id: String
    var name: String
}

struct FriendBook: Identifiable, Hashable {
    var id: String
    var title: String
    var author: String
    var size: Int64
}

struct SharedBook: Sendable {
    var id: String
    var title: String
    var author: String
    var file: URL
}

struct ReaderError: LocalizedError {
    var errorDescription: String?

    init(_ text: String) { errorDescription = text }
}

func currentSeconds() -> Int { Int(Date().timeIntervalSince1970) }
