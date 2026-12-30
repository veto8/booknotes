import Foundation
import Observation
import UIKit

@MainActor
@Observable
final class LibraryModel {
    let settings = ReaderSettings()
    @ObservationIgnored let files: BookFiles
    @ObservationIgnored private let store: DocumentStore
    @ObservationIgnored private var peer: PeerLibrary!
    @ObservationIgnored private var searchNumber = 0
    @ObservationIgnored private var friendNumber = 0

    private(set) var books: [Book] = []
    private(set) var savedNotes: [SavedNote] = []
    private(set) var friends: [Friend] = []
    private(set) var friendBooks: [FriendBook]?
    private(set) var friendError: String?
    private(set) var receiving: [String: Double] = [:]
    private(set) var peerStatus = PeerStatus.off
    private(set) var importing = false
    private(set) var downloading: Set<Int> = []
    private(set) var catalog: [CatalogBook] = []
    private(set) var catalogNext: URL?
    private(set) var searching = false
    private(set) var searched = false
    var message: String?
    var openBookId: String?

    init() throws {
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )
        files = BookFiles(root: support.appendingPathComponent("books", isDirectory: true))
        store = try DocumentStore(url: support.appendingPathComponent("booknotes.sqlite"))
        peer = PeerLibrary(
            keyFile: support.appendingPathComponent("peer.key"),
            shared: { [weak self] in self?.booksToShare() },
            onStatus: { [weak self] in self?.peerStatus = $0 }
        )
        loadBooks()
        loadFriends()
        loadNotes()
    }

    func open(_ url: URL) {
        if url.scheme == Invite.scheme { addFriend(url.absoluteString) } else { importFile(url, openAfter: true) }
    }

    func importFile(_ url: URL, openAfter: Bool) {
        importing = true
        Task {
            defer { importing = false }
            do {
                let files = self.files
                let added = try await Task.detached {
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    let id = try BookFiles.localId(url)
                    return try Self.addFile(url, id: id, name: url.deletingPathExtension().lastPathComponent, files: files)
                }.value
                try save(added, gutenberg: nil)
                if openAfter { openBookId = added.id }
            } catch {
                message = error.localizedDescription
            }
        }
    }

    func search(_ query: String) {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        catalog = []
        catalogNext = nil
        loadCatalog(Gutendex.searchURL(text))
    }

    func loadMore() { if let catalogNext { loadCatalog(catalogNext) } }

    func download(_ item: CatalogBook) {
        guard downloading.insert(item.id).inserted else { return }
        Task {
            defer { downloading.remove(item.id) }
            do {
                let file = try await Gutendex.download(item.epubURL)
                defer { try? FileManager.default.removeItem(at: file) }
                try await add(file, id: gutenbergId(item.id), name: item.title, gutenberg: item.id)
            } catch {
                message = error.localizedDescription
            }
        }
    }

    func hasBook(_ item: CatalogBook) -> Bool { books.contains { $0.id == gutenbergId(item.id) } }

    func deleteBook(_ book: Book) {
        books.removeAll { $0.id == book.id }
        settings.sharedBooks.remove(book.id)
        attempt {
            try store.markDeleted(positionId(book.id))
            try store.markDeleted(book.id)
        }
        files.remove(book.id)
        loadNotes()
    }

    func savePosition(_ bookId: String, cfi: String, fraction: Double) {
        guard let index = books.firstIndex(where: { $0.id == bookId }) else { return }
        books[index].position = Position(cfi: cfi, fraction: fraction, updatedAt: currentSeconds())
        attempt {
            try store.put(
                positionId(bookId), type: "position",
                body: ["schema": 1, "book": bookId, "cfi": cfi, "fraction": fraction]
            )
        }
    }

    func sortBooks() { books.sort { $0.lastUsedAt > $1.lastUsedAt } }

    func updateDetails(_ bookId: String, title: String, author: String, cover: Data?) {
        guard let row = store.get(bookId), row.body["format"] as? String != BookFormat.epub else { return }
        if let cover, !FileManager.default.fileExists(atPath: files.cover(bookId).path) { files.saveCover(bookId, cover) }
        var body = row.body
        if !title.isEmpty { body["title"] = title }
        body["author"] = author
        attempt { try store.put(bookId, type: "book", body: body) }
        loadBooks()
    }

    func notes(of bookId: String) -> [Note] { savedNotes.map(\.note).filter { $0.book == bookId } }

    @discardableResult
    func saveNote(_ bookId: String, _ draft: NoteDraft, text: String) -> Bool {
        let saved = attempt {
            try store.put(
                draft.existing?.id ?? UUID().uuidString.lowercased(), type: "book_note",
                body: [
                    "schema": 1, "book": bookId, "cfi": draft.cfi, "quote": draft.quote, "text": text,
                    "chapter": draft.chapter, "fraction": draft.fraction,
                    "created_at": draft.existing?.createdAt ?? currentSeconds(),
                ]
            )
        }
        loadNotes()
        return saved
    }

    func changeNote(_ note: Note, text: String) {
        saveNote(
            note.book,
            NoteDraft(cfi: note.cfi, quote: note.quote, chapter: note.chapter, fraction: note.fraction, existing: note),
            text: text
        )
    }

    func deleteNotes(_ notes: [Note]) {
        attempt { for note in notes { try store.markDeleted(note.id) } }
        loadNotes()
    }

    func addFriend(_ text: String) {
        guard let friend = Invite.friend(text) else {
            message = "This is not a Booknotes invite."
            return
        }
        let saved = attempt {
            try store.put("friend:\(friend.id)", type: "friend", body: ["schema": 1, "name": friend.name])
        }
        loadFriends()
        if saved {
            message = "\(friend.name) was added to your friends. You can now find the name in the library search."
        }
    }

    func removeFriend(_ friend: Friend) {
        attempt { try store.markDeleted("friend:\(friend.id)") }
        loadFriends()
    }

    func loadFriendBooks(_ friend: Friend) async {
        friendNumber += 1
        let number = friendNumber
        friendBooks = nil
        friendError = nil
        do {
            let list = try await peer.list(friend)
            if number == friendNumber { friendBooks = list }
        } catch {
            if number == friendNumber { friendError = error.localizedDescription }
        }
    }

    func receiveBook(_ friend: Friend, _ book: FriendBook) {
        guard receiving[book.id] == nil else { return }
        receiving[book.id] = 0
        Task {
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer {
                receiving[book.id] = nil
                try? FileManager.default.removeItem(at: file)
            }
            do {
                try await peer.fetch(friend, book, to: file) { part in
                    Task { @MainActor [weak self] in
                        if let shown = self?.receiving[book.id], part - shown >= 0.01 { self?.receiving[book.id] = part }
                    }
                }
                if book.id.hasPrefix("book:sha256:") {
                    let id = try await Task.detached { try BookFiles.localId(file) }.value
                    if id != book.id { throw ReaderError("The book file is damaged.") }
                }
                let number = Int(book.id.replacingOccurrences(of: "book:gutenberg:", with: ""))
                try await add(file, id: book.id, name: book.title, gutenberg: number)
            } catch {
                message = error.localizedDescription
            }
        }
    }

    func inviteLink() async -> String? {
        try? await peer.inviteLink(name: settings.shareName.trimmingCharacters(in: .whitespaces))
    }

    func changeSharing(_ value: Bool) {
        settings.sharing = value
        if value { startPeer() }
    }

    func startPeer() { if settings.sharing { Task { await peer.start() } } }

    func stopPeer() {
        let application = UIApplication.shared
        var task = UIBackgroundTaskIdentifier.invalid
        task = application.beginBackgroundTask { application.endBackgroundTask(task) }
        Task {
            await peer.stop()
            application.endBackgroundTask(task)
        }
    }

    private struct AddedBook: Sendable {
        var id: String
        var format: String
        var title: String
        var author: String
        var language: String
    }

    private nonisolated static func addFile(_ file: URL, id: String, name: String, files: BookFiles) throws -> AddedBook {
        let (format, zip) = try BookFormat.of(file)
        let info = format == BookFormat.epub ? try zip.map(EpubFile.read) : nil
        try files.add(file, id: id, format: format)
        if let cover = info?.cover { files.saveCover(id, cover) }
        let title = info?.title ?? ""
        return AddedBook(
            id: id, format: format, title: title.isEmpty ? name : title,
            author: info?.author ?? "", language: info?.language ?? ""
        )
    }

    private func add(_ file: URL, id: String, name: String, gutenberg: Int?) async throws {
        let files = self.files
        let added = try await Task.detached { try Self.addFile(file, id: id, name: name, files: files) }.value
        try save(added, gutenberg: gutenberg)
    }

    private func save(_ added: AddedBook, gutenberg: Int?) throws {
        var body: [String: Any] = [
            "schema": 1, "format": added.format, "title": added.title,
            "author": added.author, "language": added.language,
        ]
        if let gutenberg { body["gutenberg_id"] = gutenberg }
        try store.put(added.id, type: "book", body: body)
        loadBooks()
        loadNotes()
    }

    private func loadCatalog(_ url: URL) {
        searchNumber += 1
        let number = searchNumber
        searching = true
        Task {
            do {
                let page = try await Gutendex.page(url)
                guard number == searchNumber else { return }
                let known = Set(catalog.map(\.id))
                catalog += page.books.filter { !known.contains($0.id) }
                catalogNext = page.next
                searched = true
            } catch {
                guard number == searchNumber else { return }
                message = error.localizedDescription
            }
            searching = false
        }
    }

    private func loadBooks() {
        var positions: [String: Position] = [:]
        for row in store.list("position") {
            positions[row.body["book"] as? String ?? ""] = Position(
                cfi: row.body["cfi"] as? String ?? "",
                fraction: (row.body["fraction"] as? NSNumber)?.doubleValue ?? 0,
                updatedAt: row.updatedAt
            )
        }
        books = store.list("book").map { row in
            var book = Self.book(row)
            book.position = positions[row.id]
            return book
        }
        sortBooks()
    }

    private static func book(_ row: StoredDocument) -> Book {
        Book(
            id: row.id, title: row.body["title"] as? String ?? "", author: row.body["author"] as? String ?? "",
            format: row.body["format"] as? String ?? BookFormat.epub, addedAt: row.updatedAt
        )
    }

    private func loadNotes() {
        let notes = store.list("book_note").map { row in
            Note(
                id: row.id, book: row.body["book"] as? String ?? "", cfi: row.body["cfi"] as? String ?? "",
                quote: row.body["quote"] as? String ?? "", text: row.body["text"] as? String ?? "",
                chapter: row.body["chapter"] as? String ?? "",
                fraction: (row.body["fraction"] as? NSNumber)?.doubleValue ?? 0,
                createdAt: (row.body["created_at"] as? NSNumber)?.intValue ?? 0
            )
        }
        savedNotes = Dictionary(grouping: notes, by: \.book)
            .sorted { ($0.value.map(\.createdAt).max() ?? 0) > ($1.value.map(\.createdAt).max() ?? 0) }
            .flatMap { bookId, notes -> [SavedNote] in
                let row = store.get(bookId)
                var book = row.map(Self.book) ?? Book(id: bookId, title: "", author: "", format: BookFormat.epub, addedAt: 0)
                if book.title.isEmpty { book.title = "Unknown book" }
                return notes.sorted { ($0.fraction, $0.createdAt) < ($1.fraction, $1.createdAt) }
                    .map { SavedNote(note: $0, book: book, inLibrary: row?.deleted == false) }
            }
    }

    private func loadFriends() {
        friends = store.list("friend")
            .map { Friend(id: String($0.id.dropFirst("friend:".count)), name: $0.body["name"] as? String ?? "") }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func booksToShare() -> [SharedBook]? {
        guard settings.sharing else { return nil }
        return books.filter { settings.sharedBooks.contains($0.id) }
            .map { SharedBook(id: $0.id, title: $0.title, author: $0.author, file: files.book($0.id, $0.format)) }
    }

    @discardableResult
    private func attempt(_ work: () throws -> Void) -> Bool {
        do {
            try work()
            return true
        } catch {
            message = error.localizedDescription
            return false
        }
    }

    private func gutenbergId(_ number: Int) -> String { "book:gutenberg:\(number)" }

    private func positionId(_ bookId: String) -> String { "position:\(bookId)" }
}
