// Contract tests for web-middleware. Turn each disabled ("todo") test into a real one before you implement.

import Testing
@testable import LaraswiftWebMiddleware

@Suite("web-middleware.makeEncryptCookies")
struct MakeEncryptCookiesContract {
    @Test("never encrypts the names in except", .disabled("todo"))
    func neverEncryptsTheNamesInExcept() async throws {}
}

@Suite("web-middleware.encryptCookies")
struct EncryptCookiesContract {
    @Test("replaces each request cookie by its decrypted value when the payload decrypts and starts with the Laravel v2 prefix: hex HMAC-SHA1 of name + \"v2\" with the key bytes, then |", .disabled("todo"))
    func replacesEachRequestCookieByItsDecryptedValueWhenThePayloadDe() async throws {}

    @Test("removes request cookies that do not decrypt or have a wrong prefix", .disabled("todo"))
    func removesRequestCookiesThatDoNotDecryptOrHaveAWrongPrefix() async throws {}

    @Test("encrypts each response cookie value as encryptString(prefix + value), so Laravel can read it", .disabled("todo"))
    func encryptsEachResponseCookieValueAsEncryptstringPrefixValueSoL() async throws {}
}

@Suite("web-middleware.makeStartSession")
struct MakeStartSessionContract {
    @Test("uses config.cookie as the cookie name", .disabled("todo"))
    func usesConfigCookieAsTheCookieName() async throws {}
}

@Suite("web-middleware.startSession")
struct StartSessionContract {
    @Test("reads the record with the cookie value as the token and attaches a Session (a new one when there is no valid record)", .disabled("todo"))
    func readsTheRecordWithTheCookieValueAsTheTokenAndAttachesASessio() async throws {}

    @Test("puts the response flash values into the session as flash data", .disabled("todo"))
    func putsTheResponseFlashValuesIntoTheSessionAsFlashData() async throws {}

    @Test("saves the record with expiresAt = clock.now() + config.lifetime minutes and queues the session cookie with the token and the config path, domain, secure, httpOnly and sameSite", .disabled("todo"))
    func savesTheRecordWithExpiresatClockNowConfigLifetimeMinutesAndQ() async throws {}

    @Test("makes a browser-session cookie (no expiry) when config.expireOnClose is true", .disabled("todo"))
    func makesABrowserSessionCookieNoExpiryWhenConfigExpireoncloseIsT() async throws {}

    @Test("also saves the session when next throws, then throws the error again", .disabled("todo"))
    func alsoSavesTheSessionWhenNextThrowsThenThrowsTheErrorAgain() async throws {}
}

@Suite("web-middleware.makeValidateCSRFToken")
struct MakeValidateCSRFTokenContract {
    @Test("matches except against the path without the first /", .disabled("todo"))
    func matchesExceptAgainstThePathWithoutTheFirst() async throws {}
}

@Suite("web-middleware.validateCSRF")
struct ValidateCSRFContract {
    @Test("calls next for GET, HEAD and OPTIONS requests, for paths in except, and when Sec-Fetch-Site is same-origin", .disabled("todo"))
    func callsNextForGetHeadAndOptionsRequestsForPathsInExceptAndWhen() async throws {}

    @Test("calls next when the _token input, the X-CSRF-TOKEN header or the decrypted X-XSRF-TOKEN header equals the session token (constant-time compare)", .disabled("todo"))
    func callsNextWhenTheTokenInputTheXCsrfTokenHeaderOrTheDecryptedX() async throws {}

    @Test("throws HTTPError 419 \"CSRF token mismatch.\" otherwise", .disabled("todo"))
    func throwsHttperror419CsrfTokenMismatchOtherwise() async throws {}

    @Test("queues an XSRF-TOKEN cookie with the session token that JavaScript can read (httpOnly false)", .disabled("todo"))
    func queuesAnXsrfTokenCookieWithTheSessionTokenThatJavascriptCanR() async throws {}
}
