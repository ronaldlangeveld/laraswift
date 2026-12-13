import LaraswiftDatabase
import LaraswiftSql
import Logging
import PostgresNIO

/// A Postgres driver with a PostgresNIO connection pool.
public final class PostgresDriver: DatabaseDriver, Sendable {
    // stored properties

    /// A driver for a postgres:// URL.
    public init(url: String, poolSize: Int, logger: Logger) throws(DatabaseError) {
        fatalError("NOT_IMPLEMENTED: postgres-driver.makePostgres")
    }

    /// The dialect.
    public var dialect: SQLDialect {
        fatalError("NOT_IMPLEMENTED: postgres-driver.pgDialect")
    }

    /// Runs the connection pool.
    public func run() async throws {
        fatalError("NOT_IMPLEMENTED: postgres-driver.pgRun")
    }

    /// Leases one pool connection for the body.
    public func withConnection<T: Sendable>(_ body: @Sendable (any DatabaseConnection) async throws -> T) async throws -> T {
        fatalError("NOT_IMPLEMENTED: postgres-driver.pgWithConnection")
    }
}
