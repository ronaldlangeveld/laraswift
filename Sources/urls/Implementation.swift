import Foundation
import LaraswiftClock
import LaraswiftEncryption
import LaraswiftHttp
import LaraswiftRouting

/// Makes absolute URLs for paths and named routes, and signs them.
public struct URLGenerator: Sendable {
    /// Named routes. When two routes have the same name, the first one wins.
    private let named: [String: Route]
    /// The base URL without a trailing "/".
    private let baseURL: String
    private let keys: [EncryptionKey]
    private let clock: any WallClock

    /// A generator for a route table.
    public init(routes: [Route], baseURL: String, keys: [EncryptionKey], clock: any WallClock) {
        var named: [String: Route] = [:]
        for route in routes {
            if let name = route.name, named[name] == nil {
                named[name] = route
            }
        }
        self.named = named
        var base = baseURL
        while base.hasSuffix("/") { base.removeLast() }
        self.baseURL = base
        self.keys = keys
        self.clock = clock
    }

    /// An absolute URL for a path.
    public func to(_ path: String) -> String {
        if URLText.isAbsolute(path) { return path }
        var trimmed = Substring(path)
        while trimmed.hasPrefix("/") { trimmed.removeFirst() }
        if trimmed.isEmpty { return baseURL }
        return baseURL + "/" + trimmed
    }

    /// The URL of a named route without parameters.
    public func route(_ name: String) throws(RouteURLError) -> String {
        try route(name, [:])
    }

    /// The URL of a named route.
    public func route(_ name: String, _ parameters: [String: String]) throws(RouteURLError) -> String {
        guard let route = named[name] else { throw .unknownRoute(name: name) }
        var remaining = parameters
        var path = ""
        var current: String?
        for character in route.path {
            if character == "{" {
                current = ""
            } else if character == "}", let parameter = current {
                guard let value = remaining.removeValue(forKey: parameter) else {
                    throw .missingParameter(route: name, parameter: parameter)
                }
                path += URLText.encode(value)
                current = nil
            } else if current != nil {
                current?.append(character)
            } else {
                path.append(character)
            }
        }
        let query = URLText.query(remaining)
        return to(path) + (query.isEmpty ? "" : "?" + query)
    }

    /// A signed URL of a named route.
    public func signedRoute(_ name: String, _ parameters: [String: String]) throws(RouteURLError) -> String {
        var parameters = parameters
        parameters.removeValue(forKey: "signature")
        let url = try route(name, parameters)
        let signature = hmacSHA256(url, key: Array((keys.first?.text ?? "").utf8))
        let separator = url.contains("?") ? "&" : "?"
        return url + separator + "signature=" + URLText.encode(signature)
    }

    /// A signed URL that expires.
    public func temporarySignedRoute(_ name: String, expiresAt: Date, _ parameters: [String: String]) throws(RouteURLError) -> String {
        var parameters = parameters
        parameters["expires"] = String(Int(expiresAt.timeIntervalSince1970.rounded(.down)))
        return try signedRoute(name, parameters)
    }

    /// Checks the signature of a request.
    public func hasValidSignature(_ request: Request) -> Bool {
        let full = request.fullURL
        let base: Substring
        let rawQuery: Substring
        if let mark = full.firstIndex(of: "?") {
            base = full[..<mark]
            rawQuery = full[full.index(after: mark)...]
        } else {
            base = full[...]
            rawQuery = ""
        }

        var signature: String?
        var expires: String?
        var items: [(key: String, raw: Substring)] = []
        for item in rawQuery.split(separator: "&", omittingEmptySubsequences: true) {
            let rawKey = item.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
            let key = URLText.decode(rawKey)
            let value = item.contains("=") ? URLText.decode(item[item.index(after: item.firstIndex(of: "=")!)...]) : ""
            if key == "signature" {
                signature = value
                continue
            }
            if key == "expires" { expires = value }
            items.append((key, item))
        }
        guard let signature, !signature.isEmpty else { return false }

        if let expires {
            guard let seconds = Double(expires), seconds.isFinite else { return false }
            if seconds < clock.now().timeIntervalSince1970 { return false }
        }

        // A stable sort keeps the order of items with the same key.
        let sorted = items.enumerated()
            .sorted { $0.element.key == $1.element.key ? $0.offset < $1.offset : $0.element.key < $1.element.key }
            .map { String($0.element.raw) }
        let query = sorted.joined(separator: "&")
        let original = String(base) + (query.isEmpty ? "" : "?" + query)

        var valid = false
        for key in keys {
            let expected = hmacSHA256(original, key: Array(key.text.utf8))
            // Check every key, so the time does not tell which key matched.
            if constantTimeEquals(expected, signature) { valid = true }
        }
        return valid
    }
}

extension Request {

    /// The URL generator of the app.
    public var urls: URLGenerator {
        services.require(URLGenerator.self)
    }
}

/// Middleware that rejects requests with an invalid or expired signature (Laravel signed).
public struct ValidateSignature: Middleware, Sendable {

    /// The signed-URL middleware.
    public init() {}

    /// Rejects requests without a valid signature.
    public func handle(_ request: Request, next: Next) async throws -> Response {
        guard request.urls.hasValidSignature(request) else {
            throw HTTPError(status: .forbidden, message: "Invalid signature.")
        }
        return try await next(request)
    }
}
