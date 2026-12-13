import LaraswiftDatabase
import LaraswiftSql
import SQLiteNIO

/// A SQLite driver with one serialized SQLiteNIO connection.
public final class SQLiteDriver: DatabaseDriver, Sendable {
    private let storage: SQLiteConnection.Storage
    /// The gate and the connection. Internal, so tests can see the queue.
    let state = SQLiteState()

    /// A driver for a sqlite: URL.
    public init(url: String) throws(DatabaseError) {
        let scheme = "sqlite:"
        guard url.lowercased().hasPrefix(scheme) else {
            throw DatabaseError(kind: .configuration, message: "Unsupported database URL scheme. Use sqlite::memory:, sqlite:<path> or sqlite://<path>.")
        }
        var path = String(url.dropFirst(scheme.count))
        if path.hasPrefix("//") { path = String(path.dropFirst(2)) }
        guard !path.isEmpty else {
            throw DatabaseError(kind: .configuration, message: "The SQLite database path is empty.")
        }
        storage = path == ":memory:" ? .memory : .file(path: path)
    }

    deinit {
        // SQLiteNIO asserts that a connection is closed before it is freed.
        if let connection = state.markClosed() {
            Task { try? await connection.close() }
        }
    }

    /// The dialect.
    public var dialect: SQLDialect { .sqlite }

    /// Waits until the task is cancelled, then closes the connection.
    public func run() async throws {
        // An AsyncStream that never yields ends its loop when the task is cancelled.
        let neverYields = AsyncStream<Void> { _ in }
        for await _ in neverYields {}
        // The task is cancelled here. Close in a new task, so the wait for the gate is not cancelled.
        let state = self.state
        await Task {
            guard (try? await state.acquire()) != nil else { return }
            defer { state.release() }
            if let connection = state.markClosed() {
                try? await connection.close()
            }
        }.value
    }

    /// Gives the body the one connection.
    public func withConnection<T: Sendable>(_ body: @Sendable (any DatabaseConnection) async throws -> T) async throws -> T {
        try await state.acquire()
        defer { state.release() }
        let connection = try await openIfNeeded()
        let wrapper = SQLiteDatabaseConnection(connection: connection)
        let result: T
        do {
            result = try await body(wrapper)
        } catch {
            // A body that stops (an error, a cancelled task) must not leave a transaction open.
            await wrapper.rollbackIfOpen()
            throw error
        }
        await wrapper.rollbackIfOpen()
        return result
    }

    /// Opens the connection on first use. Only the holder of the gate calls this.
    private func openIfNeeded() async throws -> SQLiteConnection {
        if state.isClosed {
            throw DatabaseError(kind: .connection, message: "The SQLite driver is closed.")
        }
        if let connection = state.connection { return connection }

        let connection: SQLiteConnection
        do {
            connection = try await SQLiteConnection.open(storage: storage)
        } catch {
            throw DatabaseError(kind: .connection, message: "Cannot open the SQLite database: \((error as? SQLiteError)?.message ?? "\(error)")")
        }
        var pragmas = ["PRAGMA foreign_keys = ON", "PRAGMA busy_timeout = 5000"]
        if storage != .memory { pragmas.append("PRAGMA journal_mode = WAL") }
        do {
            for pragma in pragmas {
                _ = try await connection.query(pragma, []) as [SQLiteRow]
            }
        } catch {
            try? await connection.close()
            throw SQLiteErrors.map(error, sql: nil)
        }
        state.store(connection)
        return connection
    }
}
