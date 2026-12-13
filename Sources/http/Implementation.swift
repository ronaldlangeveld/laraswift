import Foundation
import HTTPTypes

/// Stops the request with a status, as Laravel abort().
public func abort(_ status: HTTPResponse.Status) throws(HTTPError) -> Never {
    fatalError("NOT_IMPLEMENTED: http.abort")
}

/// Stops the request with a status and a message.
public func abort(_ status: HTTPResponse.Status, _ message: String) throws(HTTPError) -> Never {
    fatalError("NOT_IMPLEMENTED: http.abortWithMessage")
}

extension JSONValue {

    /// A string literal.
    public init(stringLiteral value: String) {
        fatalError("NOT_IMPLEMENTED: http.jsonStringLiteral")
    }

    /// An integer literal.
    public init(integerLiteral value: Int) {
        fatalError("NOT_IMPLEMENTED: http.jsonIntegerLiteral")
    }

    /// A floating-point literal.
    public init(floatLiteral value: Double) {
        fatalError("NOT_IMPLEMENTED: http.jsonFloatLiteral")
    }

    /// A Boolean literal.
    public init(booleanLiteral value: Bool) {
        fatalError("NOT_IMPLEMENTED: http.jsonBooleanLiteral")
    }

    /// An array literal.
    public init(arrayLiteral elements: JSONValue...) {
        fatalError("NOT_IMPLEMENTED: http.jsonArrayLiteral")
    }

    /// A dictionary literal.
    public init(dictionaryLiteral elements: (String, JSONValue)...) {
        fatalError("NOT_IMPLEMENTED: http.jsonDictionaryLiteral")
    }

    /// The nil literal.
    public init(nilLiteral: ()) {
        fatalError("NOT_IMPLEMENTED: http.jsonNilLiteral")
    }

    /// Decodes any JSON.
    public init(from decoder: any Decoder) throws {
        fatalError("NOT_IMPLEMENTED: http.jsonDecode")
    }

    /// Encodes as plain JSON.
    public func encode(to encoder: any Encoder) throws {
        fatalError("NOT_IMPLEMENTED: http.jsonEncode")
    }

    /// Finds a nested value by a dot path.
    public func at(_ path: String) -> JSONValue? {
        fatalError("NOT_IMPLEMENTED: http.jsonAt")
    }

    /// The value as text.
    public var stringValue: String? {
        fatalError("NOT_IMPLEMENTED: http.jsonText")
    }
}

/// A registry of services keyed by their type. The kernel fills it at boot; it does not change after boot.
public struct Services: Sendable {
    // stored properties

    /// An empty registry.
    public init() {
        fatalError("NOT_IMPLEMENTED: http.makeServices")
    }

    /// Registers a service under its static type.
    public mutating func set<T: Sendable>(_ service: T) {
        fatalError("NOT_IMPLEMENTED: http.servicesSet")
    }

    /// Finds a service.
    public func get<T: Sendable>(_ type: T.Type) -> T? {
        fatalError("NOT_IMPLEMENTED: http.servicesGet")
    }

    /// Finds a service that must exist.
    public func require<T: Sendable>(_ type: T.Type) -> T {
        fatalError("NOT_IMPLEMENTED: http.servicesRequire")
    }
}

/// An HTTP request with its parsed input, route parameters, cookies, services and typed attributes.
public struct Request: Sendable {
    // stored properties

    /// Builds a request and parses its input.
    public init(method: HTTPRequest.Method, uri: String, headers: HTTPFields, body: [UInt8], services: Services) {
        fatalError("NOT_IMPLEMENTED: http.makeRequest")
    }

    /// The HTTP method (middleware can change it).
    public var method: HTTPRequest.Method {
        get { fatalError("NOT_IMPLEMENTED: http.method") }
        set { fatalError("NOT_IMPLEMENTED: http.method") }
    }

    /// "http" or "https".
    public var scheme: String {
        get { fatalError("NOT_IMPLEMENTED: http.scheme") }
        set { fatalError("NOT_IMPLEMENTED: http.scheme") }
    }

    /// The host name with an optional port.
    public var host: String {
        get { fatalError("NOT_IMPLEMENTED: http.host") }
        set { fatalError("NOT_IMPLEMENTED: http.host") }
    }

    /// The client IP address.
    public var remoteAddress: String? {
        get { fatalError("NOT_IMPLEMENTED: http.remoteAddress") }
        set { fatalError("NOT_IMPLEMENTED: http.remoteAddress") }
    }

    /// The path without the query string.
    public var path: String {
        fatalError("NOT_IMPLEMENTED: http.path")
    }

    /// The path and the query string.
    public var uri: String {
        fatalError("NOT_IMPLEMENTED: http.uri")
    }

    /// The absolute URL.
    public var fullURL: String {
        fatalError("NOT_IMPLEMENTED: http.fullURL")
    }

    /// The request headers.
    public var headers: HTTPFields {
        get { fatalError("NOT_IMPLEMENTED: http.headers") }
        set { fatalError("NOT_IMPLEMENTED: http.headers") }
    }

    /// One header value.
    public func header(_ name: String) -> String? {
        fatalError("NOT_IMPLEMENTED: http.header")
    }

    /// The raw body bytes.
    public var body: [UInt8] {
        fatalError("NOT_IMPLEMENTED: http.body")
    }

    /// All input: query values with body values on top.
    public var input: JSONValue {
        get { fatalError("NOT_IMPLEMENTED: http.input") }
        set { fatalError("NOT_IMPLEMENTED: http.input") }
    }

    /// One input value by a dot path.
    public func input(_ key: String) -> JSONValue? {
        fatalError("NOT_IMPLEMENTED: http.inputValue")
    }

    /// One input value as text.
    public func string(_ key: String) -> String? {
        fatalError("NOT_IMPLEMENTED: http.inputString")
    }

    /// Binds the input to a Decodable type.
    public func decode<T: Decodable>(_ type: T.Type) throws(HTTPError) -> T {
        fatalError("NOT_IMPLEMENTED: http.decode")
    }

    /// The route parameters.
    public var parameters: [String: String] {
        get { fatalError("NOT_IMPLEMENTED: http.parameters") }
        set { fatalError("NOT_IMPLEMENTED: http.parameters") }
    }

    /// One route parameter.
    public func parameter(_ name: String) -> String? {
        fatalError("NOT_IMPLEMENTED: http.parameter")
    }

    /// The request cookies (decrypted by the web middleware).
    public var cookies: [String: String] {
        get { fatalError("NOT_IMPLEMENTED: http.cookies") }
        set { fatalError("NOT_IMPLEMENTED: http.cookies") }
    }

    /// One cookie value.
    public func cookie(_ name: String) -> String? {
        fatalError("NOT_IMPLEMENTED: http.cookie")
    }

    /// Tells if the client wants JSON, as Laravel expectsJson does.
    public var expectsJSON: Bool {
        fatalError("NOT_IMPLEMENTED: http.expectsJSON")
    }

    /// The app services.
    public var services: Services {
        fatalError("NOT_IMPLEMENTED: http.services")
    }

    /// A typed value that middleware attached.
    public func attribute<T: Sendable>(_ type: T.Type) -> T? {
        fatalError("NOT_IMPLEMENTED: http.attribute")
    }

    /// Attaches a typed value for the handlers after this point.
    public mutating func setAttribute<T: Sendable>(_ value: T) {
        fatalError("NOT_IMPLEMENTED: http.setAttribute")
    }

    /// Runs code after the response is sent.
    public func onFinish(_ callback: @escaping @Sendable () async -> Void) {
        fatalError("NOT_IMPLEMENTED: http.onFinish")
    }

    /// Runs the onFinish callbacks.
    public func finish() async {
        fatalError("NOT_IMPLEMENTED: http.finish")
    }
}

/// An HTTP response with its queued cookies, flash data and typed attributes.
public struct Response: Sendable {
    // stored properties

    /// Builds a response.
    public init(status: HTTPResponse.Status, headers: HTTPFields, body: [UInt8]) {
        fatalError("NOT_IMPLEMENTED: http.makeResponse")
    }

    /// The status.
    public var status: HTTPResponse.Status {
        fatalError("NOT_IMPLEMENTED: http.status")
    }

    /// The headers.
    public var headers: HTTPFields {
        fatalError("NOT_IMPLEMENTED: http.responseHeaders")
    }

    /// The body bytes.
    public var body: [UInt8] {
        fatalError("NOT_IMPLEMENTED: http.responseBody")
    }

    /// A plain text response.
    public static func text(_ text: String) -> Response {
        fatalError("NOT_IMPLEMENTED: http.text")
    }

    /// An HTML response.
    public static func html(_ html: String) -> Response {
        fatalError("NOT_IMPLEMENTED: http.html")
    }

    /// A JSON response.
    public static func json<T: Encodable>(_ value: T) throws -> Response {
        fatalError("NOT_IMPLEMENTED: http.json")
    }

    /// A JSON response for a new resource.
    public static func created<T: Encodable>(_ value: T) throws -> Response {
        fatalError("NOT_IMPLEMENTED: http.created")
    }

    /// An empty response.
    public static func noContent() -> Response {
        fatalError("NOT_IMPLEMENTED: http.noContent")
    }

    /// A redirect.
    public static func redirect(to location: String) -> Response {
        fatalError("NOT_IMPLEMENTED: http.redirect")
    }

    /// A redirect to the previous page.
    public static func back(from request: Request) -> Response {
        fatalError("NOT_IMPLEMENTED: http.back")
    }

    /// A copy with another status.
    public func withStatus(_ status: HTTPResponse.Status) -> Response {
        fatalError("NOT_IMPLEMENTED: http.withStatus")
    }

    /// A copy with a header set.
    public func withHeader(_ name: String, _ value: String) -> Response {
        fatalError("NOT_IMPLEMENTED: http.withHeader")
    }

    /// A copy with another body.
    public func withBody(_ body: [UInt8], contentType: String) -> Response {
        fatalError("NOT_IMPLEMENTED: http.withBody")
    }

    /// A copy that queues a cookie.
    public func withCookie(_ cookie: Cookie) -> Response {
        fatalError("NOT_IMPLEMENTED: http.withCookie")
    }

    /// A copy that flashes a value to the session.
    public func with(_ key: String, _ value: JSONValue) -> Response {
        fatalError("NOT_IMPLEMENTED: http.with")
    }

    /// The queued cookies.
    public var cookies: [Cookie] {
        fatalError("NOT_IMPLEMENTED: http.responseCookies")
    }

    /// The values to flash.
    public var flash: [String: JSONValue] {
        fatalError("NOT_IMPLEMENTED: http.flash")
    }

    /// A copy with a typed value attached (for example a view to render).
    public func withAttribute<T: Sendable>(_ value: T) -> Response {
        fatalError("NOT_IMPLEMENTED: http.withAttribute")
    }

    /// A typed value that is attached.
    public func attribute<T: Sendable>(_ type: T.Type) -> T? {
        fatalError("NOT_IMPLEMENTED: http.responseAttribute")
    }

    /// A copy without the typed value.
    public func withoutAttribute<T: Sendable>(_ type: T.Type) -> Response {
        fatalError("NOT_IMPLEMENTED: http.withoutAttribute")
    }
}

extension Cookie {

    /// The Set-Cookie header value.
    public var headerValue: String {
        fatalError("NOT_IMPLEMENTED: http.cookieHeader")
    }

    /// A cookie that deletes name in the browser.
    public static func forget(_ name: String) -> Cookie {
        fatalError("NOT_IMPLEMENTED: http.forgetCookie")
    }
}
