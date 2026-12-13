import LaraswiftClock
import LaraswiftHttp
import LaraswiftSql

/// The database of an app: raw SQL and transactions over one driver.
public struct Database: Sendable {
    // stored properties

    /// A database over a driver.
    public init(driver: any DatabaseDriver, clock: any WallClock) {
        fatalError("NOT_IMPLEMENTED: database.makeDatabase")
    }

    /// The dialect of the driver.
    public var dialect: SQLDialect {
        fatalError("NOT_IMPLEMENTED: database.dialect")
    }

    /// The clock for timestamps.
    public var clock: any WallClock {
        fatalError("NOT_IMPLEMENTED: database.clock")
    }

    /// Runs a query and decodes each row.
    public func select<T: Decodable>(_ type: T.Type, _ sql: String, _ bindings: [any SQLConvertible]) async throws -> [T] {
        fatalError("NOT_IMPLEMENTED: database.select")
    }

    /// Runs a query and decodes the first row.
    public func selectOne<T: Decodable>(_ type: T.Type, _ sql: String, _ bindings: [any SQLConvertible]) async throws -> T? {
        fatalError("NOT_IMPLEMENTED: database.selectOne")
    }

    /// Runs a query and returns the raw rows.
    public func rows(_ sql: String, _ bindings: [any SQLConvertible]) async throws -> [SQLRow] {
        fatalError("NOT_IMPLEMENTED: database.rows")
    }

    /// Runs a query and returns the first column of the first row.
    public func scalar(_ sql: String, _ bindings: [any SQLConvertible]) async throws -> SQLValue? {
        fatalError("NOT_IMPLEMENTED: database.scalar")
    }

    /// Runs a statement and returns the number of changed rows.
    public func execute(_ sql: String, _ bindings: [any SQLConvertible]) async throws -> Int {
        fatalError("NOT_IMPLEMENTED: database.execute")
    }

    /// Runs the body in a transaction.
    public func transaction<T: Sendable>(_ body: @Sendable (Database) async throws -> T) async throws -> T {
        fatalError("NOT_IMPLEMENTED: database.transaction")
    }

    /// Runs a callback after the transaction commits.
    public func afterCommit(_ callback: @escaping @Sendable () async -> Void) async {
        fatalError("NOT_IMPLEMENTED: database.afterCommit")
    }

    /// Tells if the current task is inside a transaction of this driver.
    public var inTransaction: Bool {
        fatalError("NOT_IMPLEMENTED: database.inTransaction")
    }
}

extension Request {

    /// The database of the app.
    public var db: Database {
        fatalError("NOT_IMPLEMENTED: database.requestDB")
    }
}

extension DatabaseError {

    /// The error text for logs.
    public var description: String {
        fatalError("NOT_IMPLEMENTED: database.errorDescription")
    }
}
