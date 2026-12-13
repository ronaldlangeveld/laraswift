import LaraswiftEncryption
import LaraswiftEnv

extension Config {

    /// Builds the Config from an Env.
    ///
    /// Every key is read before the function fails, so one ConfigError lists all problems.
    public static func load(from env: Env) throws(ConfigError) -> Config {
        var reader = ConfigReader(env: env)

        let appName = reader.string("APP_NAME") ?? "Laraswift"
        let debug = reader.bool("APP_DEBUG") ?? false
        let key = reader.key()
        let previousKeys = reader.previousKeys()
        let cipher = reader.choice("APP_CIPHER", Cipher.allCases.map(\.rawValue)).flatMap(Cipher.init(rawValue:)) ?? .aes256CBC

        let server = ServerConfig(
            host: reader.string("SERVER_HOST") ?? "127.0.0.1",
            port: reader.int("SERVER_PORT", in: 1...65_535) ?? 8000,
            maxBodySize: reader.int("SERVER_MAX_BODY_SIZE", in: 0...Int.max) ?? 2_097_152,
            trustedProxies: env.list("TRUSTED_PROXIES") ?? [],
            trustedHosts: env.list("TRUSTED_HOSTS") ?? []
        )

        let session = SessionConfig(
            driver: reader.choice("SESSION_DRIVER", ["cookie", "memory"]).flatMap(SessionDriver.init(rawValue:)) ?? .cookie,
            lifetime: reader.int("SESSION_LIFETIME", in: 1...Int.max) ?? 120,
            expireOnClose: reader.bool("SESSION_EXPIRE_ON_CLOSE") ?? false,
            cookie: reader.string("SESSION_COOKIE") ?? sessionCookieName(for: appName),
            path: reader.string("SESSION_PATH") ?? "/",
            domain: reader.string("SESSION_DOMAIN"),
            secure: reader.bool("SESSION_SECURE_COOKIE"),
            httpOnly: reader.bool("SESSION_HTTP_ONLY") ?? true,
            sameSite: reader.choice("SESSION_SAME_SITE", ["lax", "strict", "none"]) ?? "lax"
        )

        var cors = CorsConfig()
        if let origins = env.list("CORS_ALLOWED_ORIGINS") { cors.allowedOrigins = origins }
        if let credentials = reader.bool("CORS_SUPPORTS_CREDENTIALS") { cors.supportsCredentials = credentials }

        let view = ViewConfig(
            path: reader.string("VIEW_PATH") ?? "Resources/views",
            cache: reader.bool("VIEW_CACHE") ?? !debug
        )
        let log = LogConfig(
            level: reader.choice("LOG_LEVEL", ["trace", "debug", "info", "notice", "warning", "error", "critical"]) ?? "debug"
        )
        let hashing = HashingConfig(rounds: reader.int("BCRYPT_ROUNDS", in: 4...31) ?? 12)

        guard reader.issues.isEmpty, let key else {
            throw ConfigError(issues: reader.issues)
        }
        let app = AppConfig(
            name: appName,
            environment: reader.string("APP_ENV") ?? "production",
            debug: debug,
            url: reader.string("APP_URL") ?? "http://localhost",
            key: key,
            previousKeys: previousKeys,
            cipher: cipher
        )
        return Config(app: app, server: server, session: session, cors: cors, view: view, log: log, hashing: hashing)
    }
}

/// "My App" → "my_app_session", as Laravel's Str::slug(APP_NAME, '_') . '_session'.
func sessionCookieName(for appName: String) -> String {
    var slug = ""
    var pendingSeparator = false
    for scalar in appName.lowercased().unicodeScalars {
        if scalar.isASCII, scalar.properties.isAlphabetic || ("0"..."9").contains(scalar) {
            if pendingSeparator, !slug.isEmpty { slug.append("_") }
            slug.unicodeScalars.append(scalar)
            pendingSeparator = false
        } else {
            pendingSeparator = true
        }
    }
    return (slug.isEmpty ? "laraswift" : slug) + "_session"
}

/// Reads typed values from an Env and collects one issue for each invalid value.
struct ConfigReader {
    let env: Env
    var issues: [String] = []

    /// A non-empty string, or nil.
    func string(_ key: String) -> String? {
        guard let value = env.string(key), !value.isEmpty else { return nil }
        return value
    }

    mutating func bool(_ key: String) -> Bool? {
        do {
            return try env.bool(key)
        } catch {
            issues.append("\(key) must be a boolean (true or false), not \"\(error.value)\".")
            return nil
        }
    }

    mutating func int(_ key: String, in range: ClosedRange<Int>) -> Int? {
        let value: Int?
        do {
            value = try env.int(key)
        } catch {
            issues.append("\(key) must be a whole number, not \"\(error.value)\".")
            return nil
        }
        guard let value else { return nil }
        guard range.contains(value) else {
            let upper = range.upperBound == Int.max ? "" : "-\(range.upperBound)"
            issues.append("\(key) must be in the range \(range.lowerBound)\(upper), not \(value).")
            return nil
        }
        return value
    }

    /// A value that must be one of `allowed` (compared without letter case); returns the allowed spelling.
    mutating func choice(_ key: String, _ allowed: [String]) -> String? {
        guard let value = string(key) else { return nil }
        if let match = allowed.first(where: { $0.caseInsensitiveCompare(value) == .orderedSame }) {
            return match
        }
        issues.append("\(key) must be one of \(allowed.joined(separator: ", ")), not \"\(value)\".")
        return nil
    }

    mutating func key() -> EncryptionKey? {
        guard let text = string("APP_KEY") else {
            issues.append("APP_KEY is not set. Run key:generate.")
            return nil
        }
        do {
            return try EncryptionKey.parse(text)
        } catch {
            issues.append("APP_KEY is invalid: \(error.description)")
            return nil
        }
    }

    mutating func previousKeys() -> [EncryptionKey] {
        var keys: [EncryptionKey] = []
        for (index, text) in (env.list("APP_PREVIOUS_KEYS") ?? []).enumerated() {
            do {
                keys.append(try EncryptionKey.parse(text))
            } catch {
                issues.append("APP_PREVIOUS_KEYS item \(index + 1) is invalid: \(error.description)")
            }
        }
        return keys
    }
}
