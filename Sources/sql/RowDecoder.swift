import Foundation

/// Coercions from SQLValue to Swift values. Errors are SQLError.decoding.
enum SQLCoerce {
    static func column(of error: DecodingError) -> String {
        switch error {
        case .typeMismatch(_, let context), .valueNotFound(_, let context),
             .keyNotFound(_, let context), .dataCorrupted(let context):
            return context.codingPath.last?.stringValue ?? ""
        @unknown default:
            return ""
        }
    }

    static func kind(_ value: SQLValue) -> String {
        switch value {
        case .null: return "null"
        case .int: return "int"
        case .double: return "double"
        case .string: return "string"
        case .bool: return "bool"
        case .date: return "date"
        case .uuid: return "uuid"
        case .decimal: return "decimal"
        case .bytes: return "bytes"
        case .json: return "json"
        }
    }

    static func fail(_ column: String, _ expected: String, _ value: SQLValue) -> SQLError {
        .decoding(column: column, message: "expected \(expected), found \(kind(value))")
    }

    static func int<T: FixedWidthInteger>(_ value: SQLValue, _ column: String, as type: T.Type) throws -> T {
        guard case .int(let number) = value else { throw fail(column, "\(T.self)", value) }
        guard let converted = T(exactly: number) else {
            throw SQLError.decoding(column: column, message: "\(number) does not fit in \(T.self)")
        }
        return converted
    }

    static func double(_ value: SQLValue, _ column: String) throws -> Double {
        switch value {
        case .double(let number): return number
        case .int(let number): return Double(number)
        case .decimal(let number): return (number as NSDecimalNumber).doubleValue
        default: throw fail(column, "double", value)
        }
    }

    static func bool(_ value: SQLValue, _ column: String) throws -> Bool {
        switch value {
        case .bool(let flag): return flag
        case .int(0): return false
        case .int(1): return true
        default: throw fail(column, "bool or int 0/1", value)
        }
    }

    static func string(_ value: SQLValue, _ column: String) throws -> String {
        switch value {
        case .string(let text), .json(let text): return text
        default: throw fail(column, "string", value)
        }
    }

    static func date(_ value: SQLValue, _ column: String) throws -> Date {
        switch value {
        case .date(let date): return date
        case .int(let seconds): return Date(timeIntervalSince1970: Double(seconds))
        case .double(let seconds): return Date(timeIntervalSince1970: seconds)
        case .string(let text):
            guard let date = SQLDateText.parse(text) else {
                throw SQLError.decoding(column: column, message: "invalid date text '\(text)'")
            }
            return date
        default: throw fail(column, "date", value)
        }
    }

    static func uuid(_ value: SQLValue, _ column: String) throws -> UUID {
        switch value {
        case .uuid(let uuid): return uuid
        case .string(let text):
            guard let uuid = UUID(uuidString: text) else {
                throw SQLError.decoding(column: column, message: "invalid uuid text '\(text)'")
            }
            return uuid
        default: throw fail(column, "uuid", value)
        }
    }

    static func decimal(_ value: SQLValue, _ column: String) throws -> Decimal {
        switch value {
        case .decimal(let decimal): return decimal
        case .int(let number): return Decimal(number)
        case .double(let number): return try parseDecimal("\(number)", column)
        case .string(let text): return try parseDecimal(text, column)
        default: throw fail(column, "decimal", value)
        }
    }

    private static func parseDecimal(_ text: String, _ column: String) throws -> Decimal {
        let allowed = Set("+-0123456789.eE")
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed.allSatisfy({ allowed.contains($0) }),
              let decimal = Decimal(string: trimmed, locale: Locale(identifier: "en_US_POSIX"))
        else {
            throw SQLError.decoding(column: column, message: "invalid decimal text '\(text)'")
        }
        return decimal
    }

    static func bytes(_ value: SQLValue, _ column: String) throws -> [UInt8] {
        guard case .bytes(let bytes) = value else { throw fail(column, "bytes", value) }
        return bytes
    }

    /// Decodes any Decodable from one value.
    static func decode<T: Decodable>(_ type: T.Type, from value: SQLValue, column: String) throws -> T {
        if type == Date.self { return try date(value, column) as! T }
        if type == UUID.self { return try uuid(value, column) as! T }
        if type == Decimal.self { return try decimal(value, column) as! T }
        if type == Data.self { return Data(try bytes(value, column)) as! T }
        if type == URL.self {
            let text = try string(value, column)
            guard let url = URL(string: text) else {
                throw SQLError.decoding(column: column, message: "invalid url text '\(text)'")
            }
            return url as! T
        }
        switch value {
        case .null:
            throw SQLError.decoding(column: column, message: "value is null")
        case .json(let text):
            return try json(type, text, column)
        case .string(let text):
            do {
                return try T(from: ValueDecoder(value: value, column: column))
            } catch {
                // Only text that looks like a JSON object or array is read as JSON.
                guard let first = text.first(where: { !$0.isWhitespace }), first == "{" || first == "[" else {
                    throw wrap(error, column)
                }
                return try json(type, text, column)
            }
        default:
            do {
                return try T(from: ValueDecoder(value: value, column: column))
            } catch {
                throw wrap(error, column)
            }
        }
    }

    /// Turns any decoding failure into SQLError.decoding that names the column.
    private static func wrap(_ error: any Error, _ column: String) -> SQLError {
        if let error = error as? SQLError { return error }
        if let error = error as? DecodingError {
            let context: DecodingError.Context
            switch error {
            case .typeMismatch(_, let found), .valueNotFound(_, let found), .keyNotFound(_, let found), .dataCorrupted(let found):
                context = found
            @unknown default:
                return .decoding(column: column, message: "\(error)")
            }
            return .decoding(column: column, message: context.debugDescription)
        }
        return .decoding(column: column, message: "\(error)")
    }

    private static func json<T: Decodable>(_ type: T.Type, _ text: String, _ column: String) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: Data(text.utf8))
        } catch {
            throw SQLError.decoding(column: column, message: "invalid JSON for \(T.self): \(error)")
        }
    }
}

/// Decodes a whole row: a keyed container over the columns.
struct RowDecoder: Decoder {
    let row: SQLRow
    var codingPath: [CodingKey] { [] }
    var userInfo: [CodingUserInfoKey: Any] { [:] }

    func container<Key: CodingKey>(keyedBy type: Key.Type) throws -> KeyedDecodingContainer<Key> {
        KeyedDecodingContainer(RowKeyedContainer<Key>(row: row))
    }

    func unkeyedContainer() throws -> UnkeyedDecodingContainer {
        throw SQLError.decoding(column: "", message: "a row decodes as a keyed container")
    }

    func singleValueContainer() throws -> SingleValueDecodingContainer {
        throw SQLError.decoding(column: "", message: "a row decodes as a keyed container")
    }
}

struct RowKeyedContainer<Key: CodingKey>: KeyedDecodingContainerProtocol {
    let row: SQLRow
    var codingPath: [CodingKey] { [] }

    var allKeys: [Key] {
        row.columns.compactMap { Key(stringValue: $0) ?? Key(stringValue: SQLKeyCase.camel($0)) }
    }

    /// The column name and value for a key: exact name first, then snake_case.
    private func lookup(_ key: Key) -> (name: String, value: SQLValue?) {
        if let value = row.value(key.stringValue) { return (key.stringValue, value) }
        let snake = SQLKeyCase.snake(key.stringValue)
        return (snake, row.value(snake))
    }

    private func required(_ key: Key) throws -> (name: String, value: SQLValue) {
        let found = lookup(key)
        guard let value = found.value else {
            throw SQLError.decoding(column: found.name, message: "column is missing")
        }
        if value == .null {
            throw SQLError.decoding(column: found.name, message: "value is null")
        }
        return (found.name, value)
    }

    func contains(_ key: Key) -> Bool { lookup(key).value != nil }

    func decodeNil(forKey key: Key) throws -> Bool {
        let value = lookup(key).value
        return value == nil || value == .null
    }

    func decode(_ type: Bool.Type, forKey key: Key) throws -> Bool {
        let (name, value) = try required(key)
        return try SQLCoerce.bool(value, name)
    }

    func decode(_ type: String.Type, forKey key: Key) throws -> String {
        let (name, value) = try required(key)
        return try SQLCoerce.string(value, name)
    }

    func decode(_ type: Double.Type, forKey key: Key) throws -> Double {
        let (name, value) = try required(key)
        return try SQLCoerce.double(value, name)
    }

    func decode(_ type: Float.Type, forKey key: Key) throws -> Float {
        let (name, value) = try required(key)
        return Float(try SQLCoerce.double(value, name))
    }

    func decode(_ type: Int.Type, forKey key: Key) throws -> Int { try integer(key) }
    func decode(_ type: Int8.Type, forKey key: Key) throws -> Int8 { try integer(key) }
    func decode(_ type: Int16.Type, forKey key: Key) throws -> Int16 { try integer(key) }
    func decode(_ type: Int32.Type, forKey key: Key) throws -> Int32 { try integer(key) }
    func decode(_ type: Int64.Type, forKey key: Key) throws -> Int64 { try integer(key) }
    func decode(_ type: UInt.Type, forKey key: Key) throws -> UInt { try integer(key) }
    func decode(_ type: UInt8.Type, forKey key: Key) throws -> UInt8 { try integer(key) }
    func decode(_ type: UInt16.Type, forKey key: Key) throws -> UInt16 { try integer(key) }
    func decode(_ type: UInt32.Type, forKey key: Key) throws -> UInt32 { try integer(key) }
    func decode(_ type: UInt64.Type, forKey key: Key) throws -> UInt64 { try integer(key) }

    private func integer<T: FixedWidthInteger>(_ key: Key) throws -> T {
        let (name, value) = try required(key)
        return try SQLCoerce.int(value, name, as: T.self)
    }

    func decode<T: Decodable>(_ type: T.Type, forKey key: Key) throws -> T {
        let (name, value) = try required(key)
        return try SQLCoerce.decode(type, from: value, column: name)
    }

    func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type, forKey key: Key) throws -> KeyedDecodingContainer<NestedKey> {
        throw SQLError.decoding(column: key.stringValue, message: "nested containers are not supported")
    }

    func nestedUnkeyedContainer(forKey key: Key) throws -> UnkeyedDecodingContainer {
        throw SQLError.decoding(column: key.stringValue, message: "nested containers are not supported")
    }

    func superDecoder() throws -> Decoder { RowDecoder(row: row) }
    func superDecoder(forKey key: Key) throws -> Decoder { RowDecoder(row: row) }
}

/// Decodes one value: used for single-value types such as enums with a raw value.
struct ValueDecoder: Decoder {
    let value: SQLValue
    let column: String
    var codingPath: [CodingKey] { [] }
    var userInfo: [CodingUserInfoKey: Any] { [:] }

    func container<Key: CodingKey>(keyedBy type: Key.Type) throws -> KeyedDecodingContainer<Key> {
        throw SQLError.decoding(column: column, message: "a single value does not decode as a keyed container")
    }

    func unkeyedContainer() throws -> UnkeyedDecodingContainer {
        throw SQLError.decoding(column: column, message: "a single value does not decode as an unkeyed container")
    }

    func singleValueContainer() throws -> SingleValueDecodingContainer {
        ValueContainer(value: value, column: column)
    }
}

struct ValueContainer: SingleValueDecodingContainer {
    let value: SQLValue
    let column: String
    var codingPath: [CodingKey] { [] }

    func decodeNil() -> Bool { value == .null }
    func decode(_ type: Bool.Type) throws -> Bool { try SQLCoerce.bool(value, column) }
    func decode(_ type: String.Type) throws -> String { try SQLCoerce.string(value, column) }
    func decode(_ type: Double.Type) throws -> Double { try SQLCoerce.double(value, column) }
    func decode(_ type: Float.Type) throws -> Float { Float(try SQLCoerce.double(value, column)) }
    func decode(_ type: Int.Type) throws -> Int { try SQLCoerce.int(value, column, as: Int.self) }
    func decode(_ type: Int8.Type) throws -> Int8 { try SQLCoerce.int(value, column, as: Int8.self) }
    func decode(_ type: Int16.Type) throws -> Int16 { try SQLCoerce.int(value, column, as: Int16.self) }
    func decode(_ type: Int32.Type) throws -> Int32 { try SQLCoerce.int(value, column, as: Int32.self) }
    func decode(_ type: Int64.Type) throws -> Int64 { try SQLCoerce.int(value, column, as: Int64.self) }
    func decode(_ type: UInt.Type) throws -> UInt { try SQLCoerce.int(value, column, as: UInt.self) }
    func decode(_ type: UInt8.Type) throws -> UInt8 { try SQLCoerce.int(value, column, as: UInt8.self) }
    func decode(_ type: UInt16.Type) throws -> UInt16 { try SQLCoerce.int(value, column, as: UInt16.self) }
    func decode(_ type: UInt32.Type) throws -> UInt32 { try SQLCoerce.int(value, column, as: UInt32.self) }
    func decode(_ type: UInt64.Type) throws -> UInt64 { try SQLCoerce.int(value, column, as: UInt64.self) }

    func decode<T: Decodable>(_ type: T.Type) throws -> T {
        try SQLCoerce.decode(type, from: value, column: column)
    }
}
