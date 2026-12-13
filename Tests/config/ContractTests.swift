// Contract tests for config.

import Testing
import LaraswiftEncryption
import LaraswiftEnv
@testable import LaraswiftConfig

private let keyText = EncryptionKey.generate().text

private func load(_ values: [String: String]) throws(ConfigError) -> Config {
    try Config.load(from: Env(values))
}

private func issues(_ values: [String: String]) -> [String] {
    do {
        _ = try load(values)
        return []
    } catch {
        return error.issues
    }
}

@Suite("config.load")
struct LoadContract {
    @Test("uses the default of each field when its key is missing or empty")
    func usesTheDefaultOfEachFieldWhenItsKeyIsMissingOrEmpty() async throws {
        let config = try load(["APP_KEY": keyText, "APP_NAME": "", "SERVER_PORT": "", "SESSION_DRIVER": ""])
        #expect(config.app.name == "Laraswift")
        #expect(config.app.environment == "production")
        #expect(config.app.debug == false)
        #expect(config.app.cipher == .aes256CBC)
        #expect(config.app.key == (try EncryptionKey.parse(keyText)))
        #expect(config.server == ServerConfig())
        #expect(config.session.driver == .cookie)
        #expect(config.session.lifetime == 120)
        #expect(config.cors == CorsConfig())
        #expect(config.log == LogConfig())
        #expect(config.hashing == HashingConfig())
    }

    @Test("reads every key before it fails, and reports each invalid value in ConfigError.issues with the key name")
    func readsEveryKeyBeforeItFailsAndReportsEachInvalidValueInConfig() async throws {
        let found = issues(["APP_KEY": keyText, "APP_DEBUG": "maybe", "SERVER_PORT": "eighty", "SESSION_LIFETIME": "0"])
        #expect(found.count == 3)
        #expect(found.contains { $0.contains("APP_DEBUG") })
        #expect(found.contains { $0.contains("SERVER_PORT") })
        #expect(found.contains { $0.contains("SESSION_LIFETIME") })
    }

    @Test("reports a missing APP_KEY with the issue \"APP_KEY is not set. Run key:generate.\"")
    func reportsAMissingAppKeyWithTheIssueAppKeyIsNotSetRunKeyGenerat() async throws {
        #expect(issues([:]) == ["APP_KEY is not set. Run key:generate."])
        #expect(issues(["APP_KEY": "too-short"]).first?.hasPrefix("APP_KEY is invalid") == true)
    }

    @Test("rejects an unknown APP_CIPHER, SESSION_DRIVER, SESSION_SAME_SITE or LOG_LEVEL, a port outside 1-65535 and BCRYPT_ROUNDS outside 4-31")
    func rejectsAnUnknownAppCipherSessionDriverSessionSameSiteOrLogLe() async throws {
        let found = issues([
            "APP_KEY": keyText, "APP_CIPHER": "AES-128-CBC", "SESSION_DRIVER": "redis", "SESSION_SAME_SITE": "sometimes",
            "LOG_LEVEL": "loud", "SERVER_PORT": "70000", "BCRYPT_ROUNDS": "3",
        ])
        for key in ["APP_CIPHER", "SESSION_DRIVER", "SESSION_SAME_SITE", "LOG_LEVEL", "SERVER_PORT", "BCRYPT_ROUNDS"] {
            #expect(found.contains { $0.hasPrefix(key) }, "no issue for \(key)")
        }
        #expect(issues(["APP_KEY": keyText, "APP_CIPHER": "aes-256-gcm", "SERVER_PORT": "65535", "BCRYPT_ROUNDS": "31"]).isEmpty)
    }

    @Test("sets SessionConfig.cookie from APP_NAME as Laravel does (\"My App\" gives \"my_app_session\") when SESSION_COOKIE is missing, and ViewConfig.cache to not debug when VIEW_CACHE is missing")
    func setsSessionconfigCookieFromAppNameAsLaravelDoesMyAppGivesMyA() async throws {
        let debug = try load(["APP_KEY": keyText, "APP_NAME": "My App", "APP_DEBUG": "true"])
        #expect(debug.session.cookie == "my_app_session")
        #expect(debug.view.cache == false)

        let production = try load(["APP_KEY": keyText, "SESSION_COOKIE": "sid"])
        #expect(production.session.cookie == "sid")
        #expect(production.view.cache == true)
        #expect(try load(["APP_KEY": keyText, "APP_DEBUG": "true", "VIEW_CACHE": "true"]).view.cache == true)
    }
}
