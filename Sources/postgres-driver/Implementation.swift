import Foundation
import LaraswiftDatabase
import LaraswiftSql
import Logging
import PostgresNIO

/// A Postgres driver with a PostgresNIO connection pool.
public final class PostgresDriver: DatabaseDriver, Sendable {
    /// The parsed URL. Internal, so tests can see it.
    let url: PostgresURL
    private let client: PostgresClient
    private let logger: Logger

    /// A driver for a postgres:// URL.
    public init(url: String, poolSize: Int, logger: Logger) throws(DatabaseError) {
        let parsed = try PostgresURL.parse(url)
        guard poolSize >= 1 else {
            throw DatabaseError(kind: .configuration, message: "The Postgres pool size must be at least 1, not \(poolSize).")
        }

        var tlsConfiguration = TLSConfiguration.makeClientConfiguration()
        let tls: PostgresClient.Configuration.TLS
        switch parsed.sslMode {
        case .disable:
            tls = .disable
        case .require:
            // Like libpq sslmode=require: encrypt, but do not check the certificate.
            tlsConfiguration.certificateVerification = .none
            tls = .require(tlsConfiguration)
        case .verifyFull:
            tlsConfiguration.certificateVerification = .fullVerification
            tls = .require(tlsConfiguration)
        }
        var configuration = PostgresClient.Configuration(
            host: parsed.host,
            port: parsed.port,
            username: parsed.user,
            password: parsed.password,
            database: parsed.database,
            tls: tls
        )
        configuration.options.maximumConnections = poolSize

        self.url = parsed
        self.logger = logger
        self.client = PostgresClient(configuration: configuration, backgroundLogger: logger)
    }

    /// The dialect.
    public var dialect: SQLDialect { .postgres }

    /// Runs the connection pool.
    public func run() async throws {
        await client.run()
    }

    /// Leases one pool connection for the body.
    public func withConnection<T: Sendable>(_ body: @Sendable (any DatabaseConnection) async throws -> T) async throws -> T {
        let logger = self.logger
        var bodyStarted = false
        do {
            return try await client.withConnection { connection in
                bodyStarted = true
                return try await body(PostgresDatabaseConnection(connection: connection, logger: logger))
            }
        } catch {
            // An error that comes before the body starts means that no connection was available.
            if !bodyStarted, !(error is DatabaseError), !(error is CancellationError) {
                if let mapped = PostgresErrors.map(error, sql: nil) as? DatabaseError { throw mapped }
                throw DatabaseError(kind: .connection, message: "Cannot connect to Postgres: \(error)")
            }
            throw error
        }
    }
}
