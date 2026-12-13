import Foundation
import LaraswiftClock
import LaraswiftEncryption
import LaraswiftHttp

/// The session of one request. All copies of a request share it.
public final class Session: Sendable {
    private let state: SessionState

    /// Starts a session from a stored record, or a new one.
    public init(record: SessionRecord?) {
        if let record {
            state = SessionState(id: record.id, data: record.data)
        } else {
            state = SessionState(id: randomString(length: 40), data: [:])
        }
    }

    /// The session id.
    public var id: String {
        state.withLock { $0.id }
    }

    /// All data without the framework keys.
    public var all: [String: JSONValue] {
        state.withLock { values in
            values.data.filter { !SessionKeys.framework.contains($0.key) }
        }
    }

    /// A value by a dot path.
    public func get(_ key: String) -> JSONValue? {
        state.withLock { DotPath.get(key, in: $0.data) }
    }

    /// Stores a value by a dot path.
    public func put(_ key: String, _ value: JSONValue) {
        state.withLock { DotPath.put(key, value, in: &$0.data) }
    }

    /// Removes a value.
    public func forget(_ key: String) {
        state.withLock { _ = DotPath.remove(key, in: &$0.data) }
    }

    /// Returns and removes a value.
    public func pull(_ key: String) -> JSONValue? {
        state.withLock { DotPath.remove(key, in: &$0.data) }
    }

    /// Stores a value for this request and the next request only.
    public func flash(_ key: String, _ value: JSONValue) {
        state.withLock { $0.flash(key, value) }
    }

    /// Flashes the request input for old().
    public func flashInput(_ input: JSONValue) {
        state.withLock { $0.flash(SessionKeys.oldInput, input) }
    }

    /// Old input from the previous request, by a dot path.
    public func old(_ key: String) -> JSONValue? {
        state.withLock { values in
            guard let input = values.data[SessionKeys.oldInput] else { return nil }
            return input.at(key)
        }
    }

    /// Flashes validation errors in a named bag.
    public func flashErrors(_ errors: [String: [String]], bag: String) {
        state.withLock { values in
            // Keep the other bags of this request. Bags of the previous request are replaced.
            var bags: [String: JSONValue] = [:]
            if values.newFlashKeys.contains(SessionKeys.errors),
               case .object(let current)? = values.data[SessionKeys.errors] {
                bags = current
            }
            bags[bag] = .object(errors.mapValues { .array($0.map(JSONValue.string)) })
            values.flash(SessionKeys.errors, .object(bags))
        }
    }

    /// The flashed errors of a bag.
    public func errors(bag: String) -> [String: [String]] {
        state.withLock { values in
            guard case .object(let bags)? = values.data[SessionKeys.errors],
                  case .object(let fields)? = bags[bag] else { return [:] }
            var result: [String: [String]] = [:]
            for (field, messages) in fields {
                switch messages {
                case .array(let items): result[field] = items.compactMap(\.stringValue)
                case .string(let text): result[field] = [text]
                default: continue
                }
            }
            return result
        }
    }

    /// The CSRF token.
    public var token: String {
        state.withLock { values in
            if case .string(let token)? = values.data[SessionKeys.token] {
                return token
            }
            let token = randomString(length: 40)
            values.data[SessionKeys.token] = .string(token)
            return token
        }
    }

    /// Makes a new CSRF token.
    public func regenerateToken() {
        state.withLock { $0.data[SessionKeys.token] = .string(randomString(length: 40)) }
    }

    /// Ends the request: ages the flash data and returns the record to store.
    public func record(expiresAt: Date) -> SessionRecord {
        state.withLock { values in
            values.ageFlashData()
            return SessionRecord(id: values.id, data: values.data, expiresAt: expiresAt)
        }
    }
}

extension Request {

    /// The session that the web middleware started.
    public var session: Session {
        guard let session = attribute(Session.self) else {
            preconditionFailure(
                "The request has no session. Add the web middleware (StartSession) to the routes that use request.session."
            )
        }
        return session
    }
}

/// Keeps sessions in memory (tests and single-process development).
public actor MemorySessionStore: SessionStore, Sendable {
    private let clock: any WallClock
    private var records: [String: SessionRecord] = [:]

    /// An empty memory store.
    public init(clock: any WallClock) {
        self.clock = clock
    }

    /// Reads a session by id.
    public func read(_ token: String) async throws -> SessionRecord? {
        guard let record = records[token] else { return nil }
        guard record.expiresAt > clock.now() else {
            records[token] = nil
            return nil
        }
        return record
    }

    /// Stores a record.
    public func write(_ record: SessionRecord) async throws -> String {
        records[record.id] = record
        return record.id
    }

    /// Removes a session.
    public func destroy(_ token: String) async throws {
        records[token] = nil
    }
}

/// Keeps the whole session, encrypted, in the session cookie.
public struct CookieSessionStore: SessionStore, Sendable {
    private let encrypter: Encrypter
    private let clock: any WallClock

    /// The largest cookie value that browsers accept.
    static let maxTokenBytes = 4096

    /// A store that keeps sessions in the cookie.
    public init(encrypter: Encrypter, clock: any WallClock) {
        self.encrypter = encrypter
        self.clock = clock
    }

    /// Decrypts a session from a cookie value.
    public func read(_ token: String) async throws -> SessionRecord? {
        guard let json = try? encrypter.decryptString(token),
              let payload = try? JSONDecoder().decode(CookiePayload.self, from: Data(json.utf8)) else {
            return nil
        }
        let record = SessionRecord(
            id: payload.id,
            data: payload.data,
            expiresAt: Date(timeIntervalSince1970: TimeInterval(payload.expiresAt))
        )
        guard record.expiresAt > clock.now() else { return nil }
        return record
    }

    /// Encrypts a session into a cookie value.
    public func write(_ record: SessionRecord) async throws -> String {
        let payload = CookiePayload(
            id: record.id,
            data: record.data,
            expiresAt: Int64(record.expiresAt.timeIntervalSince1970.rounded(.down))
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let json = String(decoding: try encoder.encode(payload), as: UTF8.self)
        let token = encrypter.encryptString(json)
        guard token.utf8.count <= Self.maxTokenBytes else {
            throw SessionTooLargeError()
        }
        return token
    }

    /// Does nothing: the middleware removes the cookie.
    public func destroy(_ token: String) async throws {}
}

// MARK: - Private helpers

/// The JSON shape of a session in the cookie.
private struct CookiePayload: Codable {
    var id: String
    var data: [String: JSONValue]
    var expiresAt: Int64
}

/// The session keys that the framework owns.
enum SessionKeys {
    static let token = "_token"
    static let flash = "_flash"
    static let oldInput = "_old_input"
    static let errors = "errors"
    static let framework: Set<String> = [token, flash, oldInput, errors]
}

/// The mutable values of a session.
struct SessionValues {
    var id: String
    var data: [String: JSONValue]

    var newFlashKeys: [String] { flashKeys("new") }
    var oldFlashKeys: [String] { flashKeys("old") }

    private func flashKeys(_ list: String) -> [String] {
        guard case .object(let flash)? = data[SessionKeys.flash],
              case .array(let keys)? = flash[list] else { return [] }
        return keys.compactMap(\.stringValue)
    }

    private mutating func setFlashKeys(new: [String], old: [String]) {
        data[SessionKeys.flash] = .object([
            "new": .array(new.map(JSONValue.string)),
            "old": .array(old.map(JSONValue.string)),
        ])
    }

    /// Stores a value and marks it for the next request.
    mutating func flash(_ key: String, _ value: JSONValue) {
        DotPath.put(key, value, in: &data)
        var new = newFlashKeys
        if !new.contains(key) { new.append(key) }
        setFlashKeys(new: new, old: oldFlashKeys.filter { $0 != key })
    }

    /// Removes the flash data of the previous request and keeps this request's flash data for the next one.
    mutating func ageFlashData() {
        let new = newFlashKeys
        for key in oldFlashKeys where !new.contains(key) {
            _ = DotPath.remove(key, in: &data)
        }
        setFlashKeys(new: [], old: new)
    }
}

/// The lock-protected state of a session.
final class SessionState: @unchecked Sendable {
    private let lock = NSLock()
    private var values: SessionValues

    init(id: String, data: [String: JSONValue]) {
        values = SessionValues(id: id, data: data)
    }

    func withLock<T>(_ body: (inout SessionValues) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body(&values)
    }
}

/// Reads and changes nested object values by dot paths ("user.name").
enum DotPath {
    static func get(_ key: String, in data: [String: JSONValue]) -> JSONValue? {
        if let value = data[key] { return value }
        return JSONValue.object(data).at(key)
    }

    static func put(_ key: String, _ value: JSONValue, in data: inout [String: JSONValue]) {
        put(key.split(separator: ".", omittingEmptySubsequences: false).map(String.init)[...], value, in: &data)
    }

    private static func put(_ parts: ArraySlice<String>, _ value: JSONValue, in data: inout [String: JSONValue]) {
        guard let first = parts.first else { return }
        let rest = parts.dropFirst()
        if rest.isEmpty {
            data[first] = value
            return
        }
        var child: [String: JSONValue] = [:]
        if case .object(let existing)? = data[first] { child = existing }
        put(rest, value, in: &child)
        data[first] = .object(child)
    }

    /// Removes a value and returns it, or nil when it is missing.
    static func remove(_ key: String, in data: inout [String: JSONValue]) -> JSONValue? {
        if data[key] != nil { return data.removeValue(forKey: key) }
        return remove(key.split(separator: ".", omittingEmptySubsequences: false).map(String.init)[...], in: &data)
    }

    private static func remove(_ parts: ArraySlice<String>, in data: inout [String: JSONValue]) -> JSONValue? {
        guard let first = parts.first else { return nil }
        let rest = parts.dropFirst()
        if rest.isEmpty { return data.removeValue(forKey: first) }
        guard case .object(var child)? = data[first] else { return nil }
        let removed = remove(rest, in: &child)
        if removed != nil { data[first] = .object(child) }
        return removed
    }
}
