import Foundation
import LaraswiftEncryption
import LaraswiftClock
import LaraswiftDatabase
import LaraswiftHttp
import LaraswiftKernel
import LaraswiftQuery
import LaraswiftSession
import LaraswiftSql
import LaraswiftViews

/// An app for one test, with an in-process client that keeps cookies.
///
/// The client sends one request at a time. Do not send requests from one TestApp in parallel.
public final class TestApp: @unchecked Sendable {
    private let booted: App
    private let testClock: TestClock
    private let probe: SessionProbeBox
    private let lock = NSLock()
    private var jar: [String: String] = [:]
    private var previousURL: String?

    private init(app: App, clock: TestClock, probe: SessionProbeBox) {
        self.booted = app
        self.testClock = clock
        self.probe = probe
    }

    /// Boots an app for a test.
    public static func boot(_ options: Options, environment: [String: String], override: @escaping @Sendable (Registrar) throws -> Void) async throws(BootError) -> TestApp {
        var values: [String: String] = [
            "APP_ENV": "testing",
            "APP_DEBUG": "true",
            "APP_KEY": newAppKey(),
            "SESSION_DRIVER": "memory",
            "DATABASE_URL": "sqlite::memory:",
            "DB_MIGRATE": "auto",
        ]
        values.merge(options.environment ?? [:]) { _, new in new }
        values.merge(environment) { _, new in new }

        let clock = TestClock(testStart)
        let probe = SessionProbeBox()
        var options = options
        options.environment = values
        options.envFile = missingEnvFile
        options.app = TestPackage(original: options.app, clock: clock, probe: probe, override: override)
        let app = try await App.boot(options)
        return TestApp(app: app, clock: clock, probe: probe)
    }

    /// The booted app.
    public var app: App {
        booted
    }

    /// The clock of the app.
    public var clock: TestClock {
        testClock
    }

    /// Sends a request.
    public func send(_ method: HTTPRequest.Method, _ uri: String, headers: HTTPFields, body: [UInt8]) async -> TestResponse {
        var headers = headers
        let (cookies, referer) = lock.withLock { (jar, previousURL) }
        if headers[HTTPField.Name.hostHeader] == nil {
            headers[HTTPField.Name.hostHeader] = "localhost"
        }
        if headers[HTTPField.Name.secFetchSite] == nil {
            headers[HTTPField.Name.secFetchSite] = "same-origin"
        }
        if headers[.referer] == nil, let referer {
            headers[.referer] = referer
        }
        if !cookies.isEmpty {
            let jarText = cookies.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
            if let own = headers[.cookie], !own.isEmpty {
                headers[.cookie] = jarText + "; " + own
            } else {
                headers[.cookie] = jarText
            }
        }

        probe.reset()
        let request = Request(method: method, uri: uri, headers: headers, body: body, services: booted.services)
        let response = await booted.handle(request)
        await request.finish()

        let now = testClock.now()
        lock.withLock {
            for cookie in cookiesOf(response) {
                if cookie.value.isEmpty || (cookie.maxAge.map { $0 <= 0 } ?? false) || (cookie.expires.map { $0 <= now } ?? false) {
                    jar[cookie.name] = nil
                } else {
                    jar[cookie.name] = cookie.value
                }
            }
            previousURL = request.fullURL
        }
        let session = await sessionData()
        return TestResponse(response: response, session: session)
    }

    /// Sends a GET request.
    public func get(_ uri: String) async -> TestResponse {
        await send(.get, uri, headers: [.accept: "text/html"], body: [])
    }

    /// Sends a GET request that expects JSON.
    public func getJSON(_ uri: String) async -> TestResponse {
        await send(.get, uri, headers: [.accept: "application/json"], body: [])
    }

    /// Sends a form POST.
    public func post(_ uri: String, form: [String: String]) async -> TestResponse {
        let body = form.sorted { $0.key < $1.key }
            .map { "\(formEncode($0.key))=\(formEncode($0.value))" }
            .joined(separator: "&")
        return await send(
            .post, uri,
            headers: [.contentType: "application/x-www-form-urlencoded", .accept: "text/html"],
            body: Array(body.utf8)
        )
    }

    /// Sends a JSON request.
    public func json(_ method: HTTPRequest.Method, _ uri: String, _ body: JSONValue) async -> TestResponse {
        let bytes = (try? JSONEncoder().encode(body)).map { Array($0) } ?? []
        return await send(
            method, uri,
            headers: [.contentType: "application/json", .accept: "application/json"],
            body: bytes
        )
    }

    /// Follows a redirect.
    public func followRedirect(_ response: TestResponse) async -> TestResponse {
        let status = response.response.status.code
        guard (300..<400).contains(status), let location = response.response.headers[.location] else {
            return response
        }
        return await get(pathOf(location))
    }

    // MARK: Session

    /// Reads the session record that the last request saved.
    private func sessionData() async -> [String: JSONValue]? {
        guard let store = booted.services.get((any SessionStore).self) else { return nil }
        var tokens: [String] = []
        if let id = probe.id {
            tokens.append(id)
        }
        // The cookie store keeps the record in a cookie that EncryptCookies does not encrypt.
        if let value = lock.withLock({ jar[booted.config.session.cookie] }) {
            tokens.append(value)
        }
        for token in tokens {
            if let record = try? await store.read(token) {
                return record.data
            }
        }
        return nil
    }
}

/// A response with chainable asserts.
public struct TestResponse: Sendable {
    private let stored: Response
    private let session: [String: JSONValue]?

    init(response: Response, session: [String: JSONValue]?) {
        self.stored = response
        self.session = session
    }

    /// The response.
    public var response: Response {
        stored
    }

    /// The body as UTF-8 text.
    public var text: String {
        String(decoding: stored.body, as: UTF8.self)
    }

    /// Asserts the status.
    public func assertStatus(_ status: HTTPResponse.Status) throws(TestFailure) -> TestResponse {
        guard stored.status.code == status.code else {
            throw failure("Expected status \(status.code), got \(stored.status.code).")
        }
        return self
    }

    /// Asserts a redirect.
    public func assertRedirect(to location: String) throws(TestFailure) -> TestResponse {
        guard (300..<400).contains(stored.status.code) else {
            throw failure("Expected a redirect to \(location), got status \(stored.status.code).")
        }
        let actual = stored.headers[.location] ?? ""
        guard actual == location || actual.hasSuffix(location) else {
            throw failure("Expected a redirect to \(location), got Location \"\(actual)\".")
        }
        return self
    }

    /// Asserts that the body contains text.
    public func assertSee(_ text: String) throws(TestFailure) -> TestResponse {
        let escaped = htmlEscape(text)
        guard self.text.contains(escaped) else {
            throw failure("Expected to see \"\(escaped)\" in the body.")
        }
        return self
    }

    /// Asserts that the body does not contain text.
    public func assertDontSee(_ text: String) throws(TestFailure) -> TestResponse {
        let escaped = htmlEscape(text)
        guard !self.text.contains(escaped) else {
            throw failure("Expected not to see \"\(escaped)\" in the body.")
        }
        return self
    }

    /// Asserts a JSON value by a dot path.
    public func assertJSON(_ path: String, _ value: JSONValue) throws(TestFailure) -> TestResponse {
        guard let json = bodyJSON else {
            throw failure("Expected a JSON body.")
        }
        let actual = json.at(path)
        guard actual == value else {
            throw failure("Expected JSON \(path) to be \(describe(value)), got \(actual.map(describe) ?? "nothing").")
        }
        return self
    }

    /// Asserts validation errors in a 422 JSON body or in the flashed session errors.
    public func assertValidationErrors(_ fields: [String]) throws(TestFailure) -> TestResponse {
        let errors: [String: JSONValue]
        let source: String
        if stored.status.code == 422, case .object(let values)? = bodyJSON?.at("errors") {
            errors = values
            source = "the 422 JSON body"
        } else if let session {
            source = "the session errors"
            switch session["errors"] {
            case .object(let bags)?:
                if case .object(let values)? = bags["default"] {
                    errors = values
                } else {
                    errors = [:]
                }
            default:
                errors = [:]
            }
        } else {
            throw failure("Expected validation errors for \(fields.joined(separator: ", ")), but the response has no 422 JSON body and no session.")
        }
        let missing = fields.filter { field in
            guard case .array(let messages)? = errors[field] else { return true }
            return messages.isEmpty
        }
        guard missing.isEmpty else {
            let present = errors.keys.sorted().joined(separator: ", ")
            throw failure("Expected validation errors for \(missing.joined(separator: ", ")) in \(source). Fields with errors: [\(present)].")
        }
        return self
    }

    /// Asserts the rendered view.
    public func assertViewIs(_ name: String) throws(TestFailure) -> TestResponse {
        guard let payload = stored.viewPayload else {
            throw failure("Expected view \(name), but the response has no view.")
        }
        guard payload.name == name else {
            throw failure("Expected view \(name), got view \(payload.name).")
        }
        return self
    }

    /// Asserts a view data value.
    public func assertViewHas(_ key: String, _ value: JSONValue) throws(TestFailure) -> TestResponse {
        guard let payload = stored.viewPayload else {
            throw failure("Expected view data \(key), but the response has no view.")
        }
        let actual = JSONValue.object(payload.data).at(key)
        guard actual == value else {
            throw failure("Expected view data \(key) to be \(describe(value)), got \(actual.map(describe) ?? "nothing").")
        }
        return self
    }

    /// Asserts a header.
    public func assertHeader(_ name: String, _ value: String) throws(TestFailure) -> TestResponse {
        guard let field = HTTPField.Name(name) else {
            throw failure("\(name) is not a valid header name.")
        }
        guard let actual = stored.headers[field] else {
            throw failure("Expected header \(name): \(value), but the header is missing.")
        }
        guard actual == value else {
            throw failure("Expected header \(name): \(value), got \(name): \(actual).")
        }
        return self
    }

    /// Asserts a session value after the request.
    public func assertSessionHas(_ key: String, _ value: JSONValue) throws(TestFailure) -> TestResponse {
        guard let session else {
            throw failure("Expected session value \(key), but the request saved no session.")
        }
        let actual = JSONValue.object(session).at(key)
        guard actual == value else {
            throw failure("Expected session value \(key) to be \(describe(value)), got \(actual.map(describe) ?? "nothing").")
        }
        return self
    }

    // MARK: Helpers

    private var bodyJSON: JSONValue? {
        try? JSONDecoder().decode(JSONValue.self, from: Data(stored.body))
    }

    /// A failure with the status and the start of the body.
    private func failure(_ message: String) -> TestFailure {
        let body = text
        let start = body.count > 500 ? String(body.prefix(500)) + "…" : body
        return TestFailure(description: "\(message)\nStatus: \(stored.status.code)\nBody: \(start)")
    }
}

// MARK: - Private helpers

/// Registers the app, then the test clock and the session probe, then the override.
private struct TestPackage: Package {
    let original: any Package
    let clock: TestClock
    let probe: SessionProbeBox
    let override: @Sendable (Registrar) throws -> Void

    var name: String { original.name }

    func register(_ registrar: Registrar) throws {
        try original.register(registrar)
        let clock = self.clock
        registrar.service((any WallClock).self) { _ in clock }
        registrar.append(SessionProbe(box: probe), to: .web)
        try override(registrar)
    }
}

/// Keeps the session id that the last web request used.
final class SessionProbeBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: String?

    var id: String? {
        lock.withLock { value }
    }

    func set(_ id: String) {
        lock.withLock { value = id }
    }

    func reset() {
        lock.withLock { value = nil }
    }
}

/// Records the session id after the handler, so the client can read the saved session.
struct SessionProbe: Middleware {
    let box: SessionProbeBox

    func handle(_ request: Request, next: Next) async throws -> Response {
        defer {
            if let session = request.attribute(Session.self) {
                box.set(session.id)
            }
        }
        return try await next(request)
    }
}

extension HTTPField.Name {
    static let hostHeader = HTTPField.Name("Host")!
    static let secFetchSite = HTTPField.Name("Sec-Fetch-Site")!
}

/// The start time of the test clock: 2026-01-01T00:00:00Z.
private let testStart = Date(timeIntervalSince1970: 1_767_225_600)

/// A path that never exists (/dev/null is not a folder), so no .env file is read.
private let missingEnvFile = "/dev/null/laraswift-test.env"

/// A new random APP_KEY in the "base64:" format.
private func newAppKey() -> String {
    EncryptionKey.generate().text
}

/// The queued cookies and the Set-Cookie headers of a response.
private func cookiesOf(_ response: Response) -> [Cookie] {
    var cookies = response.cookies
    for field in response.headers where field.name == .setCookie {
        if let cookie = parseSetCookie(field.value) {
            cookies.append(cookie)
        }
    }
    return cookies
}

/// Parses the parts of a Set-Cookie header that the jar needs.
private func parseSetCookie(_ text: String) -> Cookie? {
    let parts = text.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
    guard let first = parts.first, let equals = first.firstIndex(of: "=") else { return nil }
    var cookie = Cookie(name: String(first[..<equals]), value: String(first[first.index(after: equals)...]))
    for part in parts.dropFirst() {
        let pieces = part.split(separator: "=", maxSplits: 1).map(String.init)
        guard pieces.count == 2 else { continue }
        switch pieces[0].lowercased() {
        case "max-age":
            cookie.maxAge = Int(pieces[1])
        case "expires":
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(identifier: "GMT")
            formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
            cookie.expires = formatter.date(from: pieces[1])
        default:
            break
        }
    }
    return cookie
}

/// Encodes one form key or value as application/x-www-form-urlencoded.
private func formEncode(_ text: String) -> String {
    var allowed = CharacterSet.alphanumerics
    allowed.insert(charactersIn: "-._*")
    allowed.insert(" ")
    let encoded = text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    return encoded.replacingOccurrences(of: " ", with: "+")
}

/// The path and query of a Location, which can be an absolute URL.
private func pathOf(_ location: String) -> String {
    guard location.contains("://"), let components = URLComponents(string: location) else {
        return location
    }
    var path = components.percentEncodedPath.isEmpty ? "/" : components.percentEncodedPath
    if let query = components.percentEncodedQuery {
        path += "?" + query
    }
    return path
}

/// Escapes text as the views escape it.
private func htmlEscape(_ text: String) -> String {
    var result = ""
    for character in text {
        switch character {
        case "&": result += "&amp;"
        case "<": result += "&lt;"
        case ">": result += "&gt;"
        case "\"": result += "&quot;"
        case "'": result += "&#39;"
        default: result.append(character)
        }
    }
    return result
}

/// A short text form of a JSON value for failure messages.
private func describe(_ value: JSONValue) -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    guard let data = try? encoder.encode(value) else { return "\(value)" }
    return String(decoding: data, as: UTF8.self)
}

// MARK: Database

private let noDatabaseMessage = "The test app has no database. Add DatabasePackage to Options.packages."

extension TestApp {

    /// The database of the test app.
    public var db: Database {
        guard let database = booted.services.get(Database.self) else {
            fatalError(noDatabaseMessage)
        }
        return database
    }

    /// Asserts that a row has these values.
    public func assertDatabaseHas(_ table: String, _ values: [String: (any SQLConvertible)?]) async throws(TestFailure) {
        let database = try requireDatabase()
        let matches = try await countRows(database, table, values)
        guard matches > 0 else {
            let total = try await countRows(database, table, [:])
            throw TestFailure(description: "Failed asserting that table \"\(table)\" has a row with \(describeValues(values)). The table has \(total) \(total == 1 ? "row" : "rows").")
        }
    }

    /// Asserts that no row has these values.
    public func assertDatabaseMissing(_ table: String, _ values: [String: (any SQLConvertible)?]) async throws(TestFailure) {
        let database = try requireDatabase()
        let matches = try await countRows(database, table, values)
        guard matches == 0 else {
            throw TestFailure(description: "Failed asserting that table \"\(table)\" has no row with \(describeValues(values)). It has \(matches) matching \(matches == 1 ? "row" : "rows").")
        }
    }

    /// Asserts the row count of a table.
    public func assertDatabaseCount(_ table: String, _ count: Int) async throws(TestFailure) {
        let database = try requireDatabase()
        let actual = try await countRows(database, table, [:])
        guard actual == count else {
            throw TestFailure(description: "Failed asserting that table \"\(table)\" has \(count) \(count == 1 ? "row" : "rows"). It has \(actual).")
        }
    }

    /// Stops the app background tasks.
    public func shutdown() async {
        await booted.shutdown()
    }

    // MARK: Helpers

    private func requireDatabase() throws(TestFailure) -> Database {
        guard let database = booted.services.get(Database.self) else {
            throw TestFailure(description: noDatabaseMessage)
        }
        return database
    }

    /// Counts the rows of a table that match every value. A nil value matches NULL.
    private func countRows(_ database: Database, _ table: String, _ values: [String: (any SQLConvertible)?]) async throws(TestFailure) -> Int {
        var query = database.table(table)
        for column in values.keys.sorted() {
            if let value = values[column] ?? nil {
                query = query.where(column, value)
            } else {
                query = query.whereNull(column)
            }
        }
        do {
            return try await query.count()
        } catch {
            throw TestFailure(description: "The database check on table \"\(table)\" failed: \(error)")
        }
    }
}

/// The values in a stable order for failure messages, for example {email: "ada@example.com", name: NULL}.
private func describeValues(_ values: [String: (any SQLConvertible)?]) -> String {
    let parts = values.keys.sorted().map { column -> String in
        let value = values[column] ?? nil
        return "\(column): \(value.map { describe($0.sqlValue) } ?? "NULL")"
    }
    return "{" + parts.joined(separator: ", ") + "}"
}

private func describe(_ value: SQLValue) -> String {
    switch value {
    case .null: return "NULL"
    case .int(let number): return "\(number)"
    case .double(let number): return "\(number)"
    case .string(let text): return "\"\(text)\""
    case .bool(let flag): return flag ? "true" : "false"
    case .date(let date): return ISO8601DateFormatter().string(from: date)
    case .uuid(let id): return id.uuidString.lowercased()
    case .decimal(let number): return "\(number)"
    case .bytes(let bytes): return "<\(bytes.count) bytes>"
    case .json(let text): return text
    }
}
