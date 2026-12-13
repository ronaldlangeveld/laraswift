import LaraswiftDatabase
import LaraswiftSql
import SQLiteNIO

/// The connection that a body gets. It is valid only while the body runs.
struct SQLiteDatabaseConnection: DatabaseConnection {
    let connection: SQLiteConnection

    func query(_ sql: String, _ bindings: [SQLValue]) async throws -> [SQLRow] {
        try await run(sql, bindings)
    }

    func execute(_ sql: String, _ bindings: [SQLValue]) async throws -> Int {
        // SQLiteNIO has no API for sqlite3_changes(). The gate serializes the connection, so
        // total_changes() and changes() right after the statement belong to this statement.
        // A statement that changes nothing (for example DDL) leaves total_changes() as it was.
        let before = try await counters(sql).total
        _ = try await run(sql, bindings)
        let after = try await counters(sql)
        return after.total == before ? 0 : after.changes
    }

    private func counters(_ sql: String) async throws -> (total: Int, changes: Int) {
        let rows: [SQLiteRow]
        do {
            rows = try await connection.query("SELECT total_changes(), changes()", [])
        } catch {
            throw SQLiteErrors.map(error, sql: sql)
        }
        let values = rows.first?.columns.map { $0.data.integer ?? 0 } ?? []
        guard values.count == 2 else { return (0, 0) }
        return (Int(values[0]), Int(values[1]))
    }

    private func run(_ sql: String, _ bindings: [SQLValue]) async throws -> [SQLRow] {
        let binds = try bindings.map { try SQLiteMapping.data($0, sql: sql) }
        do {
            let rows: [SQLiteRow] = try await connection.query(sql, binds)
            return rows.map { row in
                let columns = row.columns
                return SQLRow(columns: columns.map(\.name), values: columns.map { SQLiteMapping.value($0.data) })
            }
        } catch {
            throw SQLiteErrors.map(error, sql: sql)
        }
    }
}

enum SQLiteMapping {
    static func value(_ data: SQLiteData) -> SQLValue {
        switch data {
        case .integer(let number): return .int(Int(number))
        case .float(let number): return .double(number)
        case .text(let text): return .string(text)
        case .blob(let buffer): return .bytes(Array(buffer.readableBytesView))
        case .null: return .null
        }
    }

    /// Converts a binding. The sql module already turns date, uuid, decimal, bool and json into
    /// int and text for SQLite; this keeps a raw value working too, with the same rules.
    static func data(_ value: SQLValue, sql: String) throws -> SQLiteData {
        switch value {
        case .null: return .null
        case .int(let number): return .integer(SQLiteInt64(number))
        case .double(let number): return .float(number)
        case .string(let text): return .text(text)
        case .bytes(let bytes): return .blob(ByteBuffer(bytes: bytes))
        case .bool, .date, .uuid, .decimal, .json:
            let statement = SQLStatement(sql: "?", bindings: [value])
            guard let converted = (try? SQLDialect.sqlite.compile(statement))?.bindings.first else {
                throw DatabaseError(kind: .query, message: "Cannot bind value \(value) to SQLite", sql: sql)
            }
            switch converted {
            case .int(let number): return .integer(SQLiteInt64(number))
            case .string(let text): return .text(text)
            default: throw DatabaseError(kind: .query, message: "Cannot bind value \(value) to SQLite", sql: sql)
            }
        }
    }
}

enum SQLiteErrors {
    static func map(_ error: any Error, sql: String?) -> any Error {
        if error is DatabaseError || error is CancellationError { return error }
        guard let sqliteError = error as? SQLiteError else { return error }
        return DatabaseError(kind: isConstraint(sqliteError.reason) ? .constraint : .query, message: sqliteError.message, sql: sql)
    }

    static func isConstraint(_ reason: SQLiteError.Reason) -> Bool {
        switch reason {
        case .constraint, .constraintCheckFailed, .constraintCommitHookFailed, .constraintForeignKeyFailed,
             .constraintUserFunctionFailed, .constraintNotNullFailed, .constraintPrimaryKeyFailed,
             .constraintTriggerFailed, .constraintUniqueFailed, .constraintVirtualTableFailed,
             .constraintUniqueRowIDFailed, .constraintUpdateTriggerDeletedRow, .constraintStrictDataTypeFailed:
            return true
        default:
            return false
        }
    }
}
