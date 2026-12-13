import Foundation

/// Encodes an Encodable struct into column values.
public func encodeColumns<T: Encodable>(_ value: T) throws(SQLError) -> [String: SQLValue] {
    let storage = ColumnStorage()
    let encoder = ColumnEncoder(storage: storage)
    do {
        try value.encode(to: encoder)
    } catch let error as SQLError {
        throw error
    } catch {
        throw SQLError.encoding("\(error)")
    }
    if let error = storage.error {
        throw error
    }
    return storage.values
}

extension SQLValue: SQLConvertible {

    /// A SQLValue is its own binding.
    public var sqlValue: SQLValue {
        self
    }
}

extension Int: SQLConvertible {

    /// Int as a binding.
    public var sqlValue: SQLValue {
        .int(self)
    }
}

extension String: SQLConvertible {

    /// String as a binding.
    public var sqlValue: SQLValue {
        .string(self)
    }
}

extension Bool: SQLConvertible {

    /// Bool as a binding.
    public var sqlValue: SQLValue {
        .bool(self)
    }
}

extension Double: SQLConvertible {

    /// Double as a binding.
    public var sqlValue: SQLValue {
        .double(self)
    }
}

extension Date: SQLConvertible {

    /// Date as a binding.
    public var sqlValue: SQLValue {
        .date(self)
    }
}

extension UUID: SQLConvertible {

    /// UUID as a binding.
    public var sqlValue: SQLValue {
        .uuid(self)
    }
}

extension Decimal: SQLConvertible {

    /// Decimal as a binding.
    public var sqlValue: SQLValue {
        .decimal(self)
    }
}

extension SQLDialect {

    /// The placeholder for the binding at a 1-based index.
    public func placeholder(_ index: Int) -> String {
        switch self {
        case .postgres: return "$\(index)"
        case .sqlite: return "?"
        }
    }

    /// Quotes a table or column name.
    public func quote(_ identifier: String) -> String {
        let words = identifier.split(separator: " ", omittingEmptySubsequences: true)
        if words.count == 3, words[1].lowercased() == "as" {
            return quoteDotted(String(words[0])) + " AS " + Self.quotePart(String(words[2]))
        }
        return quoteDotted(identifier)
    }

    private func quoteDotted(_ name: String) -> String {
        name.split(separator: ".", omittingEmptySubsequences: false)
            .map { Self.quotePart(String($0)) }
            .joined(separator: ".")
    }

    private static func quotePart(_ part: String) -> String {
        if part == "*" { return "*" }
        return "\"" + part.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    /// Turns SQL with ? placeholders into the dialect form.
    public func compile(_ statement: SQLStatement) throws(SQLError) -> SQLStatement {
        var output: [UInt8] = []
        output.reserveCapacity(statement.sql.utf8.count + 8)
        var count = 0
        var quote: UInt8? = nil
        for byte in statement.sql.utf8 {
            if let open = quote {
                // A doubled quote closes and opens again at once, so no special case is needed.
                if byte == open { quote = nil }
                output.append(byte)
            } else if byte == UInt8(ascii: "'") || byte == UInt8(ascii: "\"") {
                quote = byte
                output.append(byte)
            } else if byte == UInt8(ascii: "?") {
                count += 1
                output.append(contentsOf: placeholder(count).utf8)
            } else {
                output.append(byte)
            }
        }
        guard count == statement.bindings.count else {
            throw SQLError.bindingCount(expected: count, actual: statement.bindings.count)
        }
        let sql = String(decoding: output, as: UTF8.self)
        switch self {
        case .postgres:
            return SQLStatement(sql: sql, bindings: statement.bindings)
        case .sqlite:
            return SQLStatement(sql: sql, bindings: statement.bindings.map(Self.sqliteValue))
        }
    }

    private static func sqliteValue(_ value: SQLValue) -> SQLValue {
        switch value {
        case .date(let date): return .string(SQLDateText.format(date))
        case .uuid(let uuid): return .string(uuid.uuidString.lowercased())
        case .decimal(let decimal): return .string(decimal.description)
        case .bool(let bool): return .int(bool ? 1 : 0)
        case .json(let text): return .string(text)
        case .null, .int, .double, .string, .bytes: return value
        }
    }

    /// The statement that starts a transaction.
    public var beginTransaction: String {
        switch self {
        case .postgres: return "BEGIN"
        case .sqlite: return "BEGIN IMMEDIATE"
        }
    }
}

/// One result row: column names and values in result order.
public struct SQLRow: Equatable, Sendable {
    private let names: [String]
    private let values: [SQLValue]

    /// A row (drivers make rows).
    public init(columns: [String], values: [SQLValue]) {
        self.names = columns
        self.values = values
    }

    /// The column names in result order.
    public var columns: [String] {
        names
    }

    /// The value of one column.
    public func value(_ column: String) -> SQLValue? {
        guard let index = names.firstIndex(of: column), index < values.count else { return nil }
        return values[index]
    }

    /// Decodes the row into a Decodable type.
    public func decode<T: Decodable>(_ type: T.Type) throws(SQLError) -> T {
        do {
            return try T(from: RowDecoder(row: self))
        } catch let error as SQLError {
            throw error
        } catch let error as DecodingError {
            throw SQLError.decoding(column: SQLCoerce.column(of: error), message: "\(error)")
        } catch {
            throw SQLError.decoding(column: "", message: "\(error)")
        }
    }
}
