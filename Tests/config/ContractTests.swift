// Contract tests for config. Turn each disabled ("todo") test into a real one before you implement.

import Testing
@testable import LaraswiftConfig

@Suite("config.load")
struct LoadContract {
    @Test("uses the default of each field when its key is missing or empty", .disabled("todo"))
    func usesTheDefaultOfEachFieldWhenItsKeyIsMissingOrEmpty() async throws {}

    @Test("reads every key before it fails, and reports each invalid value in ConfigError.issues with the key name", .disabled("todo"))
    func readsEveryKeyBeforeItFailsAndReportsEachInvalidValueInConfig() async throws {}

    @Test("reports a missing APP_KEY with the issue \"APP_KEY is not set. Run key:generate.\"", .disabled("todo"))
    func reportsAMissingAppKeyWithTheIssueAppKeyIsNotSetRunKeyGenerat() async throws {}

    @Test("rejects an unknown APP_CIPHER, SESSION_DRIVER, SESSION_SAME_SITE or LOG_LEVEL, a port outside 1-65535 and BCRYPT_ROUNDS outside 4-31", .disabled("todo"))
    func rejectsAnUnknownAppCipherSessionDriverSessionSameSiteOrLogLe() async throws {}

    @Test("sets SessionConfig.cookie from APP_NAME as Laravel does (\"My App\" gives \"my_app_session\") when SESSION_COOKIE is missing, and ViewConfig.cache to not debug when VIEW_CACHE is missing", .disabled("todo"))
    func setsSessionconfigCookieFromAppNameAsLaravelDoesMyAppGivesMyA() async throws {}
}
