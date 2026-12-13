import LaraswiftClock
import LaraswiftConfig
import LaraswiftEncryption
import LaraswiftHttp
import LaraswiftSession

/// Decrypts request cookies and encrypts response cookies in Laravel's format.
public struct EncryptCookies: Middleware, Sendable {
    // stored properties

    /// Cookie encryption for all cookies except the given names.
    public init(encrypter: Encrypter, except: [String]) {
        fatalError("NOT_IMPLEMENTED: web-middleware.makeEncryptCookies")
    }

    /// Decrypts and encrypts cookies.
    public func handle(_ request: Request, next: Next) async throws -> Response {
        fatalError("NOT_IMPLEMENTED: web-middleware.encryptCookies")
    }
}

/// Loads the session before the handler and saves it after.
public struct StartSession: Middleware, Sendable {
    // stored properties

    /// The session middleware.
    public init(store: any SessionStore, config: SessionConfig, clock: any WallClock) {
        fatalError("NOT_IMPLEMENTED: web-middleware.makeStartSession")
    }

    /// Runs the handler with a session.
    public func handle(_ request: Request, next: Next) async throws -> Response {
        fatalError("NOT_IMPLEMENTED: web-middleware.startSession")
    }
}

/// Rejects cross-site form posts.
public struct ValidateCSRFToken: Middleware, Sendable {
    // stored properties

    /// CSRF protection, except for the given path patterns ("webhooks/*").
    public init(encrypter: Encrypter, except: [String]) {
        fatalError("NOT_IMPLEMENTED: web-middleware.makeValidateCSRFToken")
    }

    /// Checks the CSRF token.
    public func handle(_ request: Request, next: Next) async throws -> Response {
        fatalError("NOT_IMPLEMENTED: web-middleware.validateCSRF")
    }
}
