import Foundation
import IrohLib

enum PeerStatus { case off, starting, ready, noConnection, failed }

private struct TimeLimitReached: Error {}

private final class FirstResult<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Error>?

    init(_ continuation: CheckedContinuation<T, Error>) { self.continuation = continuation }

    func finish(_ result: Result<T, Error>) {
        lock.lock()
        let waiting = continuation
        continuation = nil
        lock.unlock()
        waiting?.resume(with: result)
    }
}

private func limited<T: Sendable>(_ seconds: Double, _ work: @escaping @Sendable () async throws -> T) async throws -> T {
    try await withCheckedThrowingContinuation { continuation in
        let first = FirstResult(continuation)
        Task {
            do { first.finish(.success(try await work())) } catch { first.finish(.failure(error)) }
        }
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            first.finish(.failure(TimeLimitReached()))
        }
    }
}

actor PeerLibrary {
    private static let alpn = Data("com.myridia.booknotes/library/1".utf8)
    private static let bookId = "^book:(gutenberg:[0-9]{1,9}|sha256:[0-9a-f]{64})$"
    private static let found: UInt8 = 1
    private static let notFound: UInt8 = 0
    private static let headSize = 9
    private static let chunkSize = 65_536
    private static let maxListSize: Int64 = 4 * 1024 * 1024
    private static let maxBookSize: Int64 = 1024 * 1024 * 1024
    private static let connectLimit = 30.0
    private static let readLimit = 60.0

    private let keyFile: URL
    private let shared: @MainActor @Sendable () -> [SharedBook]?
    private let onStatus: @MainActor @Sendable (PeerStatus) -> Void
    private var binding: Task<Endpoint, Error>?

    init(
        keyFile: URL,
        shared: @escaping @MainActor @Sendable () -> [SharedBook]?,
        onStatus: @escaping @MainActor @Sendable (PeerStatus) -> Void
    ) {
        self.keyFile = keyFile
        self.shared = shared
        self.onStatus = onStatus
    }

    func start() async { _ = try? await running() }

    func stop() async {
        guard let current = binding else { return }
        binding = nil
        await onStatus(.off)
        if let endpoint = try? await current.value { try? await endpoint.close() }
    }

    func inviteLink(name: String) throws -> String {
        Invite.link(id: try SecretKey.fromBytes(bytes: secretKey()).public().description, name: name)
    }

    func list(_ friend: Friend) async throws -> [FriendBook] {
        try await request(friend, ["get": "list"]) { size, receive in
            guard size <= Self.maxListSize else { throw ReaderError("The list of books is too large.") }
            var data = Data()
            try await Self.copy(receive, size: size) { part, _ in data.append(part) }
            let list = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] ?? []
            var known: Set<String> = []
            return list.compactMap { item in
                guard let id = item["id"] as? String,
                      id.range(of: Self.bookId, options: .regularExpression) != nil,
                      known.insert(id).inserted
                else { return nil }
                return FriendBook(
                    id: id, title: item["title"] as? String ?? "", author: item["author"] as? String ?? "",
                    size: (item["size"] as? NSNumber)?.int64Value ?? 0
                )
            }
        }
    }

    func fetch(
        _ friend: Friend, _ book: FriendBook, to target: URL, onProgress: @escaping @Sendable (Double) -> Void
    ) async throws {
        try await request(friend, ["get": "book", "id": book.id]) { size, receive in
            let space = try target.deletingLastPathComponent()
                .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
                .volumeAvailableCapacityForImportantUsage ?? 0
            guard size <= Self.maxBookSize, size <= space / 2 else {
                throw ReaderError("There is not enough space for this book.")
            }
            FileManager.default.createFile(atPath: target.path, contents: nil)
            let handle = try FileHandle(forWritingTo: target)
            defer { try? handle.close() }
            try await Self.copy(receive, size: size) { part, done in
                try handle.write(contentsOf: part)
                onProgress(done)
            }
        }
    }

    private func request<T>(
        _ friend: Friend, _ body: [String: String], read: (Int64, RecvStream) async throws -> T
    ) async throws -> T {
        do {
            let endpoint = try await running()
            let address = EndpointAddr(id: try EndpointId.fromString(s: friend.id), relayUrl: nil, addresses: [])
            let connection = try await limited(Self.connectLimit) {
                try await endpoint.connect(addr: address, alpn: Self.alpn)
            }
            defer { try? connection.close(errorCode: 0, reason: Data()) }
            let stream = try await connection.openBi()
            let send = stream.send()
            try await send.writeAll(buf: JSONSerialization.data(withJSONObject: body))
            try await send.finish()
            let receive = stream.recv()
            let head = [UInt8](try await limited(Self.readLimit) { try await receive.readExact(size: UInt32(Self.headSize)) })
            guard head[0] == Self.found else {
                throw ReaderError("\(friend.name) does not share this at the moment.")
            }
            let size = Int64(bitPattern: head.dropFirst().reduce(UInt64(0)) { $0 << 8 | UInt64($1) })
            guard size >= 0 else { throw ReaderError("The answer from \(friend.name) is not valid.") }
            return try await read(size, receive)
        } catch let error where error is TimeLimitReached || error is IrohError {
            throw ReaderError(
                "\(friend.name) cannot be reached. Both of you need an internet connection, "
                    + "and \(friend.name) must have Booknotes open with sharing switched on."
            )
        }
    }

    private static func copy(
        _ receive: RecvStream, size: Int64, write: (Data, Double) throws -> Void
    ) async throws {
        var done: Int64 = 0
        while done < size {
            let count = UInt32(min(Int64(chunkSize), size - done))
            let part = try await limited(readLimit) { try await receive.readExact(size: count) }
            done += Int64(part.count)
            try write(part, Double(done) / Double(size))
        }
    }

    private func running() async throws -> Endpoint {
        if let binding { return try await binding.value }
        let key = try secretKey()
        let task = Task {
            try await Endpoint.bind(options: EndpointOptions(preset: presetN0(), secretKey: key, alpns: [Self.alpn]))
        }
        binding = task
        await onStatus(.starting)
        do {
            let endpoint = try await task.value
            Task { await acceptAll(endpoint) }
            Task { await waitUntilOnline(endpoint) }
            return endpoint
        } catch {
            binding = nil
            await onStatus(.failed)
            throw error
        }
    }

    private func waitUntilOnline(_ endpoint: Endpoint) async {
        let online = (try? await limited(Self.connectLimit) {
            await endpoint.online()
            return true
        }) ?? false
        if binding != nil, !endpoint.isClosed() { await onStatus(online ? .ready : .noConnection) }
    }

    private func acceptAll(_ endpoint: Endpoint) async {
        while let incoming = await endpoint.acceptNext() {
            Task { await serve(incoming) }
        }
    }

    private func serve(_ incoming: Incoming) async {
        do {
            let connection = try await incoming.accept().connect()
            try connection.setMaxConcurrentBiStreams(count: 4)
            while true { try await answer(connection.acceptBi()) }
        } catch {
            return
        }
    }

    private func answer(_ stream: BiStream) async throws {
        let receive = stream.recv()
        let request = try await limited(Self.readLimit) { try await receive.readToEnd(sizeLimit: 4096) }
        let body = try JSONSerialization.jsonObject(with: request) as? [String: Any] ?? [:]
        let send = stream.send()
        let books = await shared()
        let get = body["get"] as? String
        if let books, get == "list" {
            let list = books.map { book -> [String: Any] in
                ["id": book.id, "title": book.title, "author": book.author, "size": Self.size(of: book.file)]
            }
            let data = try JSONSerialization.data(withJSONObject: list)
            try await send.writeAll(buf: Self.head(Self.found, Int64(data.count)))
            try await send.writeAll(buf: data)
        } else if get == "book", let book = books?.first(where: { $0.id == body["id"] as? String }),
                  let handle = try? FileHandle(forReadingFrom: book.file) {
            defer { try? handle.close() }
            try await send.writeAll(buf: Self.head(Self.found, Self.size(of: book.file)))
            while let part = try handle.read(upToCount: Self.chunkSize), !part.isEmpty {
                try await send.writeAll(buf: part)
            }
        } else {
            try await send.writeAll(buf: Self.head(Self.notFound, 0))
        }
        try await send.finish()
    }

    private static func size(of file: URL) -> Int64 {
        let attributes = try? FileManager.default.attributesOfItem(atPath: file.path)
        return (attributes?[.size] as? NSNumber)?.int64Value ?? 0
    }

    private static func head(_ result: UInt8, _ size: Int64) -> Data {
        var data = Data([result])
        withUnsafeBytes(of: size.bigEndian) { data.append(contentsOf: $0) }
        return data
    }

    private func secretKey() throws -> Data {
        if let key = try? Data(contentsOf: keyFile), key.count == 32 { return key }
        let key = Data((0..<32).map { _ in UInt8.random(in: 0...255) })
        try key.write(to: keyFile, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var file = keyFile
        try file.setResourceValues(values)
        return key
    }
}
