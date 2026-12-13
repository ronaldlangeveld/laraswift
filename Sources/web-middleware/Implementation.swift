import Foundation
import LaraswiftClock
import LaraswiftConfig
import LaraswiftEncryption
import LaraswiftHttp
import LaraswiftSession

/// Decrypts request cookies and encrypts response cookies in Laravel's format.
public struct EncryptCookies: Middleware, Sendable {
    let encrypter: Encrypter
    let except: Set<String>

    /// Cookie encryption for all cookies except the given names.
    public init(encrypter: Encrypter, except: [String]) {
        self.encrypter = encrypter
        self.except = Set(except)
    }

    /// Decrypts and encrypts cookies.
    public func handle(_ request: Request, next: Next) async throws -> Response {
        var request = request
        var decrypted: [String: String] = [:]
        for (name, value) in request.cookies {
            if except.contains(name) {
                decrypted[name] = value
            } else if let plain = CookieValuePrefix.decrypt(value, name: name, encrypter: encrypter) {
                decrypted[name] = plain
            }
        }
        request.cookies = decrypted

        var response = try await next(request)
        for cookie in response.cookies where !except.contains(cookie.name) && !cookie.value.isEmpty {
            var encrypted = cookie
            encrypted.value = CookieValuePrefix.encrypt(cookie.value, name: cookie.name, encrypter: encrypter)
            response = response.withCookie(encrypted)
        }
        return response
    }
}

/// Loads the session before the handler and saves it after.
public struct StartSession: Middleware, Sendable {
    let store: any SessionStore
    let config: SessionConfig
    let clock: any WallClock

    /// The session middleware.
    public init(store: any SessionStore, config: SessionConfig, clock: any WallClock) {
        self.store = store
        self.config = config
        self.clock = clock
    }

    /// Runs the handler with a session.
    public func handle(_ request: Request, next: Next) async throws -> Response {
        var request = request
        var record: SessionRecord?
        if let token = request.cookie(config.cookie) {
            record = try? await store.read(token)
        }
        let session = Session(record: record)
        request.setAttribute(session)

        let response: Response
        do {
            response = try await next(request)
        } catch {
            _ = try await save(session)
            throw error
        }

        for (key, value) in response.flash {
            session.flash(key, value)
        }
        let cookie = try await save(session)
        return response.withCookie(cookie)
    }

    /// Stores the session and returns the session cookie.
    private func save(_ session: Session) async throws -> Cookie {
        let expiresAt = clock.now().addingTimeInterval(TimeInterval(config.lifetime * 60))
        let token = try await store.write(session.record(expiresAt: expiresAt))
        return Cookie(
            name: config.cookie,
            value: token,
            expires: config.expireOnClose ? nil : expiresAt,
            path: config.path,
            domain: config.domain,
            secure: config.secure ?? false,
            httpOnly: config.httpOnly,
            sameSite: SameSite(configValue: config.sameSite)
        )
    }
}

/// Rejects cross-site form posts.
public struct ValidateCSRFToken: Middleware, Sendable {
    let encrypter: Encrypter
    let except: [String]

    /// CSRF protection, except for the given path patterns ("webhooks/*").
    public init(encrypter: Encrypter, except: [String]) {
        self.encrypter = encrypter
        self.except = except
    }

    /// Checks the CSRF token.
    public func handle(_ request: Request, next: Next) async throws -> Response {
        let session = request.attribute(Session.self)
        guard isReading(request) || inExceptArray(request) || isSameOrigin(request) || tokensMatch(request, session) else {
            throw HTTPError(status: HTTPResponse.Status(code: 419), message: "CSRF token mismatch.")
        }
        let response = try await next(request)
        guard let session else { return response }
        return response.withCookie(Cookie(name: "XSRF-TOKEN", value: session.token, httpOnly: false))
    }

    private func isReading(_ request: Request) -> Bool {
        [.get, .head, .options].contains(request.method)
    }

    private func inExceptArray(_ request: Request) -> Bool {
        var path = request.path
        if path.hasPrefix("/") { path.removeFirst() }
        if path.isEmpty { path = "/" }
        return except.contains { pattern in
            var pattern = pattern
            if pattern != "/", pattern.hasPrefix("/") { pattern.removeFirst() }
            return wildcardMatches(pattern, path)
        }
    }

    private func isSameOrigin(_ request: Request) -> Bool {
        request.header("Sec-Fetch-Site") == "same-origin"
    }

    private func tokensMatch(_ request: Request, _ session: Session?) -> Bool {
        guard let session else { return false }
        let expected = session.token
        guard !expected.isEmpty else { return false }
        var candidates: [String] = []
        if let input = request.string("_token") { candidates.append(input) }
        if let header = request.header("X-CSRF-TOKEN") { candidates.append(header) }
        if let header = request.header("X-XSRF-TOKEN"),
           let plain = CookieValuePrefix.decrypt(header, name: "XSRF-TOKEN", encrypter: encrypter) {
            candidates.append(plain)
        }
        return candidates.contains { constantTimeEquals($0, expected) }
    }
}

/// The Laravel v2 cookie value format: encryptString(hmacSHA1(name + "v2", key) + "|" + value).
enum CookieValuePrefix {
    static func prefix(name: String, key: EncryptionKey) -> String {
        hmacSHA1(name + "v2", key: key.bytes) + "|"
    }

    static func encrypt(_ value: String, name: String, encrypter: Encrypter) -> String {
        guard let key = encrypter.allKeys.first else { return encrypter.encryptString(value) }
        return encrypter.encryptString(prefix(name: name, key: key) + value)
    }

    /// Returns the plain value, or nil when the payload does not decrypt or has a wrong prefix.
    static func decrypt(_ payload: String, name: String, encrypter: Encrypter) -> String? {
        guard let plain = try? encrypter.decryptString(payload) else { return nil }
        for key in encrypter.allKeys {
            let prefix = prefix(name: name, key: key)
            if plain.hasPrefix(prefix) {
                return String(plain.dropFirst(prefix.count))
            }
        }
        return nil
    }
}

extension SameSite {
    /// Reads the sameSite value of the session config ("lax", "strict", "none"; other values give nil).
    init?(configValue: String) {
        switch configValue.lowercased() {
        case "lax": self = .lax
        case "strict": self = .strict
        case "none": self = .none
        default: return nil
        }
    }
}

/// Matches text against a pattern where "*" matches any run of characters, as Laravel's Str::is.
func wildcardMatches(_ pattern: String, _ text: String) -> Bool {
    if pattern == text { return true }
    let parts = pattern.split(separator: "*", omittingEmptySubsequences: false).map(String.init)
    guard parts.count > 1 else { return false }
    var rest = Substring(text)
    guard rest.hasPrefix(parts[0]) else { return false }
    rest = rest.dropFirst(parts[0].count)
    let last = parts[parts.count - 1]
    for part in parts[1..<(parts.count - 1)] where !part.isEmpty {
        guard let range = rest.range(of: part) else { return false }
        rest = rest[range.upperBound...]
    }
    return rest.count >= last.count && rest.hasSuffix(last)
}
