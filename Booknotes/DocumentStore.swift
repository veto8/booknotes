import Foundation
import SQLite3

struct StoredDocument {
    var id: String
    var body: [String: Any]
    var deleted: Bool
    var updatedAt: Int
}

final class DocumentStore: @unchecked Sendable {
    private var database: OpaquePointer?
    private let lock = NSLock()
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init(url: URL) throws {
        guard sqlite3_open(url.path, &database) == SQLITE_OK else {
            throw ReaderError("The notes database cannot be opened.")
        }
        let schema = """
            CREATE TABLE IF NOT EXISTS documents(
                _id TEXT PRIMARY KEY,
                _rev TEXT,
                type TEXT NOT NULL,
                doc TEXT NOT NULL,
                seq INTEGER,
                pending INTEGER NOT NULL DEFAULT 0,
                deleted INTEGER NOT NULL DEFAULT 0,
                updated_at INTEGER NOT NULL);
            CREATE INDEX IF NOT EXISTS documents_type ON documents(type, deleted);
            CREATE TABLE IF NOT EXISTS sync_state(key TEXT PRIMARY KEY, value TEXT NOT NULL);
            """
        guard sqlite3_exec(database, schema, nil, nil, nil) == SQLITE_OK else {
            throw ReaderError("The notes database cannot be prepared.")
        }
    }

    deinit { sqlite3_close(database) }

    func put(_ id: String, type: String, body: [String: Any]) throws {
        let now = currentSeconds()
        var copy = body
        copy["type"] = type
        copy["updated_at"] = now
        let text = String(decoding: try JSONSerialization.data(withJSONObject: copy), as: UTF8.self)
        try change(
            """
            INSERT INTO documents(_id, _rev, type, doc, seq, pending, deleted, updated_at)
            VALUES(?, '', ?, ?, NULL, 1, 0, ?)
            ON CONFLICT(_id) DO UPDATE SET type=excluded.type, doc=excluded.doc, seq=NULL,
                pending=1, deleted=0, updated_at=excluded.updated_at
            """,
            [id, type, text, now]
        )
    }

    func markDeleted(_ id: String) throws {
        try change("UPDATE documents SET deleted=1, pending=1, updated_at=? WHERE _id=?", [currentSeconds(), id])
    }

    func get(_ id: String) -> StoredDocument? {
        query("SELECT _id, doc, deleted, updated_at FROM documents WHERE _id=?", [id]).first
    }

    func list(_ type: String) -> [StoredDocument] {
        query(
            "SELECT _id, doc, deleted, updated_at FROM documents WHERE type=? AND deleted=0 ORDER BY updated_at DESC",
            [type]
        )
    }

    private func change(_ sql: String, _ values: [Any]) throws {
        lock.lock()
        defer { lock.unlock() }
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else { throw failure() }
        bind(values, to: statement)
        guard sqlite3_step(statement) == SQLITE_DONE else { throw failure() }
    }

    private func query(_ sql: String, _ values: [Any]) -> [StoredDocument] {
        lock.lock()
        defer { lock.unlock() }
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else { return [] }
        bind(values, to: statement)
        var rows: [StoredDocument] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let id = sqlite3_column_text(statement, 0), let doc = sqlite3_column_text(statement, 1) else { continue }
            let object = try? JSONSerialization.jsonObject(with: Data(String(cString: doc).utf8))
            rows.append(StoredDocument(
                id: String(cString: id),
                body: object as? [String: Any] ?? [:],
                deleted: sqlite3_column_int(statement, 2) != 0,
                updatedAt: Int(sqlite3_column_int64(statement, 3))
            ))
        }
        return rows
    }

    private func bind(_ values: [Any], to statement: OpaquePointer?) {
        for (index, value) in values.enumerated() {
            if let number = value as? Int {
                sqlite3_bind_int64(statement, Int32(index + 1), Int64(number))
            } else if let text = value as? String {
                sqlite3_bind_text(statement, Int32(index + 1), text, -1, transient)
            }
        }
    }

    private func failure() -> ReaderError {
        ReaderError("The note could not be saved: \(String(cString: sqlite3_errmsg(database)))")
    }
}
