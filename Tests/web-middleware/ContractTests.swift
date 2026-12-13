// Contract tests for web-middleware.

import Foundation
import Testing
import LaraswiftClock
import LaraswiftConfig
import LaraswiftEncryption
import LaraswiftHttp
import LaraswiftSession
@testable import LaraswiftWebMiddleware

// MARK: - Helpers

/// Records the requests that reach the handler.
actor Recorder {
    private(set) var requests: [Request] = []
    func record(_ request: Request) { requests.append(request) }
    var last: Request? { requests.last }
    var count: Int { requests.count }
}

struct TestFailure: Error, Equatable {}

func makeEncrypter(key: EncryptionKey = .generate(), previous: [EncryptionKey] = []) -> Encrypter {
    Encrypter(key: key, cipher: .aes256CBC, previousKeys: previous)
}

func makeRequest(
    _ method: HTTPRequest.Method = .get,
    _ uri: String = "/",
    headers: HTTPFields = [:],
    body: String = "",
    cookies: [String: String] = [:]
) -> Request {
    var request = Request(method: method, uri: uri, headers: headers, body: Array(body.utf8), services: Services())
    if !cookies.isEmpty { request.cookies = cookies }
    return request
}

func recordingNext(
    _ recorder: Recorder,
    respond: @escaping @Sendable (Request) throws -> Response = { _ in Response.text("ok") }
) -> Next {
    { request in
        await recorder.record(request)
        return try respond(request)
    }
}

/// Encrypts a value in Laravel's v2 cookie format with the given key.
func laravelCookie(_ value: String, name: String, encrypter: Encrypter, key: EncryptionKey) -> String {
    encrypter.encryptString(hmacSHA1(name + "v2", key: key.bytes) + "|" + value)
}

func field(_ name: String) -> HTTPField.Name { HTTPField.Name(name)! }

let start = Date(timeIntervalSince1970: 1_700_000_000)

// MARK: - EncryptCookies

@Suite("web-middleware.makeEncryptCookies")
struct MakeEncryptCookiesContract {
    @Test("never encrypts the names in except")
    func neverEncryptsTheNamesInExcept() async throws {
        let encrypter = makeEncrypter()
        let middleware = EncryptCookies(encrypter: encrypter, except: ["plain"])
        let recorder = Recorder()
        let response = try await middleware.handle(
            makeRequest(cookies: ["plain": "raw-value"]),
            next: recordingNext(recorder) { _ in
                Response.text("ok")
                    .withCookie(Cookie(name: "plain", value: "out"))
                    .withCookie(Cookie(name: "secret", value: "hidden"))
            }
        )
        #expect(await recorder.last?.cookie("plain") == "raw-value")
        #expect(response.cookies.first { $0.name == "plain" }?.value == "out")
        let secret = try #require(response.cookies.first { $0.name == "secret" })
        #expect(secret.value != "hidden")
    }
}

@Suite("web-middleware.encryptCookies")
struct EncryptCookiesContract {
    @Test("replaces each request cookie by its decrypted value when the payload decrypts and starts with the Laravel v2 prefix: hex HMAC-SHA1 of name + \"v2\" with the key bytes, then |")
    func replacesEachRequestCookieByItsDecryptedValueWhenThePayloadDe() async throws {
        let oldKey = EncryptionKey.generate()
        let newKey = EncryptionKey.generate()
        let encrypter = makeEncrypter(key: newKey, previous: [oldKey])
        let oldEncrypter = makeEncrypter(key: oldKey)
        let middleware = EncryptCookies(encrypter: encrypter, except: [])
        let recorder = Recorder()
        _ = try await middleware.handle(
            makeRequest(cookies: [
                "theme": laravelCookie("dark", name: "theme", encrypter: encrypter, key: newKey),
                "lang": laravelCookie("nl|be", name: "lang", encrypter: oldEncrypter, key: oldKey),
            ]),
            next: recordingNext(recorder)
        )
        let seen = try #require(await recorder.last)
        #expect(seen.cookie("theme") == "dark")
        #expect(seen.cookie("lang") == "nl|be")
    }

    @Test("removes request cookies that do not decrypt or have a wrong prefix")
    func removesRequestCookiesThatDoNotDecryptOrHaveAWrongPrefix() async throws {
        let key = EncryptionKey.generate()
        let encrypter = makeEncrypter(key: key)
        let middleware = EncryptCookies(encrypter: encrypter, except: [])
        let recorder = Recorder()
        _ = try await middleware.handle(
            makeRequest(cookies: [
                "garbage": "not-a-payload",
                "noprefix": encrypter.encryptString("value"),
                "swapped": laravelCookie("value", name: "other", encrypter: encrypter, key: key),
                "good": laravelCookie("value", name: "good", encrypter: encrypter, key: key),
            ]),
            next: recordingNext(recorder)
        )
        let seen = try #require(await recorder.last)
        #expect(seen.cookies == ["good": "value"])
    }

    @Test("encrypts each response cookie value as encryptString(prefix + value), so Laravel can read it")
    func encryptsEachResponseCookieValueAsEncryptstringPrefixValueSoL() async throws {
        let key = EncryptionKey.generate()
        let encrypter = makeEncrypter(key: key)
        let middleware = EncryptCookies(encrypter: encrypter, except: [])
        let response = try await middleware.handle(
            makeRequest(),
            next: recordingNext(Recorder()) { _ in
                Response.text("ok")
                    .withCookie(Cookie(name: "theme", value: "dark", path: "/app", httpOnly: false))
                    .withCookie(Cookie.forget("gone"))
            }
        )
        let theme = try #require(response.cookies.first { $0.name == "theme" })
        let plain = try encrypter.decryptString(theme.value)
        #expect(plain == hmacSHA1("themev2", key: key.bytes) + "|dark")
        #expect(theme.path == "/app")
        #expect(theme.httpOnly == false)
        #expect(response.cookies.count == 2)
        #expect(response.cookies.first { $0.name == "gone" }?.value == "")
    }
}

// MARK: - StartSession

@Suite("web-middleware.makeStartSession")
struct MakeStartSessionContract {
    @Test("uses config.cookie as the cookie name")
    func usesConfigCookieAsTheCookieName() async throws {
        let clock = TestClock(start)
        let store = MemorySessionStore(clock: clock)
        var config = SessionConfig()
        config.cookie = "my_app_session"
        let middleware = StartSession(store: store, config: config, clock: clock)
        let first = try await middleware.handle(makeRequest(), next: recordingNext(Recorder()) { request in
            request.session.put("user", "ada")
            return Response.text("ok")
        })
        let cookie = try #require(first.cookies.first)
        #expect(cookie.name == "my_app_session")

        let recorder = Recorder()
        _ = try await middleware.handle(
            makeRequest(cookies: ["laraswift_session": "wrong", "my_app_session": cookie.value]),
            next: recordingNext(recorder)
        )
        let seen = try #require(await recorder.last)
        #expect(seen.session.get("user") == "ada")
    }
}

@Suite("web-middleware.startSession")
struct StartSessionContract {
    @Test("reads the record with the cookie value as the token and attaches a Session (a new one when there is no valid record)")
    func readsTheRecordWithTheCookieValueAsTheTokenAndAttachesASessio() async throws {
        let clock = TestClock(start)
        let store = MemorySessionStore(clock: clock)
        let token = try await store.write(SessionRecord(id: "abc", data: ["name": "ada"], expiresAt: start.addingTimeInterval(3600)))
        let middleware = StartSession(store: store, config: SessionConfig(), clock: clock)

        let recorder = Recorder()
        _ = try await middleware.handle(makeRequest(cookies: ["laraswift_session": token]), next: recordingNext(recorder))
        let known = try #require(await recorder.last?.attribute(Session.self))
        #expect(known.get("name") == "ada")

        _ = try await middleware.handle(makeRequest(cookies: ["laraswift_session": "unknown"]), next: recordingNext(recorder))
        let fresh = try #require(await recorder.last?.attribute(Session.self))
        #expect(fresh.get("name") == nil)
        #expect(fresh.id != known.id)

        _ = try await middleware.handle(makeRequest(), next: recordingNext(recorder))
        let none = try #require(await recorder.last?.attribute(Session.self))
        #expect(none.get("name") == nil)
    }

    @Test("puts the response flash values into the session as flash data")
    func putsTheResponseFlashValuesIntoTheSessionAsFlashData() async throws {
        let clock = TestClock(start)
        let store = MemorySessionStore(clock: clock)
        let middleware = StartSession(store: store, config: SessionConfig(), clock: clock)
        let first = try await middleware.handle(makeRequest(.post, "/save"), next: recordingNext(Recorder()) { _ in
            Response.redirect(to: "/").with("status", "Saved!")
        })
        let token = try #require(first.cookies.first?.value)

        // The handler reads the value: the session ages the flash data when the request ends.
        let second = try await middleware.handle(makeRequest(cookies: ["laraswift_session": token])) { request in
            Response.text(request.session.get("status")?.stringValue ?? "none")
        }
        #expect(String(decoding: second.body, as: UTF8.self) == "Saved!")

        // Flash data lives for one more request only.
        let secondToken = try #require(second.cookies.first?.value)
        let third = try await middleware.handle(makeRequest(cookies: ["laraswift_session": secondToken])) { request in
            Response.text(request.session.get("status")?.stringValue ?? "none")
        }
        #expect(String(decoding: third.body, as: UTF8.self) == "none")
    }

    @Test("saves the record with expiresAt = clock.now() + config.lifetime minutes and queues the session cookie with the token and the config path, domain, secure, httpOnly and sameSite")
    func savesTheRecordWithExpiresatClockNowConfigLifetimeMinutesAndQ() async throws {
        let clock = TestClock(start)
        let encrypter = makeEncrypter()
        let store = CookieSessionStore(encrypter: encrypter, clock: clock)
        var config = SessionConfig()
        config.lifetime = 30
        config.path = "/app"
        config.domain = "example.com"
        config.secure = true
        config.httpOnly = false
        config.sameSite = "strict"
        let middleware = StartSession(store: store, config: config, clock: clock)
        let response = try await middleware.handle(makeRequest(), next: recordingNext(Recorder()) { request in
            request.session.put("cart", 3)
            return Response.text("ok")
        })
        let cookie = try #require(response.cookies.first)
        let expected = start.addingTimeInterval(30 * 60)
        #expect(cookie.name == "laraswift_session")
        #expect(cookie.expires == expected)
        #expect(cookie.path == "/app")
        #expect(cookie.domain == "example.com")
        #expect(cookie.secure == true)
        #expect(cookie.httpOnly == false)
        #expect(cookie.sameSite == .strict)

        let record = try #require(try await store.read(cookie.value))
        #expect(record.expiresAt == expected)
        #expect(Session(record: record).get("cart") == 3)
    }

    @Test("makes a browser-session cookie (no expiry) when config.expireOnClose is true")
    func makesABrowserSessionCookieNoExpiryWhenConfigExpireoncloseIsT() async throws {
        let clock = TestClock(start)
        var config = SessionConfig()
        config.expireOnClose = true
        let middleware = StartSession(store: MemorySessionStore(clock: clock), config: config, clock: clock)
        let response = try await middleware.handle(makeRequest(), next: recordingNext(Recorder()))
        let cookie = try #require(response.cookies.first)
        #expect(cookie.expires == nil)
        #expect(cookie.maxAge == nil)
        #expect(cookie.secure == false)
        #expect(cookie.sameSite == .lax)
    }

    @Test("also saves the session when next throws, then throws the error again")
    func alsoSavesTheSessionWhenNextThrowsThenThrowsTheErrorAgain() async throws {
        let clock = TestClock(start)
        let store = MemorySessionStore(clock: clock)
        let token = try await store.write(SessionRecord(id: "keep", data: [:], expiresAt: start.addingTimeInterval(60)))
        let middleware = StartSession(store: store, config: SessionConfig(), clock: clock)
        await #expect(throws: TestFailure()) {
            _ = try await middleware.handle(makeRequest(cookies: ["laraswift_session": token]), next: { request in
                request.session.put("step", "before-error")
                throw TestFailure()
            })
        }
        let record = try #require(try await store.read(token))
        #expect(Session(record: record).get("step") == "before-error")
        #expect(record.expiresAt == start.addingTimeInterval(120 * 60))
    }
}

// MARK: - ValidateCSRFToken

/// Runs a request through StartSession and then ValidateCSRFToken, as the web group does.
struct CSRFHarness {
    let clock = TestClock(start)
    let encrypter: Encrypter
    let store: MemorySessionStore
    let session: StartSession
    let csrf: ValidateCSRFToken

    init(except: [String] = []) {
        encrypter = makeEncrypter()
        store = MemorySessionStore(clock: clock)
        session = StartSession(store: store, config: SessionConfig(), clock: clock)
        csrf = ValidateCSRFToken(encrypter: encrypter, except: except)
    }

    /// Makes a stored session and returns its cookie token and CSRF token.
    func startSession() async throws -> (cookie: String, token: String) {
        let fresh = Session(record: nil)
        let csrfToken = fresh.token
        let cookie = try await store.write(fresh.record(expiresAt: start.addingTimeInterval(3600)))
        return (cookie, csrfToken)
    }

    func run(_ request: Request, recorder: Recorder) async throws -> Response {
        let csrf = self.csrf
        let next = recordingNext(recorder)
        return try await session.handle(request) { request in
            try await csrf.handle(request, next: next)
        }
    }
}

@Suite("web-middleware.makeValidateCSRFToken")
struct MakeValidateCSRFTokenContract {
    @Test("matches except against the path without the first /")
    func matchesExceptAgainstThePathWithoutTheFirst() async throws {
        let harness = CSRFHarness(except: ["webhooks/*", "/stripe", "exact"])
        let recorder = Recorder()
        _ = try await harness.run(makeRequest(.post, "/webhooks/github"), recorder: recorder)
        _ = try await harness.run(makeRequest(.post, "/stripe"), recorder: recorder)
        _ = try await harness.run(makeRequest(.post, "/exact?x=1"), recorder: recorder)
        #expect(await recorder.count == 3)
        await #expect(throws: HTTPError.self) {
            _ = try await harness.run(makeRequest(.post, "/exact/more"), recorder: recorder)
        }
        await #expect(throws: HTTPError.self) {
            _ = try await harness.run(makeRequest(.post, "/api/webhooks/github"), recorder: recorder)
        }
        #expect(await recorder.count == 3)
    }
}

@Suite("web-middleware.validateCSRF")
struct ValidateCSRFContract {
    @Test("calls next for GET, HEAD and OPTIONS requests, for paths in except, and when Sec-Fetch-Site is same-origin")
    func callsNextForGetHeadAndOptionsRequestsForPathsInExceptAndWhen() async throws {
        let harness = CSRFHarness(except: ["webhooks/*"])
        let recorder = Recorder()
        for method in [HTTPRequest.Method.get, .head, .options] {
            _ = try await harness.run(makeRequest(method, "/form"), recorder: recorder)
        }
        _ = try await harness.run(makeRequest(.post, "/webhooks/stripe"), recorder: recorder)
        _ = try await harness.run(makeRequest(.post, "/form", headers: [field("Sec-Fetch-Site"): "same-origin"]), recorder: recorder)
        #expect(await recorder.count == 5)

        await #expect(throws: HTTPError.self) {
            _ = try await harness.run(makeRequest(.post, "/form", headers: [field("Sec-Fetch-Site"): "cross-site"]), recorder: recorder)
        }
        // Reading methods pass even without a session.
        let csrf = ValidateCSRFToken(encrypter: harness.encrypter, except: [])
        _ = try await csrf.handle(makeRequest(.get, "/"), next: recordingNext(recorder))
        #expect(await recorder.count == 6)
    }

    @Test("calls next when the _token input, the X-CSRF-TOKEN header or the decrypted X-XSRF-TOKEN header equals the session token (constant-time compare)")
    func callsNextWhenTheTokenInputTheXCsrfTokenHeaderOrTheDecryptedX() async throws {
        let harness = CSRFHarness()
        let (cookie, token) = try await harness.startSession()
        let cookies = ["laraswift_session": cookie]
        let recorder = Recorder()

        _ = try await harness.run(makeRequest(
            .post, "/form",
            headers: [.contentType: "application/x-www-form-urlencoded"],
            body: "_token=\(token)&name=ada",
            cookies: cookies
        ), recorder: recorder)
        _ = try await harness.run(makeRequest(.put, "/form", headers: [field("X-CSRF-TOKEN"): token], cookies: cookies), recorder: recorder)
        let key = try #require(harness.encrypter.allKeys.first)
        let xsrf = laravelCookie(token, name: "XSRF-TOKEN", encrypter: harness.encrypter, key: key)
        _ = try await harness.run(makeRequest(.delete, "/form", headers: [field("X-XSRF-TOKEN"): xsrf], cookies: cookies), recorder: recorder)
        #expect(await recorder.count == 3)

        // A plain (not encrypted) X-XSRF-TOKEN header does not pass.
        await #expect(throws: HTTPError.self) {
            _ = try await harness.run(makeRequest(.post, "/form", headers: [field("X-XSRF-TOKEN"): token], cookies: cookies), recorder: recorder)
        }
    }

    @Test("throws HTTPError 419 \"CSRF token mismatch.\" otherwise")
    func throwsHttperror419CsrfTokenMismatchOtherwise() async throws {
        let harness = CSRFHarness()
        let (cookie, _) = try await harness.startSession()
        let recorder = Recorder()
        let expected = HTTPError(status: HTTPResponse.Status(code: 419), message: "CSRF token mismatch.")

        await #expect(throws: expected) {
            _ = try await harness.run(makeRequest(.post, "/form", headers: [field("X-CSRF-TOKEN"): "wrong"], cookies: ["laraswift_session": cookie]), recorder: recorder)
        }
        await #expect(throws: expected) {
            _ = try await harness.run(makeRequest(.patch, "/form"), recorder: recorder)
        }
        // Without a session (StartSession did not run) a write request fails too.
        let csrf = ValidateCSRFToken(encrypter: harness.encrypter, except: [])
        await #expect(throws: expected) {
            _ = try await csrf.handle(makeRequest(.post, "/form", headers: [field("X-CSRF-TOKEN"): "anything"]), next: recordingNext(recorder))
        }
        #expect(await recorder.count == 0)
    }

    @Test("queues an XSRF-TOKEN cookie with the session token that JavaScript can read (httpOnly false)")
    func queuesAnXsrfTokenCookieWithTheSessionTokenThatJavascriptCanR() async throws {
        let harness = CSRFHarness()
        let (cookie, token) = try await harness.startSession()
        let response = try await harness.run(makeRequest(.get, "/", cookies: ["laraswift_session": cookie]), recorder: Recorder())
        let xsrf = try #require(response.cookies.first { $0.name == "XSRF-TOKEN" })
        #expect(xsrf.value == token)
        #expect(xsrf.httpOnly == false)

        // Through EncryptCookies the value is a v2 payload that the next request can send back.
        let encryptCookies = EncryptCookies(encrypter: harness.encrypter, except: [])
        let session = harness.session
        let csrf = harness.csrf
        let encrypted = try await encryptCookies.handle(makeRequest(.get, "/", cookies: ["laraswift_session": harness.encrypter.encryptString("x")])) { request in
            try await session.handle(request) { request in
                try await csrf.handle(request, next: recordingNext(Recorder()))
            }
        }
        let header = try #require(encrypted.cookies.first { $0.name == "XSRF-TOKEN" }?.value)
        let sessionCookie = try #require(encrypted.cookies.first { $0.name == "laraswift_session" }?.value)
        let recorder = Recorder()
        _ = try await encryptCookies.handle(makeRequest(.post, "/form", headers: [field("X-XSRF-TOKEN"): header], cookies: ["laraswift_session": sessionCookie])) { request in
            try await session.handle(request) { request in
                try await csrf.handle(request, next: recordingNext(recorder))
            }
        }
        #expect(await recorder.count == 1)
    }
}
