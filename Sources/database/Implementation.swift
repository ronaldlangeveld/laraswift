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
        if let scope = TransactionContext.scopes[key] {
            return try await nestedTransaction(in: scope, body)
        }
        let begin = dialect.beginTransaction
        let (value, callbacks) = try await driver.withConnection { connection -> (T, [AfterCommitCallback]) in
            let scope = TransactionScope(connection: connection)
            _ = try await connection.execute(begin, [])
            var scopes = TransactionContext.scopes
            scopes[key] = scope
            let result: T
            do {
                result = try await TransactionContext.$scopes.withValue(scopes) {
                    try await body(self)
                }
            } catch {
                _ = try? await connection.execute("ROLLBACK", [])
                throw error
            }
            do {
                _ = try await connection.execute("COMMIT", [])
            } catch {
                // A failed COMMIT can leave the transaction open (SQLite busy): close it.
                _ = try? await connection.execute("ROLLBACK", [])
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

    private func nestedTransaction<T: Sendable>(
        in scope: TransactionScope,
        _ body: @Sendable (Database) async throws -> T
    ) async throws -> T {
        let (level, mark) = scope.enterSavepoint()
        let name = "sp\(level)"
        do {
            _ = try await scope.connection.execute("SAVEPOINT \(name)", [])
        } catch {
            scope.leaveSavepoint(keepingCallbacks: false, mark: mark)
            throw error
        }
        let result: T
        do {
            result = try await body(self)
        } catch {
            _ = try? await scope.connection.execute("ROLLBACK TO SAVEPOINT \(name)", [])
            scope.leaveSavepoint(keepingCallbacks: false, mark: mark)
            throw error
        }
        do {
            _ = try await scope.connection.execute("RELEASE SAVEPOINT \(name)", [])
        } catch {
            scope.leaveSavepoint(keepingCallbacks: false, mark: mark)
            throw error
        }
        scope.leaveSavepoint(keepingCallbacks: true, mark: mark)
        return result
    }

    /// Runs a callback after the transaction commits.
    public func afterCommit(_ callback: @escaping @Sendable () async -> Void) async {
        if let scope = TransactionContext.scopes[ObjectIdentifier(driver)] {
            scope.add(callback)
        } else {
            await callback()
        }
    }

    /// Tells if the current task is inside a transaction of this driver.
    public var inTransaction: Bool {
        TransactionContext.scopes[ObjectIdentifier(driver)] != nil
    }

    private func compile(_ sql: String, _ bindings: [any SQLConvertible]) throws -> SQLStatement {
        try dialect.compile(SQLStatement(sql: sql, bindings: bindings.map { $0.sqlValue }))
    }

    /// Uses the connection of the transaction of this task, or leases one from the driver.
    private func withConnection<R: Sendable>(_ work: @Sendable (any DatabaseConnection) async throws -> R) async throws -> R {
        if let scope = TransactionContext.scopes[ObjectIdentifier(driver)] {
            return try await work(scope.connection)
        }
        return try await driver.withConnection(work)
    }
}

typealias AfterCommitCallback = @Sendable () async -> Void

/// The task-local transaction scopes, one for each driver object.
enum TransactionContext {
    @TaskLocal static var scopes: [ObjectIdentifier: TransactionScope] = [:]
}

/// The state of one open transaction: its pinned connection, the savepoint depth and the afterCommit callbacks.
/// The depth and the callbacks assume that the body runs its nested transactions one after another.
final class TransactionScope: @unchecked Sendable {
    let connection: any DatabaseConnection
    private let lock = NSLock()
    private var depth = 0
    private var pending: [AfterCommitCallback] = []

    init(connection: any DatabaseConnection) {
        self.connection = connection
    }

    func add(_ callback: @escaping AfterCommitCallback) {
        lock.lock()
        defer { lock.unlock() }
        pending.append(callback)
    }

    func callbacks() -> [AfterCommitCallback] {
        lock.lock()
        defer { lock.unlock() }
        return pending
    }

    /// Opens a level. Returns the savepoint number and the callback count to go back to on a rollback.
    func enterSavepoint() -> (level: Int, mark: Int) {
        lock.lock()
        defer { lock.unlock() }
        depth += 1
        return (depth, pending.count)
    }

    func leaveSavepoint(keepingCallbacks: Bool, mark: Int) {
        lock.lock()
        defer { lock.unlock() }
        depth -= 1
        if !keepingCallbacks, pending.count > mark {
            pending.removeSubrange(mark...)
        }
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
