import Foundation

/// Decodes T from a JSONValue. Strings change to numbers and Booleans when T asks for them,
/// because form and query input holds only strings.
func decodeJSONValue<T: Decodable>(_ type: T.Type, from value: JSONValue, codingPath: [any CodingKey]) throws -> T {
    if T.self == JSONValue.self {
        return value as! T
    }
    let unboxer = Unboxer(value: value, codingPath: codingPath)
    switch T.self {
    case is Bool.Type: return try unboxer.bool() as! T
    case is String.Type: return try unboxer.string() as! T
    case is Int.Type: return try unboxer.integer(Int.self) as! T
    case is Int8.Type: return try unboxer.integer(Int8.self) as! T
    case is Int16.Type: return try unboxer.integer(Int16.self) as! T
    case is Int32.Type: return try unboxer.integer(Int32.self) as! T
    case is Int64.Type: return try unboxer.integer(Int64.self) as! T
    case is UInt.Type: return try unboxer.integer(UInt.self) as! T
    case is UInt8.Type: return try unboxer.integer(UInt8.self) as! T
    case is UInt16.Type: return try unboxer.integer(UInt16.self) as! T
    case is UInt32.Type: return try unboxer.integer(UInt32.self) as! T
    case is UInt64.Type: return try unboxer.integer(UInt64.self) as! T
    case is Double.Type: return try unboxer.double() as! T
    case is Float.Type: return Float(try unboxer.double()) as! T
    default: return try T(from: JSONValueDecoder(value: value, codingPath: codingPath))
    }
}

/// Makes a short message for an HTTP 400 error from a decoding error.
func decodingErrorMessage(_ error: any Error) -> String {
    func field(_ path: [any CodingKey]) -> String {
        path.map { $0.intValue.map(String.init) ?? $0.stringValue }.joined(separator: ".")
    }
    switch error {
    case DecodingError.keyNotFound(let key, let context):
        return "The field '\(field(context.codingPath + [key]))' is missing."
    case DecodingError.valueNotFound(_, let context):
        return "The field '\(field(context.codingPath))' is missing."
    case DecodingError.typeMismatch(_, let context), DecodingError.dataCorrupted(let context):
        return "The field '\(field(context.codingPath))' has an invalid value."
    default:
        return "The input is not valid."
    }
}

/// Changes one JSONValue to a primitive value.
private struct Unboxer {
    let value: JSONValue
    let codingPath: [any CodingKey]

    func mismatch(_ type: Any.Type) -> DecodingError {
        if value == .null {
            return .valueNotFound(type, .init(codingPath: codingPath, debugDescription: "The value is null."))
        }
        return .typeMismatch(type, .init(codingPath: codingPath, debugDescription: "Cannot read \(type) from \(value)."))
    }

    func bool() throws -> Bool {
        switch value {
        case .bool(let bool): return bool
        case .int(0): return false
        case .int(1): return true
        case .string(let text):
            switch text.lowercased() {
            case "1", "true", "on", "yes": return true
            case "0", "false", "off", "no", "": return false
            default: throw mismatch(Bool.self)
            }
        default: throw mismatch(Bool.self)
        }
    }

    func string() throws -> String {
        switch value {
        case .string(let text): return text
        case .int, .double, .bool: return value.stringValue ?? ""
        default: throw mismatch(String.self)
        }
    }

    func integer<I: FixedWidthInteger>(_ type: I.Type) throws -> I {
        let result: I?
        switch value {
        case .int(let int): result = I(exactly: int)
        case .double(let double): result = I(exactly: double)
        case .string(let text): result = I(text.trimmingCharacters(in: .whitespaces))
        default: result = nil
        }
        guard let result else { throw mismatch(type) }
        return result
    }

    func double() throws -> Double {
        let result: Double?
        switch value {
        case .double(let double): result = double
        case .int(let int): result = Double(int)
        case .string(let text): result = Double(text.trimmingCharacters(in: .whitespaces))
        default: result = nil
        }
        guard let result else { throw mismatch(Double.self) }
        return result
    }
}

private struct IndexKey: CodingKey {
    let intValue: Int?
    let stringValue: String
    init(intValue: Int) {
        self.intValue = intValue
        self.stringValue = String(intValue)
    }
    init?(stringValue: String) {
        return nil
    }
}

/// A Decoder that reads a JSONValue.
private struct JSONValueDecoder: Decoder {
    let value: JSONValue
    let codingPath: [any CodingKey]
    var userInfo: [CodingUserInfoKey: Any] { [:] }

    func container<Key: CodingKey>(keyedBy type: Key.Type) throws -> KeyedDecodingContainer<Key> {
        guard case .object(let object) = value else {
            throw Unboxer(value: value, codingPath: codingPath).mismatch([String: JSONValue].self)
        }
        return KeyedDecodingContainer(KeyedContainer<Key>(object: object, codingPath: codingPath))
    }

    func unkeyedContainer() throws -> any UnkeyedDecodingContainer {
        guard case .array(let array) = value else {
            throw Unboxer(value: value, codingPath: codingPath).mismatch([JSONValue].self)
        }
        return UnkeyedContainer(array: array, codingPath: codingPath)
    }

    func singleValueContainer() throws -> any SingleValueDecodingContainer {
        SingleValueContainer(value: value, codingPath: codingPath)
    }
}

private struct KeyedContainer<Key: CodingKey>: KeyedDecodingContainerProtocol {
    let object: [String: JSONValue]
    let codingPath: [any CodingKey]

    var allKeys: [Key] { object.keys.compactMap { Key(stringValue: $0) } }

    func contains(_ key: Key) -> Bool { object[key.stringValue] != nil }

    /// An empty string counts as null, as with Laravel's ConvertEmptyStringsToNull.
    func decodeNil(forKey key: Key) throws -> Bool {
        switch object[key.stringValue] {
        case nil, .null?, .string("")?: return true
        default: return false
        }
    }

    func decode<T: Decodable>(_ type: T.Type, forKey key: Key) throws -> T {
        try value(type, key)
    }

    private func value<T: Decodable>(_ type: T.Type, _ key: Key) throws -> T {
        guard let value = object[key.stringValue] else {
            throw DecodingError.keyNotFound(key, .init(codingPath: codingPath, debugDescription: "The key is missing."))
        }
        return try decodeJSONValue(type, from: value, codingPath: codingPath + [key])
    }

    func decode(_ type: Bool.Type, forKey key: Key) throws -> Bool { try value(type, key) }
    func decode(_ type: String.Type, forKey key: Key) throws -> String { try value(type, key) }
    func decode(_ type: Double.Type, forKey key: Key) throws -> Double { try value(type, key) }
    func decode(_ type: Float.Type, forKey key: Key) throws -> Float { try value(type, key) }
    func decode(_ type: Int.Type, forKey key: Key) throws -> Int { try value(type, key) }
    func decode(_ type: Int8.Type, forKey key: Key) throws -> Int8 { try value(type, key) }
    func decode(_ type: Int16.Type, forKey key: Key) throws -> Int16 { try value(type, key) }
    func decode(_ type: Int32.Type, forKey key: Key) throws -> Int32 { try value(type, key) }
    func decode(_ type: Int64.Type, forKey key: Key) throws -> Int64 { try value(type, key) }
    func decode(_ type: UInt.Type, forKey key: Key) throws -> UInt { try value(type, key) }
    func decode(_ type: UInt8.Type, forKey key: Key) throws -> UInt8 { try value(type, key) }
    func decode(_ type: UInt16.Type, forKey key: Key) throws -> UInt16 { try value(type, key) }
    func decode(_ type: UInt32.Type, forKey key: Key) throws -> UInt32 { try value(type, key) }
    func decode(_ type: UInt64.Type, forKey key: Key) throws -> UInt64 { try value(type, key) }

    func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type, forKey key: Key) throws -> KeyedDecodingContainer<NestedKey> {
        try JSONValueDecoder(value: object[key.stringValue] ?? .null, codingPath: codingPath + [key]).container(keyedBy: type)
    }

    func nestedUnkeyedContainer(forKey key: Key) throws -> any UnkeyedDecodingContainer {
        try JSONValueDecoder(value: object[key.stringValue] ?? .null, codingPath: codingPath + [key]).unkeyedContainer()
    }

    func superDecoder() throws -> any Decoder {
        JSONValueDecoder(value: .object(object), codingPath: codingPath)
    }

    func superDecoder(forKey key: Key) throws -> any Decoder {
        JSONValueDecoder(value: object[key.stringValue] ?? .null, codingPath: codingPath + [key])
    }
}

private struct UnkeyedContainer: UnkeyedDecodingContainer {
    let array: [JSONValue]
    let codingPath: [any CodingKey]
    var currentIndex = 0

    init(array: [JSONValue], codingPath: [any CodingKey]) {
        self.array = array
        self.codingPath = codingPath
    }

    var count: Int? { array.count }
    var isAtEnd: Bool { currentIndex >= array.count }

    private var currentPath: [any CodingKey] { codingPath + [IndexKey(intValue: currentIndex)] }

    private func current(_ type: Any.Type) throws -> JSONValue {
        guard !isAtEnd else {
            throw DecodingError.valueNotFound(type, .init(codingPath: currentPath, debugDescription: "The array has no more values."))
        }
        return array[currentIndex]
    }

    mutating func decodeNil() throws -> Bool {
        guard !isAtEnd, array[currentIndex] == .null else { return false }
        currentIndex += 1
        return true
    }

    mutating func decode<T: Decodable>(_ type: T.Type) throws -> T {
        let result = try decodeJSONValue(type, from: try current(type), codingPath: currentPath)
        currentIndex += 1
        return result
    }

    mutating func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type) throws -> KeyedDecodingContainer<NestedKey> {
        let container = try JSONValueDecoder(value: try current([String: JSONValue].self), codingPath: currentPath).container(keyedBy: type)
        currentIndex += 1
        return container
    }

    mutating func nestedUnkeyedContainer() throws -> any UnkeyedDecodingContainer {
        let container = try JSONValueDecoder(value: try current([JSONValue].self), codingPath: currentPath).unkeyedContainer()
        currentIndex += 1
        return container
    }

    mutating func superDecoder() throws -> any Decoder {
        let decoder = JSONValueDecoder(value: try current(JSONValue.self), codingPath: currentPath)
        currentIndex += 1
        return decoder
    }
}

private struct SingleValueContainer: SingleValueDecodingContainer {
    let value: JSONValue
    let codingPath: [any CodingKey]

    func decodeNil() -> Bool { value == .null }

    func decode<T: Decodable>(_ type: T.Type) throws -> T {
        try decodeJSONValue(type, from: value, codingPath: codingPath)
    }
}
