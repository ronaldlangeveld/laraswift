import Foundation
import LaraswiftClock
import LaraswiftEncryption
import LaraswiftHttp
import LaraswiftRouting

/// Makes absolute URLs for paths and named routes, and signs them.
public struct URLGenerator: Sendable {
    // stored properties

    /// A generator for a route table.
    public init(routes: [Route], baseURL: String, keys: [EncryptionKey], clock: any WallClock) {
        fatalError("NOT_IMPLEMENTED: urls.makeURLGenerator")
    }

    /// An absolute URL for a path.
    public func to(_ path: String) -> String {
        fatalError("NOT_IMPLEMENTED: urls.to")
    }

    /// The URL of a named route without parameters.
    public func route(_ name: String) throws(RouteURLError) -> String {
        fatalError("NOT_IMPLEMENTED: urls.route")
    }

    /// The URL of a named route.
    public func route(_ name: String, _ parameters: [String: String]) throws(RouteURLError) -> String {
        fatalError("NOT_IMPLEMENTED: urls.routeWithParameters")
    }

    /// A signed URL of a named route.
    public func signedRoute(_ name: String, _ parameters: [String: String]) throws(RouteURLError) -> String {
        fatalError("NOT_IMPLEMENTED: urls.signedRoute")
    }

    /// A signed URL that expires.
    public func temporarySignedRoute(_ name: String, expiresAt: Date, _ parameters: [String: String]) throws(RouteURLError) -> String {
        fatalError("NOT_IMPLEMENTED: urls.temporarySignedRoute")
    }

    /// Checks the signature of a request.
    public func hasValidSignature(_ request: Request) -> Bool {
        fatalError("NOT_IMPLEMENTED: urls.hasValidSignature")
    }
}

extension Request {

    /// The URL generator of the app.
    public var urls: URLGenerator {
        fatalError("NOT_IMPLEMENTED: urls.requestURLs")
    }
}

/// Middleware that rejects requests with an invalid or expired signature (Laravel signed).
public struct ValidateSignature: Middleware, Sendable {
    // stored properties

    /// The signed-URL middleware.
    public init() {
        fatalError("NOT_IMPLEMENTED: urls.makeValidateSignature")
    }

    /// Rejects requests without a valid signature.
    public func handle(_ request: Request, next: Next) async throws -> Response {
        fatalError("NOT_IMPLEMENTED: urls.validateSignature")
    }
}
