import Foundation
import LaraswiftClock
import LaraswiftEncryption
import LaraswiftHttp

/// The session of one request. All copies of a request share it.
public final class Session: Sendable {
    // stored properties

    /// Starts a session from a stored record, or a new one.
    public init(record: SessionRecord?) {
        fatalError("NOT_IMPLEMENTED: session.makeSession")
    }

    /// The session id.
    public var id: String {
        fatalError("NOT_IMPLEMENTED: session.id")
    }

    /// All data without the framework keys.
    public var all: [String: JSONValue] {
        fatalError("NOT_IMPLEMENTED: session.all")
    }

    /// A value by a dot path.
    public func get(_ key: String) -> JSONValue? {
        fatalError("NOT_IMPLEMENTED: session.get")
    }

    /// Stores a value by a dot path.
    public func put(_ key: String, _ value: JSONValue) {
        fatalError("NOT_IMPLEMENTED: session.put")
    }

    /// Removes a value.
    public func forget(_ key: String) {
        fatalError("NOT_IMPLEMENTED: session.forget")
    }

    /// Returns and removes a value.
    public func pull(_ key: String) -> JSONValue? {
        fatalError("NOT_IMPLEMENTED: session.pull")
    }

    /// Stores a value for this request and the next request only.
    public func flash(_ key: String, _ value: JSONValue) {
        fatalError("NOT_IMPLEMENTED: session.flash")
    }

    /// Flashes the request input for old().
    public func flashInput(_ input: JSONValue) {
        fatalError("NOT_IMPLEMENTED: session.flashInput")
    }

    /// Old input from the previous request, by a dot path.
    public func old(_ key: String) -> JSONValue? {
        fatalError("NOT_IMPLEMENTED: session.old")
    }

    /// Flashes validation errors in a named bag.
    public func flashErrors(_ errors: [String: [String]], bag: String) {
        fatalError("NOT_IMPLEMENTED: session.flashErrors")
    }

    /// The flashed errors of a bag.
    public func errors(bag: String) -> [String: [String]] {
        fatalError("NOT_IMPLEMENTED: session.errors")
    }

    /// The CSRF token.
    public var token: String {
        fatalError("NOT_IMPLEMENTED: session.token")
    }

    /// Makes a new CSRF token.
    public func regenerateToken() {
        fatalError("NOT_IMPLEMENTED: session.regenerateToken")
    }

    /// Ends the request: ages the flash data and returns the record to store.
    public func record(expiresAt: Date) -> SessionRecord {
        fatalError("NOT_IMPLEMENTED: session.record")
    }
}

extension Request {

    /// The session that the web middleware started.
    public var session: Session {
        fatalError("NOT_IMPLEMENTED: session.requestSession")
    }
}

/// Keeps sessions in memory (tests and single-process development).
public actor MemorySessionStore: SessionStore, Sendable {
    // stored properties

    /// An empty memory store.
    public init(clock: any WallClock) {
        fatalError("NOT_IMPLEMENTED: session.makeMemoryStore")
    }

    /// Reads a session by id.
    public func read(_ token: String) async throws -> SessionRecord? {
        fatalError("NOT_IMPLEMENTED: session.memoryRead")
    }

    /// Stores a record.
    public func write(_ record: SessionRecord) async throws -> String {
        fatalError("NOT_IMPLEMENTED: session.memoryWrite")
    }

    /// Removes a session.
    public func destroy(_ token: String) async throws {
        fatalError("NOT_IMPLEMENTED: session.memoryDestroy")
    }
}

/// Keeps the whole session, encrypted, in the session cookie.
public struct CookieSessionStore: SessionStore, Sendable {
    // stored properties

    /// A store that keeps sessions in the cookie.
    public init(encrypter: Encrypter, clock: any WallClock) {
        fatalError("NOT_IMPLEMENTED: session.makeCookieStore")
    }

    /// Decrypts a session from a cookie value.
    public func read(_ token: String) async throws -> SessionRecord? {
        fatalError("NOT_IMPLEMENTED: session.cookieRead")
    }

    /// Encrypts a session into a cookie value.
    public func write(_ record: SessionRecord) async throws -> String {
        fatalError("NOT_IMPLEMENTED: session.cookieWrite")
    }

    /// Does nothing: the middleware removes the cookie.
    public func destroy(_ token: String) async throws {
        fatalError("NOT_IMPLEMENTED: session.cookieDestroy")
    }
}
