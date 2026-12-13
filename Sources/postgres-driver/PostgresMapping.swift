import Foundation
import LaraswiftDatabase
import LaraswiftSql
import Logging
import PostgresNIO

/// The connection that a body gets. It is valid only while the body runs.
struct PostgresDatabaseConnection: DatabaseConnection {
    let connection: PostgresConnection
    let logger: Logger

    func query(_ sql: String, _ bindings: [SQLValue]) async throws -> [SQLRow] {
        let result = try await run(sql, bindings)
        return try result.rows.map { try PostgresMapping.row($0, sql: sql) }
    }

    func execute(_ sql: String, _ bindings: [SQLValue]) async throws -> Int {
        try await run(sql, bindings).metadata.rows ?? 0
    }

    private func run(_ sql: String, _ bindings: [SQLValue]) async throws -> PostgresQueryResult {
        let query = PostgresQuery(unsafeSQL: sql, binds: try PostgresMapping.bindings(bindings))
        do {
            // The EventLoopFuture form gives the command tag (the changed row count) with the rows.
            let future: EventLoopFuture<PostgresQueryResult> = connection.query(query, logger: logger)
            return try await future.get()
        } catch {
            throw PostgresErrors.map(error, sql: sql)
        }
    }
}

/// A jsonb parameter from JSON text. The binary jsonb format is a version byte (1) and the text.
struct JSONBText: PostgresNonThrowingEncodable {
    static var psqlType: PostgresDataType { .jsonb }
    static var psqlFormat: PostgresFormat { .binary }

    let text: String

    func encode<JSONEncoder: PostgresJSONEncoder>(
        into byteBuffer: inout ByteBuffer,
        context: PostgresEncodingContext<JSONEncoder>
    ) {
        byteBuffer.writeInteger(UInt8(1))
        byteBuffer.writeString(text)
    }
}

enum PostgresMapping {
    /// int as int8, double as float8, string as text, bool, date as timestamptz, uuid,
    /// decimal as numeric, bytes as bytea, json as jsonb and null as NULL.
    static func bindings(_ values: [SQLValue]) throws -> PostgresBindings {
        var bindings = PostgresBindings(capacity: values.count)
        for value in values {
            switch value {
            case .null: bindings.appendNull()
            case .int(let number): bindings.append(Int64(number))
            case .double(let number): bindings.append(number)
            case .string(let text): bindings.append(text)
            case .bool(let flag): bindings.append(flag)
            case .date(let date): bindings.append(date)
            case .uuid(let uuid): bindings.append(uuid)
            case .decimal(let decimal): try bindings.append(decimal)
            case .bytes(let bytes): bindings.append(ByteBuffer(bytes: bytes))
            case .json(let text): bindings.append(JSONBText(text: text))
            }
        }
        return bindings
    }

    static func row(_ row: PostgresRow, sql: String) throws -> SQLRow {
        var columns: [String] = []
        var values: [SQLValue] = []
        for cell in row {
            columns.append(cell.columnName)
            values.append(try value(cell, sql: sql))
        }
        return SQLRow(columns: columns, values: values)
    }

    /// int2/int4/int8 as .int, float4/float8 as .double, numeric as .decimal, text/varchar/bpchar/name as .string,
    /// bool, timestamp/timestamptz/date as .date, uuid, bytea as .bytes, json/jsonb as .json and any other type as .string.
    static func value(_ cell: PostgresCell, sql: String) throws -> SQLValue {
        guard cell.bytes != nil else { return .null }
        do {
            switch cell.dataType {
            case .int2, .int4, .int8: return .int(try cell.decode(Int.self))
            case .oid: return .int(try oidValue(cell))
            case .float4, .float8: return .double(try cell.decode(Double.self))
            case .numeric: return .decimal(try cell.decode(Decimal.self))
            case .text, .varchar, .bpchar, .name, .char: return .string(try cell.decode(String.self))
            case .bool: return .bool(try cell.decode(Bool.self))
            case .timestamp, .timestamptz, .date: return .date(try cell.decode(Date.self))
            case .uuid: return .uuid(try cell.decode(UUID.self))
            case .bytea: return .bytes(Array(try cell.decode(ByteBuffer.self).readableBytesView))
            case .json, .jsonb: return .json(try cell.decode(String.self))
            default: return .string(fallbackText(cell))
            }
        } catch {
            throw DatabaseError(
                kind: .query,
                message: "Cannot read column \"\(cell.columnName)\" of type \(cell.dataType): \(error)",
                sql: sql
            )
        }
    }

    private static func oidValue(_ cell: PostgresCell) throws -> Int {
        guard var buffer = cell.bytes else { return 0 }
        switch cell.format {
        case .binary:
            guard buffer.readableBytes == 4, let number = buffer.readInteger(as: UInt32.self) else {
                throw PostgresDecodingError.Code.failure
            }
            return Int(number)
        case .text:
            guard let text = buffer.readString(length: buffer.readableBytes), let number = Int(text) else {
                throw PostgresDecodingError.Code.failure
            }
            return number
        }
    }

    /// Any other type: its text, or the bytes as \x hex when the server sent a binary value that is not text.
    private static func fallbackText(_ cell: PostgresCell) -> String {
        guard var buffer = cell.bytes else { return "" }
        let bytes = buffer.readBytes(length: buffer.readableBytes) ?? []
        if !bytes.contains(0), let text = String(bytes: bytes, encoding: .utf8) {
            return text
        }
        return "\\x" + bytes.map { String(format: "%02x", $0) }.joined()
    }
}

enum PostgresErrors {
    /// Maps a PostgresNIO error. Errors that are not from PostgresNIO pass through.
    static func map(_ error: any Error, sql: String?) -> any Error {
        if error is DatabaseError || error is CancellationError { return error }
        guard let error = error as? PSQLError else { return error }
        if error.code == .queryCancelled, Task.isCancelled { return CancellationError() }
        return DatabaseError(kind: kind(of: error), message: message(of: error), sql: sql)
    }

    static func kind(of error: PSQLError) -> DatabaseErrorKind {
        switch error.code {
        case .server:
            let state = error.serverInfo?[.sqlState] ?? ""
            if state.hasPrefix("23") { return .constraint }
            // Connection level: 08 connection exception, 28 invalid authorization, 3D000 no such database,
            // 53300 too many connections, 57P01 to 57P03 server shutdown.
            if state.hasPrefix("08") || state.hasPrefix("28") || state == "3D000" || state == "53300"
                || ["57P01", "57P02", "57P03"].contains(state) {
                return .connection
            }
            return .query
        case .sslUnsupported, .failedToAddSSLHandler, .receivedUnencryptedDataAfterSSLRequest,
             .unsupportedAuthMechanism, .authMechanismRequiresPassword, .saslError,
             .clientClosedConnection, .serverClosedConnection, .connectionError, .uncleanShutdown, .poolClosed:
            return .connection
        default:
            return .query
        }
    }

    static func message(of error: PSQLError) -> String {
        if error.code == .server, let message = error.serverInfo?[.message] {
            return message
        }
        if let underlying = error.underlying {
            return "\(error.code): \(underlying)"
        }
        return "\(error.code)"
    }
}
