import LaraswiftConfig
import LaraswiftHttp

/// Adds safe default security headers.
public struct SecurityHeaders: Middleware, Sendable {
    private static let defaults: [(String, String)] = [
        ("X-Content-Type-Options", "nosniff"),
        ("X-Frame-Options", "SAMEORIGIN"),
        ("Referrer-Policy", "strict-origin-when-cross-origin"),
    ]

    /// The security headers middleware.
    public init() {}

    /// Adds the headers.
    public func handle(_ request: Request, next: Next) async throws -> Response {
        var response = try await next(request)
        for (name, value) in Self.defaults {
            guard let field = HTTPField.Name(name) else { continue }
            if response.headers[field] == nil {
                response = response.withHeader(name, value)
            }
        }
        return response
    }
}

/// Uses the X-Forwarded-* headers of trusted proxies.
public struct TrustProxies: Middleware, Sendable {
    private let trustsAll: Bool
    private let ranges: [IPRange]

    /// Trusts proxies by IP address, CIDR range or "*".
    public init(proxies: [String]) {
        let entries = proxies.map { $0.trimmingWhitespace() }.filter { !$0.isEmpty }
        trustsAll = entries.contains("*") || entries.contains("**")
        ranges = entries.compactMap(IPRange.init)
    }

    /// Applies forwarded values from a trusted proxy.
    public func handle(_ request: Request, next: Next) async throws -> Response {
        guard isTrusted(request.remoteAddress) else {
            return try await next(request)
        }
        var request = request
        if let proto = firstValue(request.header("X-Forwarded-Proto"))?.lowercased(),
           proto == "http" || proto == "https" {
            request.scheme = proto
        }
        if var host = firstValue(request.header("X-Forwarded-Host")) {
            if let port = firstValue(request.header("X-Forwarded-Port")),
               Int(port) != nil, !hasPort(host),
               !(request.scheme == "http" && port == "80"),
               !(request.scheme == "https" && port == "443") {
                host += ":" + port
            }
            request.host = host
        }
        if let client = firstValue(request.header("X-Forwarded-For")) {
            request.remoteAddress = client
        }
        return try await next(request)
    }

    private func isTrusted(_ address: String?) -> Bool {
        if trustsAll { return true }
        guard let address, let bytes = parseIPAddress(address) else { return false }
        return ranges.contains { $0.contains(bytes) }
    }
}

/// Rejects requests for hosts that the app does not serve.
public struct TrustHosts: Middleware, Sendable {
    private let hosts: [String]

    /// Trusts these host names; "*.example.com" also matches subdomains.
    public init(hosts: [String]) {
        self.hosts = hosts.map { $0.trimmingWhitespace().lowercased() }.filter { !$0.isEmpty }
    }

    /// Checks the Host.
    public func handle(_ request: Request, next: Next) async throws -> Response {
        guard hosts.isEmpty || matches(hostWithoutPort(request.host).lowercased()) else {
            try abort(.badRequest, "Invalid host.")
        }
        return try await next(request)
    }

    /// "*.example.com" matches example.com and every subdomain of it.
    private func matches(_ host: String) -> Bool {
        guard !host.isEmpty else { return false }
        return hosts.contains { pattern in
            if pattern == "*" { return true }
            if pattern.hasPrefix("*.") {
                let base = String(pattern.dropFirst(2))
                return host == base || host.hasSuffix("." + base)
            }
            return host == pattern
        }
    }
}

/// Answers CORS preflight requests and adds CORS headers.
public struct HandleCors: Middleware, Sendable {
    private let config: CorsConfig

    /// CORS with Laravel's config/cors.php settings.
    public init(config: CorsConfig) {
        self.config = config
    }

    /// Adds CORS headers.
    public func handle(_ request: Request, next: Next) async throws -> Response {
        guard let origin = request.header("Origin"), pathMatches(request.path) else {
            return try await next(request)
        }
        if request.method == .options, let requestedMethod = request.header("Access-Control-Request-Method") {
            return preflight(request, origin: origin, requestedMethod: requestedMethod)
        }
        var response = try await next(request)
        guard originIsAllowed(origin) else { return response }
        addOriginHeaders(to: &response, origin: origin)
        if !config.exposedHeaders.isEmpty {
            set(&response, "Access-Control-Expose-Headers", config.exposedHeaders.joined(separator: ", "))
        }
        return response
    }

    private func preflight(_ request: Request, origin: String, requestedMethod: String) -> Response {
        var response = Response(status: .noContent, headers: [:], body: [])
        guard originIsAllowed(origin) else { return response }
        addOriginHeaders(to: &response, origin: origin)
        let methods = config.allowedMethods.contains("*")
            ? requestedMethod.uppercased()
            : config.allowedMethods.map { $0.uppercased() }.joined(separator: ", ")
        set(&response, "Access-Control-Allow-Methods", methods)
        let headers = config.allowedHeaders.contains("*")
            ? request.header("Access-Control-Request-Headers")
            : config.allowedHeaders.joined(separator: ", ")
        if let headers, !headers.isEmpty {
            set(&response, "Access-Control-Allow-Headers", headers)
        }
        if config.maxAge > 0 {
            set(&response, "Access-Control-Max-Age", String(config.maxAge))
        }
        return response
    }

    private func addOriginHeaders(to response: inout Response, origin: String) {
        if config.allowedOrigins.contains("*") && !config.supportsCredentials {
            set(&response, "Access-Control-Allow-Origin", "*")
        } else {
            set(&response, "Access-Control-Allow-Origin", origin)
            let vary = response.headers[.vary].map { $0 + ", Origin" } ?? "Origin"
            response = response.withHeader("Vary", vary)
        }
        if config.supportsCredentials {
            set(&response, "Access-Control-Allow-Credentials", "true")
        }
    }

    private func originIsAllowed(_ origin: String) -> Bool {
        config.allowedOrigins.contains("*") || config.allowedOrigins.contains(origin)
    }

    private func pathMatches(_ path: String) -> Bool {
        let path = trimSlashes(path)
        return config.paths.contains { pattern in
            wildcardMatch(trimSlashes(pattern), path)
        }
    }

    private func set(_ response: inout Response, _ name: String, _ value: String) {
        response = response.withHeader(name, value)
    }
}

/// Lets an HTML form send PUT, PATCH and DELETE.
public struct SpoofMethod: Middleware, Sendable {
    /// The method spoofing middleware.
    public init() {}

    /// Changes the method of a form POST.
    public func handle(_ request: Request, next: Next) async throws -> Response {
        guard request.method == .post else { return try await next(request) }
        var request = request
        if let method = spoofedMethod(request) {
            request.method = method
        }
        return try await next(request)
    }

    private func spoofedMethod(_ request: Request) -> HTTPRequest.Method? {
        var value: String?
        if case .string(let text)? = request.input("_method") {
            value = text
        } else {
            value = request.header("X-HTTP-Method-Override")
        }
        switch value?.trimmingWhitespace().uppercased() {
        case "PUT": return .put
        case "PATCH": return .patch
        case "DELETE": return .delete
        default: return nil
        }
    }
}

/// Trims the string input values.
public struct TrimStrings: Middleware, Sendable {
    private let except: Set<String>

    /// Trims all input strings except the given fields.
    public init(except: [String]) {
        self.except = Set(except)
    }

    /// Trims the input.
    public func handle(_ request: Request, next: Next) async throws -> Response {
        var request = request
        request.input = transformInput(request.input, except: except) { .string($0.trimmingWhitespace()) }
        return try await next(request)
    }
}

/// Changes empty string input values to null.
public struct ConvertEmptyStringsToNull: Middleware, Sendable {
    /// The empty string middleware.
    public init() {}

    /// Converts empty strings.
    public func handle(_ request: Request, next: Next) async throws -> Response {
        var request = request
        request.input = transformInput(request.input, except: []) { $0.isEmpty ? .null : .string($0) }
        return try await next(request)
    }
}
