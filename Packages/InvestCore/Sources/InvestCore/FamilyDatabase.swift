import Foundation
import CSQLite

/// SQLite owns the local document and its outbox in a single durable transaction.
/// Every identity/family has a distinct workspace; selecting another account never reuses it.
public final class FamilyDatabase: @unchecked Sendable {
    private var db:OpaquePointer?
    private let lock=NSRecursiveLock()
    private var transactionDepth=0
    public init(url:URL) throws {
        guard sqlite3_open_v2(url.path,&db,SQLITE_OPEN_CREATE|SQLITE_OPEN_READWRITE|SQLITE_OPEN_FULLMUTEX,nil)==SQLITE_OK else {throw FamilyError.corruptOperation}
        try sql("PRAGMA journal_mode=WAL; PRAGMA synchronous=FULL; CREATE TABLE IF NOT EXISTS cache (workspace TEXT NOT NULL, key TEXT NOT NULL, payload BLOB NOT NULL, PRIMARY KEY(workspace,key));")
        #if os(iOS)
        try FileManager.default.setAttributes([.protectionKey:FileProtectionType.completeUntilFirstUserAuthentication],ofItemAtPath:url.path)
        #endif
    }
    deinit {sqlite3_close(db)}
    private func sql(_ query:String) throws {guard sqlite3_exec(db,query,nil,nil,nil)==SQLITE_OK else {throw FamilyError.corruptOperation}}
    private func bind(_ string:String,_ index:Int32,_ stmt:OpaquePointer?) {sqlite3_bind_text(stmt,index,string,-1,unsafeBitCast(-1,to:sqlite3_destructor_type.self))}
    public func data(_ key:String,in workspace:String) throws -> Data? {
        lock.lock();defer{lock.unlock()};var stmt:OpaquePointer?
        guard sqlite3_prepare_v2(db,"SELECT payload FROM cache WHERE workspace=? AND key=?",-1,&stmt,nil)==SQLITE_OK else {throw FamilyError.corruptOperation}
        defer{sqlite3_finalize(stmt)};bind(workspace,1,stmt);bind(key,2,stmt)
        let status=sqlite3_step(stmt);if status==SQLITE_DONE{return nil};guard status==SQLITE_ROW else {throw FamilyError.corruptOperation}
        return Data(bytes:sqlite3_column_blob(stmt,0)!,count:Int(sqlite3_column_bytes(stmt,0)))
    }
    public func value<T:Decodable>(_ type:T.Type,_ key:String,in workspace:String) throws -> T? {
        guard let d=try data(key,in:workspace) else{return nil};return try JSONDecoder().decode(type,from:d)
    }
    public func set<T:Encodable>(_ value:T,_ key:String,in workspace:String) throws {try setData(FamilyCodec.encode(value),key,in:workspace)}
    public func setData(_ value:Data,_ key:String,in workspace:String) throws {
        lock.lock();defer{lock.unlock()};var stmt:OpaquePointer?
        guard sqlite3_prepare_v2(db,"INSERT OR REPLACE INTO cache(workspace,key,payload) VALUES(?,?,?)",-1,&stmt,nil)==SQLITE_OK else {throw FamilyError.corruptOperation}
        defer{sqlite3_finalize(stmt)};bind(workspace,1,stmt);bind(key,2,stmt)
        let result=value.withUnsafeBytes { bytes in sqlite3_bind_blob(stmt,3,bytes.baseAddress,Int32(value.count),unsafeBitCast(-1,to:sqlite3_destructor_type.self)) }
        guard result==SQLITE_OK,sqlite3_step(stmt)==SQLITE_DONE else {throw FamilyError.corruptOperation}
    }
    public func remove(_ key:String,in workspace:String) throws {
        lock.lock();defer{lock.unlock()};var stmt:OpaquePointer?;defer{sqlite3_finalize(stmt)}
        guard sqlite3_prepare_v2(db,"DELETE FROM cache WHERE workspace=? AND key=?",-1,&stmt,nil)==SQLITE_OK else {throw FamilyError.corruptOperation}
        bind(workspace,1,stmt);bind(key,2,stmt);guard sqlite3_step(stmt)==SQLITE_DONE else {throw FamilyError.corruptOperation}
    }
    public func transaction(_ action:()->Void) throws {try transactionThrowing {action()}}
    public func transactionThrowing<T>(_ action:() throws -> T) throws -> T {
        lock.lock();defer{lock.unlock()}
        // enqueue is atomic on its own and also participates in larger workspace transitions.
        // SQLite forbids nested BEGIN; savepoints preserve both levels of rollback.
        let depth=transactionDepth
        let savepoint="invest_transaction_"+String(depth)
        try sql(depth==0 ? "BEGIN IMMEDIATE":"SAVEPOINT "+savepoint)
        transactionDepth += 1
        defer{transactionDepth -= 1}
        do {
            let result=try action()
            try sql(depth==0 ? "COMMIT":"RELEASE SAVEPOINT "+savepoint)
            return result
        } catch {
            if depth==0 {try? sql("ROLLBACK")}
            else {try? sql("ROLLBACK TO SAVEPOINT "+savepoint);try? sql("RELEASE SAVEPOINT "+savepoint)}
            throw error
        }
    }
    public func enqueue(_ operation:FamilyOperation, portfolio:Portfolio,workspace:String) throws {
        let document=try FamilyCodec.encode(portfolio)
        guard document.count<100_000_000,try FamilyCodec.encode(operation).count<100_000_000 else{throw ImportFailure.tooLarge}
        try transactionThrowing {
            var queue=try value([FamilyOperation].self,"outbox",in:workspace) ?? []
            if !queue.contains(where:{$0.id==operation.id}) {queue.append(operation)}
            let pending=try FamilyCodec.encode(queue)
            guard pending.count<100_000_000 else{throw ImportFailure.tooLarge}
            try setData(pending,"outbox",in:workspace);try setData(document,"portfolio",in:workspace)
        }
    }
    public func clearWorkspace(_ workspace:String) throws {
        lock.lock();defer{lock.unlock()};var stmt:OpaquePointer?;defer{sqlite3_finalize(stmt)}
        guard sqlite3_prepare_v2(db,"DELETE FROM cache WHERE workspace=?",-1,&stmt,nil)==SQLITE_OK else{throw FamilyError.corruptOperation}
        bind(workspace,1,stmt);guard sqlite3_step(stmt)==SQLITE_DONE else{throw FamilyError.corruptOperation}
    }
}
