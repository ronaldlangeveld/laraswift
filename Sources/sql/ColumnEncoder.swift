import Foundation

final class ColumnStorage {
    var values: [String: SQLValue] = [:]
    var error: SQLError?
}

enum SQLEncoding {
    /// Converts one Encodable into one SQLValue. Structured values become JSON text.
    static func convert(_ value: any Encodable) throws -> SQLValue {
        switch value {
        case let v as Int: return .int(v)
        case let v as Int8: return .int(Int(v))
        case let v as Int16: return .int(Int(v))
        case let v as Int32: return .int(Int(v))
        case let v as Int64: return .int(Int(v))
        case let v as UInt: return try unsigned(v)
        case let v as UInt8: return .int(Int(v))
        case let v as UInt16: return .int(Int(v))
        case let v as UInt32: return .int(Int(v))
        case let v as UInt64: return try unsigned(v)
        case let v as Double: return .double(v)
        case let v as Float: return .double(Double(v))
        case let v as String: return .string(v)
        case let v as Bool: return .bool(v)
        case let v as Date: return .date(v)
        case let v as UUID: return .uuid(v)
        case let v as Decimal: return .decimal(v)
        case let v as Data: return .bytes(Array(v))
        case let v as URL: return .string(v.absoluteString)
        default:
            let capture = ValueEncoder()
            try value.encode(to: capture)
            if let single = capture.single, !capture.structured { return single }
            return try json(value)
        }
    }

    private static func unsigned<T: BinaryInteger>(_ value: T) throws -> SQLValue {
        guard let number = Int(exactly: value) else {
            throw SQLError.encoding("\(value) does not fit in Int")
        }
        return .int(number)
    }

    private static func json(_ value: any Encodable) throws -> SQLValue {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        do {
            return .json(String(decoding: try encoder.encode(AnyEncodable(value)), as: UTF8.self))
        } catch {
            throw SQLError.encoding("cannot encode as JSON: \(error)")
        }
    }
}

private struct AnyEncodable: Encodable {
    let value: any Encodable
    init(_ value: any Encodable) { self.value = value }
    func encode(to encoder: Encoder) throws { try value.encode(to: encoder) }
}

/// The encoder of a whole value: only a keyed container is valid.
struct ColumnEncoder: Encoder {
    let storage: ColumnStorage
    var codingPath: [CodingKey] { [] }
    var userInfo: [CodingUserInfoKey: Any] { [:] }

    func container<Key: CodingKey>(keyedBy type: Key.Type) -> KeyedEncodingContainer<Key> {
        KeyedEncodingContainer(ColumnKeyedContainer<Key>(storage: storage))
    }

    func unkeyedContainer() -> UnkeyedEncodingContainer {
        storage.error = SQLError.encoding("the value must encode as a keyed container")
        return DiscardUnkeyed()
    }

    func singleValueContainer() -> SingleValueEncodingContainer {
        storage.error = SQLError.encoding("the value must encode as a keyed container")
        return ValueEncoder().singleValueContainer()
    }
}

struct ColumnKeyedContainer<Key: CodingKey>: KeyedEncodingContainerProtocol {
    let storage: ColumnStorage
    var codingPath: [CodingKey] { [] }

    private func set(_ key: Key, _ value: SQLValue) {
        storage.values[SQLKeyCase.snake(key.stringValue)] = value
    }

    private func set(_ key: Key, converting value: any Encodable) throws {
        set(key, try SQLEncoding.convert(value))
    }

    private func setOptional<V: Encodable>(_ key: Key, _ value: V?) throws {
        if let value { try set(key, converting: value) } else { set(key, .null) }
    }

    mutating func encodeNil(forKey key: Key) throws { set(key, .null) }

    mutating func encode(_ value: Bool, forKey key: Key) throws { set(key, .bool(value)) }
    mutating func encode(_ value: String, forKey key: Key) throws { set(key, .string(value)) }
    mutating func encode(_ value: Double, forKey key: Key) throws { set(key, .double(value)) }
    mutating func encode(_ value: Float, forKey key: Key) throws { set(key, .double(Double(value))) }
    mutating func encode(_ value: Int, forKey key: Key) throws { try set(key, converting: value) }
    mutating func encode(_ value: Int8, forKey key: Key) throws { try set(key, converting: value) }
    mutating func encode(_ value: Int16, forKey key: Key) throws { try set(key, converting: value) }
    mutating func encode(_ value: Int32, forKey key: Key) throws { try set(key, converting: value) }
    mutating func encode(_ value: Int64, forKey key: Key) throws { try set(key, converting: value) }
    mutating func encode(_ value: UInt, forKey key: Key) throws { try set(key, converting: value) }
    mutating func encode(_ value: UInt8, forKey key: Key) throws { try set(key, converting: value) }
    mutating func encode(_ value: UInt16, forKey key: Key) throws { try set(key, converting: value) }
    mutating func encode(_ value: UInt32, forKey key: Key) throws { try set(key, converting: value) }
    mutating func encode(_ value: UInt64, forKey key: Key) throws { try set(key, converting: value) }
    mutating func encode<T: Encodable>(_ value: T, forKey key: Key) throws { try set(key, converting: value) }

    // A nil optional keeps its column as .null: every overload is implemented here.
    mutating func encodeIfPresent(_ value: Bool?, forKey key: Key) throws { try setOptional(key, value) }
    mutating func encodeIfPresent(_ value: String?, forKey key: Key) throws { try setOptional(key, value) }
    mutating func encodeIfPresent(_ value: Double?, forKey key: Key) throws { try setOptional(key, value) }
    mutating func encodeIfPresent(_ value: Float?, forKey key: Key) throws { try setOptional(key, value) }
    mutating func encodeIfPresent(_ value: Int?, forKey key: Key) throws { try setOptional(key, value) }
    mutating func encodeIfPresent(_ value: Int8?, forKey key: Key) throws { try setOptional(key, value) }
    mutating func encodeIfPresent(_ value: Int16?, forKey key: Key) throws { try setOptional(key, value) }
    mutating func encodeIfPresent(_ value: Int32?, forKey key: Key) throws { try setOptional(key, value) }
    mutating func encodeIfPresent(_ value: Int64?, forKey key: Key) throws { try setOptional(key, value) }
    mutating func encodeIfPresent(_ value: UInt?, forKey key: Key) throws { try setOptional(key, value) }
    mutating func encodeIfPresent(_ value: UInt8?, forKey key: Key) throws { try setOptional(key, value) }
    mutating func encodeIfPresent(_ value: UInt16?, forKey key: Key) throws { try setOptional(key, value) }
    mutating func encodeIfPresent(_ value: UInt32?, forKey key: Key) throws { try setOptional(key, value) }
    mutating func encodeIfPresent(_ value: UInt64?, forKey key: Key) throws { try setOptional(key, value) }
    mutating func encodeIfPresent<T: Encodable>(_ value: T?, forKey key: Key) throws { try setOptional(key, value) }

    mutating func nestedContainer<NestedKey: CodingKey>(keyedBy keyType: NestedKey.Type, forKey key: Key) -> KeyedEncodingContainer<NestedKey> {
        storage.error = SQLError.encoding("nested containers are not supported (property '\(key.stringValue)')")
        return KeyedEncodingContainer(DiscardKeyed<NestedKey>())
    }

    mutating func nestedUnkeyedContainer(forKey key: Key) -> UnkeyedEncodingContainer {
        storage.error = SQLError.encoding("nested containers are not supported (property '\(key.stringValue)')")
        return DiscardUnkeyed()
    }

    mutating func superEncoder() -> Encoder { ColumnEncoder(storage: storage) }
    mutating func superEncoder(forKey key: Key) -> Encoder { ColumnEncoder(storage: storage) }
}

/// Captures what a value encodes: a single value or a structure.
final class ValueEncoder: Encoder {
    var single: SQLValue?
    var structured = false
    var failure: Error?
    var codingPath: [CodingKey] { [] }
    var userInfo: [CodingUserInfoKey: Any] { [:] }

    func container<Key: CodingKey>(keyedBy type: Key.Type) -> KeyedEncodingContainer<Key> {
        structured = true
        return KeyedEncodingContainer(DiscardKeyed<Key>())
    }

    func unkeyedContainer() -> UnkeyedEncodingContainer {
        structured = true
        return DiscardUnkeyed()
    }

    func singleValueContainer() -> SingleValueEncodingContainer {
        CaptureSingle(sink: self)
    }
}

struct CaptureSingle: SingleValueEncodingContainer {
    let sink: ValueEncoder
    var codingPath: [CodingKey] { [] }

    mutating func encodeNil() throws { sink.single = .null }
    mutating func encode(_ value: Bool) throws { sink.single = .bool(value) }
    mutating func encode(_ value: String) throws { sink.single = .string(value) }
    mutating func encode(_ value: Double) throws { sink.single = .double(value) }
    mutating func encode(_ value: Float) throws { sink.single = .double(Double(value)) }
    mutating func encode(_ value: Int) throws { sink.single = try SQLEncoding.convert(value) }
    mutating func encode(_ value: Int8) throws { sink.single = try SQLEncoding.convert(value) }
    mutating func encode(_ value: Int16) throws { sink.single = try SQLEncoding.convert(value) }
    mutating func encode(_ value: Int32) throws { sink.single = try SQLEncoding.convert(value) }
    mutating func encode(_ value: Int64) throws { sink.single = try SQLEncoding.convert(value) }
    mutating func encode(_ value: UInt) throws { sink.single = try SQLEncoding.convert(value) }
    mutating func encode(_ value: UInt8) throws { sink.single = try SQLEncoding.convert(value) }
    mutating func encode(_ value: UInt16) throws { sink.single = try SQLEncoding.convert(value) }
    mutating func encode(_ value: UInt32) throws { sink.single = try SQLEncoding.convert(value) }
    mutating func encode(_ value: UInt64) throws { sink.single = try SQLEncoding.convert(value) }
    mutating func encode<T: Encodable>(_ value: T) throws { sink.single = try SQLEncoding.convert(value) }
}

/// Containers that drop everything. They exist so that an encoder can answer a call that it does not support.
struct DiscardKeyed<Key: CodingKey>: KeyedEncodingContainerProtocol {
    var codingPath: [CodingKey] { [] }
    mutating func encodeNil(forKey key: Key) throws {}
    mutating func encode(_ value: Bool, forKey key: Key) throws {}
    mutating func encode(_ value: String, forKey key: Key) throws {}
    mutating func encode(_ value: Double, forKey key: Key) throws {}
    mutating func encode(_ value: Float, forKey key: Key) throws {}
    mutating func encode(_ value: Int, forKey key: Key) throws {}
    mutating func encode(_ value: Int8, forKey key: Key) throws {}
    mutating func encode(_ value: Int16, forKey key: Key) throws {}
    mutating func encode(_ value: Int32, forKey key: Key) throws {}
    mutating func encode(_ value: Int64, forKey key: Key) throws {}
    mutating func encode(_ value: UInt, forKey key: Key) throws {}
    mutating func encode(_ value: UInt8, forKey key: Key) throws {}
    mutating func encode(_ value: UInt16, forKey key: Key) throws {}
    mutating func encode(_ value: UInt32, forKey key: Key) throws {}
    mutating func encode(_ value: UInt64, forKey key: Key) throws {}
    mutating func encode<T: Encodable>(_ value: T, forKey key: Key) throws {}
    mutating func nestedContainer<NestedKey: CodingKey>(keyedBy keyType: NestedKey.Type, forKey key: Key) -> KeyedEncodingContainer<NestedKey> {
        KeyedEncodingContainer(DiscardKeyed<NestedKey>())
    }
    mutating func nestedUnkeyedContainer(forKey key: Key) -> UnkeyedEncodingContainer { DiscardUnkeyed() }
    mutating func superEncoder() -> Encoder { ValueEncoder() }
    mutating func superEncoder(forKey key: Key) -> Encoder { ValueEncoder() }
}

struct DiscardUnkeyed: UnkeyedEncodingContainer {
    var codingPath: [CodingKey] { [] }
    var count: Int { 0 }
    mutating func encodeNil() throws {}
    mutating func encode(_ value: Bool) throws {}
    mutating func encode(_ value: String) throws {}
    mutating func encode(_ value: Double) throws {}
    mutating func encode(_ value: Float) throws {}
    mutating func encode(_ value: Int) throws {}
    mutating func encode(_ value: Int8) throws {}
    mutating func encode(_ value: Int16) throws {}
    mutating func encode(_ value: Int32) throws {}
    mutating func encode(_ value: Int64) throws {}
    mutating func encode(_ value: UInt) throws {}
    mutating func encode(_ value: UInt8) throws {}
    mutating func encode(_ value: UInt16) throws {}
    mutating func encode(_ value: UInt32) throws {}
    mutating func encode(_ value: UInt64) throws {}
    mutating func encode<T: Encodable>(_ value: T) throws {}
    mutating func nestedContainer<NestedKey: CodingKey>(keyedBy keyType: NestedKey.Type) -> KeyedEncodingContainer<NestedKey> {
        KeyedEncodingContainer(DiscardKeyed<NestedKey>())
    }
    mutating func nestedUnkeyedContainer() -> UnkeyedEncodingContainer { DiscardUnkeyed() }
    mutating func superEncoder() -> Encoder { ValueEncoder() }
}
