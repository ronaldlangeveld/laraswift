import LaraswiftDatabase
import LaraswiftSql
import SQLiteNIO

/// A SQLite driver with one serialized SQLiteNIO connection.
public final class SQLiteDriver: DatabaseDriver, Sendable {
    // stored properties

    /// A driver for a sqlite: URL.
    public init(url: String) throws(DatabaseError) {
        fatalError("NOT_IMPLEMENTED: sqlite-driver.makeSQLite")
    }

    /// The dialect.
    public var dialect: SQLDialect {
        fatalError("NOT_IMPLEMENTED: sqlite-driver.sqliteDialect")
    }

    /// Waits until the task is cancelled, then closes the connection.
    public func run() async throws {
        fatalError("NOT_IMPLEMENTED: sqlite-driver.sqliteRun")
    }

    /// Gives the body the one connection.
    public func withConnection<T: Sendable>(_ body: @Sendable (any DatabaseConnection) async throws -> T) async throws -> T {
        fatalError("NOT_IMPLEMENTED: sqlite-driver.sqliteWithConnection")
    }
}
