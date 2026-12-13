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
        let (sql, count) = replacePlaceholders(in: statement.sql)
        guard count == statement.bindings.count else {
            throw SQLError.bindingCount(expected: count, actual: statement.bindings.count)
        }
        switch self {
        case .postgres:
            return SQLStatement(sql: sql, bindings: statement.bindings)
        case .sqlite:
            return SQLStatement(sql: sql, bindings: statement.bindings.map(Self.sqliteValue))
        }
    }

    /// Replaces each ? that is real SQL. A ? is not real inside a quoted string or name, a
    /// -- or /* */ comment, and (postgres) a $tag$ string or an E'' string with backslash escapes.
    private func replacePlaceholders(in sql: String) -> (sql: String, count: Int) {
        let bytes = Array(sql.utf8)
        let isPostgres = self == .postgres
        var output: [UInt8] = []
        output.reserveCapacity(bytes.count + 8)
        var count = 0
        var index = 0

        func isWord(_ byte: UInt8) -> Bool {
            (byte >= 48 && byte <= 57) || (byte >= 65 && byte <= 90) || (byte >= 97 && byte <= 122) || byte == 95 || byte >= 128
        }

        /// Copies a quoted run. The quote at `index` opens it. A doubled quote closes and opens again.
        func copyQuoted(_ quote: UInt8, backslash: Bool) {
            output.append(bytes[index])
            index += 1
            while index < bytes.count {
                let byte = bytes[index]
                output.append(byte)
                index += 1
                if backslash, byte == UInt8(ascii: "\\"), index < bytes.count {
                    output.append(bytes[index])
                    index += 1
                } else if byte == quote {
                    return
                }
            }
        }

        /// The length of a dollar-quote tag such as $$ or $tag$ that starts at `index`, or nil.
        func dollarTagLength() -> Int? {
            guard index + 1 < bytes.count else { return nil }
            var end = index + 1
            if bytes[end] >= 48 && bytes[end] <= 57 { return nil }
            while end < bytes.count, isWord(bytes[end]), bytes[end] != UInt8(ascii: "$") { end += 1 }
            guard end < bytes.count, bytes[end] == UInt8(ascii: "$") else { return nil }
            return end - index + 1
        }

        while index < bytes.count {
            let byte = bytes[index]
            let next: UInt8? = index + 1 < bytes.count ? bytes[index + 1] : nil
            switch byte {
            case UInt8(ascii: "'"):
                let previous: UInt8? = index > 0 ? bytes[index - 1] : nil
                let beforePrevious: UInt8? = index > 1 ? bytes[index - 2] : nil
                let escapeString = isPostgres && (previous == UInt8(ascii: "E") || previous == UInt8(ascii: "e"))
                    && !(beforePrevious.map(isWord) ?? false)
                copyQuoted(byte, backslash: escapeString)
            case UInt8(ascii: "\""):
                copyQuoted(byte, backslash: false)
            case UInt8(ascii: "-") where next == UInt8(ascii: "-"):
                while index < bytes.count, bytes[index] != UInt8(ascii: "\n") {
                    output.append(bytes[index])
                    index += 1
                }
            case UInt8(ascii: "/") where next == UInt8(ascii: "*"):
                // Postgres comments nest, SQLite comments do not.
                var depth = 0
                while index < bytes.count {
                    if bytes[index] == UInt8(ascii: "/"), index + 1 < bytes.count, bytes[index + 1] == UInt8(ascii: "*") {
                        depth += 1
                        output.append(contentsOf: [bytes[index], bytes[index + 1]])
                        index += 2
                    } else if bytes[index] == UInt8(ascii: "*"), index + 1 < bytes.count, bytes[index + 1] == UInt8(ascii: "/") {
                        depth -= 1
                        output.append(contentsOf: [bytes[index], bytes[index + 1]])
                        index += 2
                        if depth == 0 || !isPostgres { break }
                    } else {
                        output.append(bytes[index])
                        index += 1
                    }
                }
            case UInt8(ascii: "$") where isPostgres:
                let previousIsWord = index > 0 && isWord(bytes[index - 1])
                if !previousIsWord, let length = dollarTagLength() {
                    let tag = Array(bytes[index..<index + length])
                    output.append(contentsOf: tag)
                    index += length
                    while index < bytes.count {
                        if bytes[index] == UInt8(ascii: "$"), index + length <= bytes.count, Array(bytes[index..<index + length]) == tag {
                            output.append(contentsOf: tag)
                            index += length
                            break
                        }
                        output.append(bytes[index])
                        index += 1
                    }
                } else {
                    output.append(byte)
                    index += 1
                }
            case UInt8(ascii: "?"):
                count += 1
                output.append(contentsOf: placeholder(count).utf8)
                index += 1
            default:
                output.append(byte)
                index += 1
            }
        }
        return (String(decoding: output, as: UTF8.self), count)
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
