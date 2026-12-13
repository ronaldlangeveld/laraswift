import Foundation
import LaraswiftClock
import LaraswiftHttp
import LaraswiftSql

/// The database of an app: raw SQL and transactions over one driver.
public struct Database: Sendable {
    /// The driver of this database.
    public let driver: any DatabaseDriver

    /// The clock for timestamps.
    public let clock: any WallClock

    /// A database over a driver.
    public init(driver: any DatabaseDriver, clock: any WallClock) {
        self.driver = driver
        self.clock = clock
    }

    /// The dialect of the driver.
    public var dialect: SQLDialect {
        driver.dialect
    }

    /// Runs a query and decodes each row.
    public func select<T: Decodable>(_ type: T.Type, _ sql: String, _ bindings: [any SQLConvertible]) async throws -> [T] {
        let rows = try await rows(sql, bindings)
        var result: [T] = []
        result.reserveCapacity(rows.count)
        for row in rows {
            result.append(try row.decode(type))
        }
        return result
    }

    /// Runs a query and decodes the first row.
    public func selectOne<T: Decodable>(_ type: T.Type, _ sql: String, _ bindings: [any SQLConvertible]) async throws -> T? {
        guard let row = try await rows(sql, bindings).first else { return nil }
        return try row.decode(type)
    }

    /// Runs a query and returns the raw rows.
    public func rows(_ sql: String, _ bindings: [any SQLConvertible]) async throws -> [SQLRow] {
        let statement = try compile(sql, bindings)
        return try await withConnection { connection in
            try await connection.query(statement.sql, statement.bindings)
        }
    }

    /// Runs a query and returns the first column of the first row.
    public func scalar(_ sql: String, _ bindings: [any SQLConvertible]) async throws -> SQLValue? {
        guard let row = try await rows(sql, bindings).first, let column = row.columns.first else { return nil }
        return row.value(column)
    }

    /// Runs a statement and returns the number of changed rows.
    public func execute(_ sql: String, _ bindings: [any SQLConvertible]) async throws -> Int {
        let statement = try compile(sql, bindings)
        return try await withConnection { connection in
            try await connection.execute(statement.sql, statement.bindings)
        }
    }

    /// Runs the body in a transaction.
    public func transaction<T: Sendable>(_ body: @Sendable (Database) async throws -> T) async throws -> T {
        let key = ObjectIdentifier(driver)
        if let current = TransactionContext.current(for: key) {
            return try await nestedTransaction(in: current, body)
        }
        let begin = dialect.beginTransaction
        let (value, callbacks) = try await driver.withConnection { connection -> (T, [AfterCommitCallback]) in
            let scope = TransactionScope(connection: connection)
            // The scope is closed when this block ends, after COMMIT or ROLLBACK, also on an error.
            defer { scope.close() }
            _ = try await connection.execute(begin, [])
            var scopes = TransactionContext.scopes
            scopes[key] = ScopeReference(scope: scope, savepoint: 0)
            let result: T
            do {
                result = try await TransactionContext.$scopes.withValue(scopes) {
                    try await body(self)
                }
            } catch {
                await Self.finish("ROLLBACK", on: connection)
                throw error
            }
            do {
                try await Self.finishThrowing("COMMIT", on: connection)
            } catch {
                // A failed COMMIT can leave the transaction open (SQLite busy): close it.
                await Self.finish("ROLLBACK", on: connection)
                throw error
            }
            return (result, scope.callbacks())
        }
        // The connection is back in the pool: callbacks can use the database again.
        for callback in callbacks {
            await callback()
        }
        return value
    }

    /// Runs COMMIT, ROLLBACK or a savepoint end in a new unstructured task. A cancelled task
    /// would make the driver throw CancellationError, and the transaction would stay open.
    private static func finishThrowing(_ sql: String, on connection: any DatabaseConnection) async throws {
        _ = try await Task { try await connection.execute(sql, []) }.value
    }

    private static func finish(_ sql: String, on connection: any DatabaseConnection) async {
        _ = try? await finishThrowing(sql, on: connection)
    }

    private func nestedTransaction<T: Sendable>(
        in current: ScopeReference,
        _ body: @Sendable (Database) async throws -> T
    ) async throws -> T {
        let scope = current.scope
        // Sibling savepoints of one parent run one after another: an interleaved ROLLBACK TO or
        // RELEASE of one would remove the savepoint of the other.
        let lock = scope.siblingLock(parent: current.savepoint)
        try await lock.acquire()
        defer { lock.release() }
        let id = try scope.openSavepoint(parent: current.savepoint)
        let name = "sp\(id)"
        do {
            _ = try await scope.connection.execute("SAVEPOINT \(name)", [])
        } catch {
            scope.discardSavepoint(id)
            throw error
        }
        var scopes = TransactionContext.scopes
        scopes[ObjectIdentifier(driver)] = ScopeReference(scope: scope, savepoint: id)
        let result: T
        do {
            result = try await TransactionContext.$scopes.withValue(scopes) {
                try await body(self)
            }
        } catch {
            await Self.finish("ROLLBACK TO SAVEPOINT \(name)", on: scope.connection)
            scope.discardSavepoint(id)
            throw error
        }
        do {
            try await Self.finishThrowing("RELEASE SAVEPOINT \(name)", on: scope.connection)
        } catch {
            scope.discardSavepoint(id)
            throw error
        }
        return result
    }

    /// Runs a callback after the transaction commits.
    public func afterCommit(_ callback: @escaping @Sendable () async -> Void) async {
        if let current = TransactionContext.current(for: ObjectIdentifier(driver)),
           current.scope.add(callback, savepoint: current.savepoint) {
            return
        }
        // No transaction, or the transaction of this task has ended.
        await callback()
    }

    /// Tells if the current task is inside a transaction of this driver.
    public var inTransaction: Bool {
        TransactionContext.current(for: ObjectIdentifier(driver)) != nil
    }

    private func compile(_ sql: String, _ bindings: [any SQLConvertible]) throws -> SQLStatement {
        try dialect.compile(SQLStatement(sql: sql, bindings: bindings.map { $0.sqlValue }))
    }

    /// Uses the connection of the transaction of this task, or leases one from the driver.
    /// A transaction that has ended is ignored, so a late task never uses its connection.
    private func withConnection<R: Sendable>(_ work: @Sendable (any DatabaseConnection) async throws -> R) async throws -> R {
        if let current = TransactionContext.current(for: ObjectIdentifier(driver)) {
            return try await work(current.scope.connection)
        }
        return try await driver.withConnection(work)
    }
}

typealias AfterCommitCallback = @Sendable () async -> Void

/// A transaction scope and the savepoint that the current task works in (0 is the outer transaction).
struct ScopeReference: Sendable {
    let scope: TransactionScope
    let savepoint: Int
}

/// The task-local transaction scopes, one for each driver object.
enum TransactionContext {
    @TaskLocal static var scopes: [ObjectIdentifier: ScopeReference] = [:]

    /// The reference of an open scope, or nil when there is none or it has ended.
    static func current(for key: ObjectIdentifier) -> ScopeReference? {
        guard let reference = scopes[key], reference.scope.isOpen else { return nil }
        return reference
    }
}

/// The state of one transaction: its pinned connection, the savepoints and the afterCommit callbacks.
/// Child tasks can use it at the same time, so every member takes the lock.
final class TransactionScope: @unchecked Sendable {
    let connection: any DatabaseConnection
    private let lock = NSLock()
    private var open = true
    /// The last savepoint number. It only grows, so no two savepoints of a transaction share a name.
    private var lastSavepoint = 0
    private var parents: [Int: Int] = [:]
    private var rolledBack: Set<Int> = []
    private var pending: [(callback: AfterCommitCallback, savepoint: Int)] = []
    private var locks: [Int: AsyncLock] = [:]

    init(connection: any DatabaseConnection) {
        self.connection = connection
    }

    /// False after COMMIT or ROLLBACK.
    var isOpen: Bool {
        lock.withLock { open }
    }

    func close() {
        lock.withLock { open = false }
    }

    /// Adds a callback. Returns false when the scope has ended: the caller runs the callback at once.
    /// A callback of a savepoint that was rolled back is dropped.
    func add(_ callback: @escaping AfterCommitCallback, savepoint: Int) -> Bool {
        lock.withLock {
            guard open else { return false }
            if !isDead(savepoint) {
                pending.append((callback, savepoint))
            }
            return true
        }
    }

    func callbacks() -> [AfterCommitCallback] {
        lock.withLock { pending.map(\.callback) }
    }

    /// The lock that orders the nested transactions with one parent.
    func siblingLock(parent: Int) -> AsyncLock {
        lock.withLock {
            if let existing = locks[parent] { return existing }
            let created = AsyncLock()
            locks[parent] = created
            return created
        }
    }

    /// Opens a savepoint under the parent and returns its number.
    func openSavepoint(parent: Int) throws -> Int {
        try lock.withLock {
            guard open else {
                throw DatabaseError(kind: .transaction, message: "The transaction has ended.")
            }
            lastSavepoint += 1
            parents[lastSavepoint] = parent
            return lastSavepoint
        }
    }

    /// Ends a savepoint that did not complete: its callbacks, and those of its children, are dropped.
    func discardSavepoint(_ id: Int) {
        lock.withLock {
            rolledBack.insert(id)
            pending.removeAll { isDead($0.savepoint) }
        }
    }

    /// True when the savepoint or one of its parents was rolled back. The caller holds the lock.
    private func isDead(_ savepoint: Int) -> Bool {
        var current = savepoint
        while current != 0 {
            if rolledBack.contains(current) { return true }
            current = parents[current] ?? 0
        }
        return false
    }
}

/// A FIFO lock for async code. A waiting task throws CancellationError when it is cancelled.
final class AsyncLock: @unchecked Sendable {
    private struct Waiter {
        let id: UInt64
        let continuation: CheckedContinuation<Void, any Error>
    }

    private let lock = NSLock()
    private var busy = false
    private var waiters: [Waiter] = []
    private var nextID: UInt64 = 0

    func acquire() async throws {
        let id = lock.withLock { () -> UInt64 in
            nextID += 1
            return nextID
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let granted: Bool? = lock.withLock {
                    if Task.isCancelled { return nil }
                    if busy {
                        waiters.append(Waiter(id: id, continuation: continuation))
                        return false
                    }
                    busy = true
                    return true
                }
                switch granted {
                case nil: continuation.resume(throwing: CancellationError())
                case true?: continuation.resume()
                case false?: break
                }
            }
        } onCancel: {
            let waiter = lock.withLock { () -> Waiter? in
                guard let index = waiters.firstIndex(where: { $0.id == id }) else { return nil }
                return waiters.remove(at: index)
            }
            waiter?.continuation.resume(throwing: CancellationError())
        }
    }

    func release() {
        let next = lock.withLock { () -> Waiter? in
            if waiters.isEmpty {
                busy = false
                return nil
            }
            return waiters.removeFirst()
        }
        next?.continuation.resume()
    }
}

extension Request {

    /// The database of the app.
    public var db: Database {
        guard let database = services.get(Database.self) else {
            fatalError("Database is not registered. Add DatabasePackage to Options.packages.")
        }
        return database
    }
}

extension DatabaseError {

    /// The error text for logs.
    public var description: String {
        if let sql {
            return "\(message) (SQL: \(sql))"
        }
        return message
    }
}
