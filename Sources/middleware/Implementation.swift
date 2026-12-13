import LaraswiftConfig
import LaraswiftHttp

/// Adds safe default security headers.
public struct SecurityHeaders: Middleware, Sendable {
    // stored properties

    /// The security headers middleware.
    public init() {
        fatalError("NOT_IMPLEMENTED: middleware.makeSecurityHeaders")
    }

    /// Adds the headers.
    public func handle(_ request: Request, next: Next) async throws -> Response {
        fatalError("NOT_IMPLEMENTED: middleware.securityHeaders")
    }
}

/// Uses the X-Forwarded-* headers of trusted proxies.
public struct TrustProxies: Middleware, Sendable {
    // stored properties

    /// Trusts proxies by IP address, CIDR range or "*".
    public init(proxies: [String]) {
        fatalError("NOT_IMPLEMENTED: middleware.makeTrustProxies")
    }

    /// Applies forwarded values from a trusted proxy.
    public func handle(_ request: Request, next: Next) async throws -> Response {
        fatalError("NOT_IMPLEMENTED: middleware.trustProxies")
    }
}

/// Rejects requests for hosts that the app does not serve.
public struct TrustHosts: Middleware, Sendable {
    // stored properties

    /// Trusts these host names; "*.example.com" also matches subdomains.
    public init(hosts: [String]) {
        fatalError("NOT_IMPLEMENTED: middleware.makeTrustHosts")
    }

    /// Checks the Host.
    public func handle(_ request: Request, next: Next) async throws -> Response {
        fatalError("NOT_IMPLEMENTED: middleware.trustHosts")
    }
}

/// Answers CORS preflight requests and adds CORS headers.
public struct HandleCors: Middleware, Sendable {
    // stored properties

    /// CORS with Laravel's config/cors.php settings.
    public init(config: CorsConfig) {
        fatalError("NOT_IMPLEMENTED: middleware.makeHandleCors")
    }

    /// Adds CORS headers.
    public func handle(_ request: Request, next: Next) async throws -> Response {
        fatalError("NOT_IMPLEMENTED: middleware.handleCors")
    }
}

/// Lets an HTML form send PUT, PATCH and DELETE.
public struct SpoofMethod: Middleware, Sendable {
    // stored properties

    /// The method spoofing middleware.
    public init() {
        fatalError("NOT_IMPLEMENTED: middleware.makeSpoofMethod")
    }

    /// Changes the method of a form POST.
    public func handle(_ request: Request, next: Next) async throws -> Response {
        fatalError("NOT_IMPLEMENTED: middleware.spoofMethod")
    }
}

/// Trims the string input values.
public struct TrimStrings: Middleware, Sendable {
    // stored properties

    /// Trims all input strings except the given fields.
    public init(except: [String]) {
        fatalError("NOT_IMPLEMENTED: middleware.makeTrimStrings")
    }

    /// Trims the input.
    public func handle(_ request: Request, next: Next) async throws -> Response {
        fatalError("NOT_IMPLEMENTED: middleware.trimStrings")
    }
}

/// Changes empty string input values to null.
public struct ConvertEmptyStringsToNull: Middleware, Sendable {
    // stored properties

    /// The empty string middleware.
    public init() {
        fatalError("NOT_IMPLEMENTED: middleware.makeConvertEmptyStringsToNull")
    }

    /// Converts empty strings.
    public func handle(_ request: Request, next: Next) async throws -> Response {
        fatalError("NOT_IMPLEMENTED: middleware.convertEmptyStrings")
    }
}
