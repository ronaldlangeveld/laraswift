import Foundation
import HTTPTypes

/// Stops the request with a status, as Laravel abort().
public func abort(_ status: HTTPResponse.Status) throws(HTTPError) -> Never {
    throw HTTPError(status: status)
}

/// Stops the request with a status and a message.
public func abort(_ status: HTTPResponse.Status, _ message: String) throws(HTTPError) -> Never {
    throw HTTPError(status: status, message: message)
}

extension JSONValue {

    /// A string literal.
    public init(stringLiteral value: String) {
        self = .string(value)
    }

    /// An integer literal.
    public init(integerLiteral value: Int) {
        self = .int(value)
    }

    /// A floating-point literal.
    public init(floatLiteral value: Double) {
        self = .double(value)
    }

    /// A Boolean literal.
    public init(booleanLiteral value: Bool) {
        self = .bool(value)
    }

    /// An array literal.
    public init(arrayLiteral elements: JSONValue...) {
        self = .array(elements)
    }

    /// A dictionary literal.
    public init(dictionaryLiteral elements: (String, JSONValue)...) {
        self = .object(Dictionary(elements, uniquingKeysWith: { _, last in last }))
    }

    /// The nil literal.
    public init(nilLiteral: ()) {
        self = .null
    }

    /// Decodes any JSON.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int.self) {
            self = .int(value)
        } else if let value = try? container.decode(Double.self) {
            self = .double(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else if let value = try? container.decode([String: JSONValue].self) {
            self = .object(value)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "The value is not valid JSON.")
        }
    }

    /// Encodes as plain JSON.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .int(let value): try container.encode(value)
        case .double(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }

    /// Finds a nested value by a dot path.
    public func at(_ path: String) -> JSONValue? {
        var current = self
        for part in path.split(separator: ".", omittingEmptySubsequences: false) {
            switch current {
            case .object(let object):
                guard let next = object[String(part)] else { return nil }
                current = next
            case .array(let array):
                guard let index = Int(part), array.indices.contains(index) else { return nil }
                current = array[index]
            default:
                return nil
            }
        }
        return current
    }

    /// The value as text.
    public var stringValue: String? {
        switch self {
        case .string(let value): return value
        case .int(let value): return String(value)
        case .double(let value): return String(value)
        case .bool(let value): return value ? "true" : "false"
        case .null, .array, .object: return nil
        }
    }
}

/// A registry of services keyed by their type. The kernel fills it at boot; it does not change after boot.
public struct Services: Sendable {
    private var entries: [ObjectIdentifier: any Sendable]

    /// An empty registry.
    public init() {
        entries = [:]
    }

    /// Registers a service under its static type.
    public mutating func set<T: Sendable>(_ service: T) {
        entries[ObjectIdentifier(T.self)] = service
    }

    /// Finds a service.
    public func get<T: Sendable>(_ type: T.Type) -> T? {
        entries[ObjectIdentifier(type)].flatMap { $0 as? T }
    }

    /// Finds a service that must exist.
    public func require<T: Sendable>(_ type: T.Type) -> T {
        guard let service = get(type) else {
            preconditionFailure(missingServiceMessage(type))
        }
        return service
    }
}

/// The message of the stop in Services.require(_:).
func missingServiceMessage(_ type: Any.Type) -> String {
    "Laraswift: no service of type \(String(reflecting: type)) is registered. Register it with Services.set(_:) at boot."
}

/// Holds the onFinish callbacks. All copies of one request share one box.
final class FinishCallbacks: @unchecked Sendable {
    private let lock = NSLock()
    private var callbacks: [@Sendable () async -> Void] = []

    func append(_ callback: @escaping @Sendable () async -> Void) {
        lock.withLock { callbacks.append(callback) }
    }

    func takeAll() -> [@Sendable () async -> Void] {
        lock.withLock {
            let taken = callbacks
            callbacks = []
            return taken
        }
    }
}

/// An HTTP request with its parsed input, route parameters, cookies, services and typed attributes.
public struct Request: Sendable {
    private var storedMethod: HTTPRequest.Method
    private var storedScheme: String
    private var storedHost: String
    private var storedRemoteAddress: String?
    private let storedURI: String
    private var storedHeaders: HTTPFields
    private let storedBody: [UInt8]
    private var storedInput: [String: JSONValue]
    private var storedParameters: [String: String]
    private var storedCookies: [String: String]
    private let storedServices: Services
    private var attributes: [ObjectIdentifier: any Sendable]
    private let finishCallbacks: FinishCallbacks

    /// Builds a request and parses its input.
    public init(method: HTTPRequest.Method, uri: String, headers: HTTPFields, body: [UInt8], services: Services) {
        storedMethod = method
        storedScheme = "http"
        storedHost = HTTPField.Name("Host").flatMap { headers[values: $0].first } ?? ""
        storedRemoteAddress = nil
        storedURI = uri
        storedHeaders = headers
        storedBody = body
        storedParameters = [:]
        storedServices = services
        attributes = [:]
        finishCallbacks = FinishCallbacks()
        storedCookies = parseCookieHeader(headers[values: .cookie])

        var input = parseFormEncoded(queryString(of: uri))
        switch mediaType(headers[.contentType]) {
        case "application/x-www-form-urlencoded":
            for (key, value) in parseFormEncoded(String(decoding: body, as: UTF8.self)) {
                input[key] = value
            }
        case let type where type == "application/json" || type.hasSuffix("+json"):
            if !body.isEmpty,
               case .object(let object)? = try? JSONDecoder().decode(JSONValue.self, from: Data(body)) {
                for (key, value) in object {
                    input[key] = value
                }
            }
        default:
            break
        }
        storedInput = input
    }

    /// The HTTP method (middleware can change it).
    public var method: HTTPRequest.Method {
        get { storedMethod }
        set { storedMethod = newValue }
    }

    /// "http" or "https".
    public var scheme: String {
        get { storedScheme }
        set { storedScheme = newValue }
    }

    /// The host name with an optional port.
    public var host: String {
        get { storedHost }
        set { storedHost = newValue }
    }

    /// The client IP address.
    public var remoteAddress: String? {
        get { storedRemoteAddress }
        set { storedRemoteAddress = newValue }
    }

    /// The path without the query string.
    public var path: String {
        let end = storedURI.firstIndex(where: { $0 == "?" || $0 == "#" }) ?? storedURI.endIndex
        let path = String(storedURI[..<end])
        return path.hasPrefix("/") ? path : "/" + path
    }

    /// The path and the query string.
    public var uri: String {
        storedURI
    }

    /// The absolute URL.
    public var fullURL: String {
        let tail = storedURI.hasPrefix("/") ? storedURI : "/" + storedURI
        return "\(storedScheme)://\(storedHost)\(tail)"
    }

    /// The request headers.
    public var headers: HTTPFields {
        get { storedHeaders }
        set { storedHeaders = newValue }
    }

    /// One header value.
    public func header(_ name: String) -> String? {
        guard let fieldName = HTTPField.Name(name) else { return nil }
        return storedHeaders[values: fieldName].first
    }

    /// The raw body bytes.
    public var body: [UInt8] {
        storedBody
    }

    /// All input: query values with body values on top.
    public var input: JSONValue {
        get { .object(storedInput) }
        set {
            if case .object(let object) = newValue {
                storedInput = object
            } else {
                storedInput = [:]
            }
        }
    }

    /// One input value by a dot path.
    public func input(_ key: String) -> JSONValue? {
        input.at(key)
    }

    /// One input value as text.
    public func string(_ key: String) -> String? {
        input(key)?.stringValue
    }

    /// Binds the input to a Decodable type.
    public func decode<T: Decodable>(_ type: T.Type) throws(HTTPError) -> T {
        do {
            return try decodeJSONValue(type, from: input, codingPath: [])
        } catch {
            throw HTTPError(status: .badRequest, message: decodingErrorMessage(error))
        }
    }

    /// The route parameters.
    public var parameters: [String: String] {
        get { storedParameters }
        set { storedParameters = newValue }
    }

    /// One route parameter.
    public func parameter(_ name: String) -> String? {
        storedParameters[name]
    }

    /// The request cookies (decrypted by the web middleware).
    public var cookies: [String: String] {
        get { storedCookies }
        set { storedCookies = newValue }
    }

    /// One cookie value.
    public func cookie(_ name: String) -> String? {
        storedCookies[name]
    }

    /// Tells if the client wants JSON, as Laravel expectsJson does.
    public var expectsJSON: Bool {
        let firstAccept = header("Accept")
            .flatMap { $0.split(separator: ",").first }
            .map { mediaType(String($0)) } ?? ""
        if firstAccept.contains("/json") || firstAccept.contains("+json") {
            return true
        }
        let isAjax = header("X-Requested-With") == "XMLHttpRequest"
        let isPjax = header("X-PJAX") != nil
        let acceptsAny = firstAccept.isEmpty || firstAccept == "*/*" || firstAccept == "*"
        return isAjax && !isPjax && acceptsAny
    }

    /// The app services.
    public var services: Services {
        storedServices
    }

    /// A typed value that middleware attached.
    public func attribute<T: Sendable>(_ type: T.Type) -> T? {
        attributes[ObjectIdentifier(type)].flatMap { $0 as? T }
    }

    /// Attaches a typed value for the handlers after this point.
    public mutating func setAttribute<T: Sendable>(_ value: T) {
        attributes[ObjectIdentifier(T.self)] = value
    }

    /// Runs code after the response is sent.
    public func onFinish(_ callback: @escaping @Sendable () async -> Void) {
        finishCallbacks.append(callback)
    }

    /// Runs the onFinish callbacks.
    public func finish() async {
        for callback in finishCallbacks.takeAll() {
            await callback()
        }
    }
}

/// An HTTP response with its queued cookies, flash data and typed attributes.
public struct Response: Sendable {
    private var storedStatus: HTTPResponse.Status
    private var storedHeaders: HTTPFields
    private var storedBody: [UInt8]
    private var storedCookies: [Cookie] = []
    private var storedFlash: [String: JSONValue] = [:]
    private var attributes: [ObjectIdentifier: any Sendable] = [:]

    /// Builds a response.
    public init(status: HTTPResponse.Status, headers: HTTPFields, body: [UInt8]) {
        storedStatus = status
        storedHeaders = headers
        storedBody = body
    }

    /// The status.
    public var status: HTTPResponse.Status {
        storedStatus
    }

    /// The headers.
    public var headers: HTTPFields {
        storedHeaders
    }

    /// The body bytes.
    public var body: [UInt8] {
        storedBody
    }

    /// A plain text response.
    public static func text(_ text: String) -> Response {
        Response(status: .ok, headers: [.contentType: "text/plain; charset=utf-8"], body: Array(text.utf8))
    }

    /// An HTML response.
    public static func html(_ html: String) -> Response {
        Response(status: .ok, headers: [.contentType: "text/html; charset=utf-8"], body: Array(html.utf8))
    }

    /// A JSON response.
    public static func json<T: Encodable>(_ value: T) throws -> Response {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(value)
        return Response(status: .ok, headers: [.contentType: "application/json"], body: Array(data))
    }

    /// A JSON response for a new resource.
    public static func created<T: Encodable>(_ value: T) throws -> Response {
        try json(value).withStatus(.created)
    }

    /// An empty response.
    public static func noContent() -> Response {
        Response(status: .noContent, headers: [:], body: [])
    }

    /// A redirect.
    public static func redirect(to location: String) -> Response {
        Response(status: .found, headers: [.location: location], body: [])
    }

    /// A redirect to the previous page.
    public static func back(from request: Request) -> Response {
        redirect(to: request.header("Referer") ?? "/")
    }

    /// A copy with another status.
    public func withStatus(_ status: HTTPResponse.Status) -> Response {
        var copy = self
        copy.storedStatus = status
        return copy
    }

    /// A copy with a header set.
    public func withHeader(_ name: String, _ value: String) -> Response {
        guard let fieldName = HTTPField.Name(name) else { return self }
        var copy = self
        copy.storedHeaders[values: fieldName] = [value]
        return copy
    }

    /// A copy with another body.
    public func withBody(_ body: [UInt8], contentType: String) -> Response {
        var copy = self
        copy.storedBody = body
        copy.storedHeaders[values: .contentType] = [contentType]
        return copy
    }

    /// A copy that queues a cookie.
    public func withCookie(_ cookie: Cookie) -> Response {
        var copy = self
        if let index = copy.storedCookies.firstIndex(where: { $0.name == cookie.name }) {
            copy.storedCookies.remove(at: index)
        }
        copy.storedCookies.append(cookie)
        return copy
    }

    /// A copy that flashes a value to the session.
    public func with(_ key: String, _ value: JSONValue) -> Response {
        var copy = self
        copy.storedFlash[key] = value
        return copy
    }

    /// The queued cookies.
    public var cookies: [Cookie] {
        storedCookies
    }

    /// The values to flash.
    public var flash: [String: JSONValue] {
        storedFlash
    }

    /// A copy with a typed value attached (for example a view to render).
    public func withAttribute<T: Sendable>(_ value: T) -> Response {
        var copy = self
        copy.attributes[ObjectIdentifier(T.self)] = value
        return copy
    }

    /// A typed value that is attached.
    public func attribute<T: Sendable>(_ type: T.Type) -> T? {
        attributes[ObjectIdentifier(type)].flatMap { $0 as? T }
    }

    /// A copy without the typed value.
    public func withoutAttribute<T: Sendable>(_ type: T.Type) -> Response {
        var copy = self
        copy.attributes[ObjectIdentifier(type)] = nil
        return copy
    }
}

extension Cookie {

    /// The Set-Cookie header value.
    public var headerValue: String {
        let encoded = value.addingPercentEncoding(withAllowedCharacters: cookieValueAllowed) ?? ""
        var parts = ["\(name)=\(encoded)", "Path=\(path)"]
        if let domain {
            parts.append("Domain=\(domain)")
        }
        if let expires {
            parts.append("Expires=\(imfFixdate(expires))")
        }
        if let maxAge {
            parts.append("Max-Age=\(maxAge)")
        }
        if secure {
            parts.append("Secure")
        }
        if httpOnly {
            parts.append("HttpOnly")
        }
        if let sameSite {
            parts.append("SameSite=\(sameSite.rawValue)")
        }
        return parts.joined(separator: "; ")
    }

    /// A cookie that deletes name in the browser.
    public static func forget(_ name: String) -> Cookie {
        Cookie(name: name, value: "", expires: Date(timeIntervalSince1970: 0), maxAge: 0)
    }
}

/// The ASCII characters that a cookie value can hold without encoding (RFC 6265 cookie-octet, without %).
private let cookieValueAllowed = CharacterSet(
    charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789!#$&'()*+-./:<=>?@[]^_`{|}~"
)

/// Formats a date as an IMF-fixdate (RFC 7231), for example "Thu, 01 Jan 1970 00:00:00 GMT".
private func imfFixdate(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(identifier: "UTC")
    formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
    return formatter.string(from: date)
}
