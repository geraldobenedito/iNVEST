import Foundation
import CSQLite

/// SQLite owns the local document and its outbox in a single durable transaction.
/// Every identity/family has a distinct workspace; selecting another account never reuses it.
public final class FamilyDatabase: @unchecked Sendable {
    private var db: OpaquePointer?
    private let lock = NSRecursiveLock()
    private var transactionDepth = 0

    public init(url: URL) throws {
        do {
            guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK,
                  sqlite3_busy_timeout(db, 250) == SQLITE_OK else { throw FamilyError.corruptOperation }
            try sql("""
                PRAGMA journal_mode=WAL;
                PRAGMA synchronous=FULL;
                CREATE TABLE IF NOT EXISTS cache (
                    workspace TEXT NOT NULL, key TEXT NOT NULL, payload BLOB NOT NULL,
                    outbox_count INTEGER, PRIMARY KEY(workspace,key)
                );
                """)
            if try !hasOutboxCountColumn() {
                try transactionThrowing {
                    if try !hasOutboxCountColumn() {
                        try sql("ALTER TABLE cache ADD COLUMN outbox_count INTEGER")
                    }
                }
            }
            try sql("""
                CREATE INDEX IF NOT EXISTS cache_outbox_count ON cache(workspace,key,outbox_count) WHERE key='outbox'
                """)
            #if os(iOS)
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: url.path)
            #endif
        } catch {
            sqlite3_close(db)
            db = nil
            throw error
        }
    }

    deinit { sqlite3_close(db) }

    private func sql(_ query: String) throws {
        guard sqlite3_exec(db, query, nil, nil, nil) == SQLITE_OK else { throw FamilyError.corruptOperation }
    }

    private func statement<T>(_ query: String, bindings: [String] = [], _ action: (OpaquePointer) throws -> T) throws -> T {
        lock.lock()
        defer { lock.unlock() }
        var prepared: OpaquePointer?
        guard sqlite3_prepare_v2(db, query, -1, &prepared, nil) == SQLITE_OK, let stmt = prepared else {
            throw FamilyError.corruptOperation
        }
        defer { sqlite3_finalize(stmt) }
        for (index, value) in bindings.enumerated() {
            let status = sqlite3_bind_text(stmt, Int32(index + 1), value, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            guard status == SQLITE_OK else { throw FamilyError.corruptOperation }
        }
        return try action(stmt)
    }

    private func hasOutboxCountColumn() throws -> Bool {
        try statement("PRAGMA table_info(cache)") { stmt in
            var status = sqlite3_step(stmt)
            while status == SQLITE_ROW {
                if let name = sqlite3_column_text(stmt, 1), String(cString: name) == "outbox_count" { return true }
                status = sqlite3_step(stmt)
            }
            guard status == SQLITE_DONE else { throw FamilyError.corruptOperation }
            return false
        }
    }

    public func data(_ key: String, in workspace: String) throws -> Data? {
        try statement("SELECT payload FROM cache WHERE workspace=? AND key=?", bindings: [workspace, key]) { stmt in
            switch sqlite3_step(stmt) {
            case SQLITE_ROW:
                let count = Int(sqlite3_column_bytes(stmt, 0))
                if count == 0 { return Data() }
                guard let bytes = sqlite3_column_blob(stmt, 0) else { throw FamilyError.corruptOperation }
                return Data(bytes: bytes, count: count)
            case SQLITE_DONE: return nil
            default: throw FamilyError.corruptOperation
            }
        }
    }

    public func value<T: Decodable>(_ type: T.Type, _ key: String, in workspace: String) throws -> T? {
        guard let bytes = try data(key, in: workspace) else { return nil }
        return try JSONDecoder().decode(type, from: bytes)
    }

    public func set<T: Encodable>(_ value: T, _ key: String, in workspace: String) throws {
        try setData(FamilyCodec.encode(value), key, in: workspace)
    }

    public func setData(_ value: Data, _ key: String, in workspace: String) throws {
        try write(value, key, in: workspace, outboxCount: nil)
    }

    private func write(_ value: Data, _ key: String, in workspace: String, outboxCount: Int?) throws {
        try statement("""
            INSERT INTO cache(workspace,key,payload,outbox_count) VALUES(?,?,?,?)
            ON CONFLICT(workspace,key) DO UPDATE SET payload=excluded.payload, outbox_count=excluded.outbox_count
            """, bindings: [workspace, key]) { stmt in
            let blobStatus = value.isEmpty ? sqlite3_bind_zeroblob(stmt, 3, 0) : value.withUnsafeBytes { bytes in
                sqlite3_bind_blob64(stmt, 3, bytes.baseAddress, UInt64(bytes.count), unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            }
            let countStatus = outboxCount.map { sqlite3_bind_int64(stmt, 4, Int64($0)) } ?? sqlite3_bind_null(stmt, 4)
            guard blobStatus == SQLITE_OK, countStatus == SQLITE_OK, sqlite3_step(stmt) == SQLITE_DONE else {
                throw FamilyError.corruptOperation
            }
        }
    }

    public func outboxCount(in workspace: String) throws -> Int {
        // Read the covering index so even a large outbox BLOB stays off the read path.
        let count: Int? = try statement("""
            SELECT outbox_count FROM cache INDEXED BY cache_outbox_count WHERE workspace=? AND key='outbox'
            """, bindings: [workspace]) { stmt in
            switch sqlite3_step(stmt) {
            case SQLITE_DONE: return 0
            case SQLITE_ROW:
                return sqlite3_column_type(stmt, 0) == SQLITE_NULL ? nil : Int(sqlite3_column_int64(stmt, 0))
            default: throw FamilyError.corruptOperation
            }
        }
        if let count { return count }
        // Older builds write the original payload and leave this optional column NULL.
        return try value([FamilyOperation].self, "outbox", in: workspace)?.count ?? 0
    }

    public func setOutbox(_ operations: [FamilyOperation], in workspace: String) throws {
        let payload = try FamilyCodec.encode(operations)
        guard payload.count < 100_000_000 else { throw ImportFailure.tooLarge }
        try write(payload, "outbox", in: workspace, outboxCount: operations.count)
    }

    public func remove(_ key: String, in workspace: String) throws {
        try statement("DELETE FROM cache WHERE workspace=? AND key=?", bindings: [workspace, key]) { stmt in
            guard sqlite3_step(stmt) == SQLITE_DONE else { throw FamilyError.corruptOperation }
        }
    }

    public func transaction(_ action: () -> Void) throws { try transactionThrowing { action() } }

    public func transactionThrowing<T>(_ action: () throws -> T) throws -> T {
        lock.lock()
        defer { lock.unlock() }
        // Enqueue can also participate in a larger workspace transition.
        let depth = transactionDepth
        let savepoint = "invest_transaction_" + String(depth)
        try sql(depth == 0 ? "BEGIN IMMEDIATE" : "SAVEPOINT " + savepoint)
        transactionDepth += 1
        defer { transactionDepth -= 1 }
        do {
            let result = try action()
            try sql(depth == 0 ? "COMMIT" : "RELEASE SAVEPOINT " + savepoint)
            return result
        } catch {
            if depth == 0 {
                try? sql("ROLLBACK")
            } else {
                try? sql("ROLLBACK TO SAVEPOINT " + savepoint)
                try? sql("RELEASE SAVEPOINT " + savepoint)
            }
            throw error
        }
    }

    public func enqueue(_ operation: FamilyOperation, portfolio: Portfolio, workspace: String) throws {
        try enqueue(contentsOf: [operation], portfolio: portfolio, workspace: workspace)
    }

    public func enqueue(contentsOf operations: [FamilyOperation], portfolio: Portfolio, workspace: String) throws {
        guard !operations.isEmpty else { return }
        let document = try FamilyCodec.encode(portfolio)
        guard document.count < 100_000_000 else { throw ImportFailure.tooLarge }
        try transactionThrowing {
            var queue = try value([FamilyOperation].self, "outbox", in: workspace) ?? []
            var queuedIDs = Set(queue.map(\.id))
            queue.append(contentsOf: operations.filter { queuedIDs.insert($0.id).inserted })
            try setOutbox(queue, in: workspace)
            try setData(document, "portfolio", in: workspace)
        }
    }

    public func clearWorkspace(_ workspace: String) throws {
        try statement("DELETE FROM cache WHERE workspace=?", bindings: [workspace]) { stmt in
            guard sqlite3_step(stmt) == SQLITE_DONE else { throw FamilyError.corruptOperation }
        }
    }
}
