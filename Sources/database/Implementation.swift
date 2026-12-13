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
            // Late afterCommit calls run at once after this block, also on an error.
            defer { _ = scope.endCallbacks() }
            _ = try await connection.execute(begin, [])
            var scopes = TransactionContext.scopes
            scopes[key] = ScopeReference(scope: scope, savepoint: 0)
            let result: T
            do {
                result = try await TransactionContext.$scopes.withValue(scopes) {
                    try await body(self)
                }
            } catch {
                // No new statement can use the connection, and the running ones end, before ROLLBACK.
                await scope.closeForWork()
                await Self.finish("ROLLBACK", on: connection)
                throw error
            }
            await scope.closeForWork()
            do {
                try await Self.finishThrowing("COMMIT", on: connection)
            } catch {
                // A failed COMMIT can leave the transaction open (SQLite busy): close it.
                await Self.finish("ROLLBACK", on: connection)
                throw error
            }
            // Callbacks that were added until now are queued; later ones run at once.
            return (result, scope.endCallbacks())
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
        // One transaction is used by one task at a time: a sibling nested transaction of the same
        // parent that is still open makes this call throw. It never waits (it could deadlock).
        let id = try scope.openSavepoint(parent: current.savepoint)
        let name = "sp\(id)"
        do {
            guard try scope.enter(level: nil) else {
                throw DatabaseError(kind: .transaction, message: "The transaction has ended.")
            }
            defer { scope.leave() }
            _ = try await scope.connection.execute("SAVEPOINT \(name)", [])
        } catch {
            scope.endSavepoint(id, rolledBack: true)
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
            await Self.finishSavepoint("ROLLBACK TO SAVEPOINT \(name)", in: scope)
            scope.endSavepoint(id, rolledBack: true)
            throw error
        }
        do {
            try await Self.finishSavepointThrowing("RELEASE SAVEPOINT \(name)", in: scope)
        } catch {
            scope.endSavepoint(id, rolledBack: true)
            throw error
        }
        scope.endSavepoint(id, rolledBack: false)
        return result
    }

    /// Ends a savepoint in a new unstructured task (see finishThrowing). When the transaction has
    /// ended there is nothing left to end, and the connection must not be used.
    private static func finishSavepointThrowing(_ sql: String, in scope: TransactionScope) async throws {
        _ = try await Task {
            guard try scope.enter(level: nil) else { return }
            defer { scope.leave() }
            _ = try await scope.connection.execute(sql, [])
        }.value
    }

    private static func finishSavepoint(_ sql: String, in scope: TransactionScope) async {
        try? await finishSavepointThrowing(sql, in: scope)
    }

    /// Runs a callback after the transaction commits.
    public func afterCommit(_ callback: @escaping @Sendable () async -> Void) async {
        if let current = TransactionContext.scopes[ObjectIdentifier(driver)],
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
    /// The statement runs between enter and leave of the scope, so COMMIT and ROLLBACK wait for it.
    /// A transaction that has ended is ignored, so a late task never uses its connection.
    private func withConnection<R: Sendable>(_ work: @Sendable (any DatabaseConnection) async throws -> R) async throws -> R {
        if let current = TransactionContext.scopes[ObjectIdentifier(driver)],
           try current.scope.enter(level: current.savepoint) {
            defer { current.scope.leave() }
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

    /// The reference of a scope that still takes statements, or nil when there is none or it has ended.
    static func current(for key: ObjectIdentifier) -> ScopeReference? {
        guard let reference = scopes[key], reference.scope.isOpen else { return nil }
        return reference
    }
}

/// The state of one transaction: its pinned connection, the savepoints and the afterCommit callbacks.
/// Child tasks can use it at the same time, so every member takes the lock.
///
/// Two states end separately. The scope takes statements until the body has ended; then it is
/// closed for new work, and COMMIT or ROLLBACK waits until the statements that run (the in-flight
/// count) are done. The scope takes afterCommit callbacks until COMMIT or ROLLBACK has finished.
final class TransactionScope: @unchecked Sendable {
    let connection: any DatabaseConnection
    private let lock = NSLock()
    /// True until the scope is closed for new statements.
    private var open = true
    /// The number of statements that run on the connection now.
    private var inFlight = 0
    private var drained: CheckedContinuation<Void, Never>?
    /// True until COMMIT or ROLLBACK has finished.
    private var acceptsCallbacks = true
    /// The last savepoint number. It only grows, so no two savepoints of a transaction share a name.
    private var lastSavepoint = 0
    private var parents: [Int: Int] = [:]
    /// The number of open nested transactions of each parent (0 is the outer transaction).
    private var openChildren: [Int: Int] = [:]
    private var rolledBack: Set<Int> = []
    private var pending: [(callback: AfterCommitCallback, savepoint: Int)] = []

    init(connection: any DatabaseConnection) {
        self.connection = connection
    }

    /// False after the scope was closed for new statements.
    var isOpen: Bool {
        lock.withLock { open }
    }

    /// Starts a statement. Returns false when the scope is closed: the caller must not use the
    /// connection. A caller that passes its savepoint level gets an error when a nested transaction
    /// of that level is open, because then another task uses the transaction at the same time and
    /// the statement would join the savepoint of that task.
    func enter(level: Int?) throws -> Bool {
        try lock.withLock {
            guard open else { return false }
            if let level, openChildren[level, default: 0] > 0 {
                throw DatabaseError(
                    kind: .transaction,
                    message: "Concurrent use of one transaction by child tasks is not supported."
                )
            }
            inFlight += 1
            return true
        }
    }

    /// Ends a statement that enter allowed.
    func leave() {
        let waiter = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            inFlight -= 1
            guard inFlight == 0, !open, let waiter = drained else { return nil }
            drained = nil
            return waiter
        }
        waiter?.resume()
    }

    /// Closes the scope for new statements and waits, without blocking a thread, until the statements
    /// that run have ended. The wait ignores cancellation: COMMIT and ROLLBACK must run.
    func closeForWork() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let idle = lock.withLock { () -> Bool in
                open = false
                if inFlight == 0 { return true }
                drained = continuation
                return false
            }
            if idle { continuation.resume() }
        }
    }

    /// Adds a callback. Returns false when COMMIT or ROLLBACK has finished: the caller runs the
    /// callback at once. A callback of a savepoint that was rolled back is dropped.
    func add(_ callback: @escaping AfterCommitCallback, savepoint: Int) -> Bool {
        lock.withLock {
            guard acceptsCallbacks else { return false }
            if !isDead(savepoint) {
                pending.append((callback, savepoint))
            }
            return true
        }
    }

    /// Ends the callbacks: returns the queued ones, and later calls of add return false.
    func endCallbacks() -> [AfterCommitCallback] {
        lock.withLock {
            acceptsCallbacks = false
            let result = pending.map(\.callback)
            pending = []
            return result
        }
    }

    /// Opens a savepoint under the parent and returns its number. It throws when another nested
    /// transaction of the same parent is open.
    func openSavepoint(parent: Int) throws -> Int {
        try lock.withLock {
            guard open else {
                throw DatabaseError(kind: .transaction, message: "The transaction has ended.")
            }
            guard openChildren[parent, default: 0] == 0 else {
                throw DatabaseError(
                    kind: .transaction,
                    message: "Concurrent nested transactions in one transaction are not supported."
                )
            }
            lastSavepoint += 1
            parents[lastSavepoint] = parent
            openChildren[parent] = 1
            return lastSavepoint
        }
    }

    /// Ends a savepoint. When it did not complete, its callbacks, and those of its children, are dropped.
    func endSavepoint(_ id: Int, rolledBack didRollBack: Bool) {
        lock.withLock {
            if let parent = parents[id] { openChildren[parent] = 0 }
            guard didRollBack else { return }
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
