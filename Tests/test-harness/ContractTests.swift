// Contract tests for test-harness.

import Foundation
import LaraswiftClock
import LaraswiftConfig
import LaraswiftDatabase
import LaraswiftEnv
import LaraswiftHttp
import LaraswiftKernel
import LaraswiftRouting
import LaraswiftSql
import LaraswiftSession
import LaraswiftValidation
import LaraswiftViews
import Testing
@testable import LaraswiftTestHarness

// MARK: - Test app

/// A service that the override replaces.
struct Greeter: Sendable {
    var message: String
}

/// Adds an X-Tag header.
struct TagMiddleware: Middleware {
    var tag: String

    func handle(_ request: Request, next: Next) async throws -> Response {
        try await next(request).withHeader("X-Tag", tag)
    }
}

/// Form input with rules.
struct SignUp: Validatable {
    var email: String
    static var rules: [String: [Rule]] { ["email": [.required, .email]] }
}

/// A view engine for the tests: "pages.hello" escapes the name, other views print their data as JSON.
struct FakeEngine: ViewEngine {
    func render(_ name: String, context: ViewContext) async throws -> String {
        if name == "pages.hello" {
            let who = context.data["name"]?.stringValue ?? ""
            let escaped = who
                .replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
                .replacingOccurrences(of: "\"", with: "&quot;")
                .replacingOccurrences(of: "'", with: "&#39;")
            return "<p>Hello \(escaped)</p>"
        }
        throw ViewNotFoundError(name: name)
    }
}

private func headerValue(_ request: Request, _ name: String) -> JSONValue {
    request.header(name).map(JSONValue.string) ?? .null
}

struct HarnessApp: Package {
    let name = "harness"

    func register(_ registrar: Registrar) throws {
        registrar.service(Greeter.self) { _ in Greeter(message: "real") }
        registrar.append(TagMiddleware(tag: "app"), to: .web)
        registrar.routes { router in
            _ = router.get("/hello") { _ in try Response.view("pages.hello", ["name": "Ada & <Bob>", "team": "core"]) }
            _ = router.get("/plain") { _ in Response.text("Tom & Jerry say <hi>") }
            _ = router.get("/config") { request in
                let config = request.app.config
                return try Response.json([
                    "env": JSONValue.string(config.app.environment),
                    "debug": .bool(config.app.debug),
                    "name": .string(config.app.name),
                    "driver": .string(config.session.driver.rawValue),
                    "key": .string(request.app.services.require(Env.self).string("APP_KEY") ?? ""),
                ])
            }
            _ = router.get("/now") { request in
                let now = request.services.require((any WallClock).self).now()
                return Response.text(String(Int(now.timeIntervalSince1970)))
            }
            _ = router.get("/greet") { request in Response.text(request.services.require(Greeter.self).message) }
            _ = router.get("/set-cookie") { _ in Response.text("set").withCookie(Cookie(name: "flavor", value: "choc")) }
            _ = router.get("/read-cookie") { request in Response.text(request.cookie("flavor") ?? "none") }
            _ = router.get("/forget-cookie") { _ in Response.text("gone").withCookie(Cookie.forget("flavor")) }
            _ = router.match([.get, .post], "/headers") { request in
                try Response.json([
                    "accept": headerValue(request, "Accept"),
                    "contentType": headerValue(request, "Content-Type"),
                    "secFetchSite": headerValue(request, "Sec-Fetch-Site"),
                    "referer": headerValue(request, "Referer"),
                    "host": .string(request.host),
                    "input": request.input,
                    "body": .string(String(decoding: request.body, as: UTF8.self)),
                ])
            }
            _ = router.get("/flash") { request in
                request.session.put("visits", 1)
                return Response.redirect(to: "/hello").with("status", "Saved")
            }
            _ = router.get("/go") { _ in Response.redirect(to: "http://localhost/plain") }
            _ = router.post("/sign-up") { request in
                _ = try await request.validate(SignUp.self)
                return Response.redirect(to: "/hello")
            }
        }
        registrar.apiRoutes { router in
            _ = router.post("/sign-up") { request in
                let input = try await request.validate(SignUp.self)
                return try Response.created(["email": input.email])
            }
        }
    }
}

private func bootHarness(
    environment: [String: String] = [:],
    envFile: String = ".env",
    override: @escaping @Sendable (Registrar) throws -> Void = { _ in }
) async throws -> TestApp {
    let options = Options(app: HarnessApp(), envFile: envFile, viewEngine: { _, _, _ in FakeEngine() })
    return try await TestApp.boot(options, environment: environment, override: override)
}

/// Runs body and returns the TestFailure that it throws.
private func failure(_ body: () throws(TestFailure) -> TestResponse) -> TestFailure? {
    do {
        _ = try body()
        return nil
    } catch {
        return error
    }
}

// MARK: - Contract tests

@Suite("test-harness.bootTestApp")
struct BootTestAppContract {
    @Test("uses APP_ENV=testing, APP_DEBUG=true, a new APP_KEY, SESSION_DRIVER=memory and no .env file, with environment on top")
    func usesAppEnvTestingAppDebugTrueANewAppKeySessionDriverMemoryAn() async throws {
        // An env file with other values: the harness must not read it.
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("harness-\(UUID().uuidString).env")
        try "APP_NAME=FromFile\nAPP_ENV=production\n".write(to: file, atomically: true, encoding: .utf8)

        let first = try await bootHarness(environment: ["APP_NAME": "Harness"], envFile: file.path)
        let response = await first.getJSON("/config")
        _ = try response.assertStatus(.ok)
            .assertJSON("env", "testing")
            .assertJSON("debug", true)
            .assertJSON("driver", "memory")
            .assertJSON("name", "Harness")

        let second = try await bootHarness()
        let key1 = try #require(first.app.services.require(Env.self).string("APP_KEY"))
        let key2 = try #require(second.app.services.require(Env.self).string("APP_KEY"))
        #expect(key1.hasPrefix("base64:"))
        #expect(key1 != key2)

        // environment wins over the defaults.
        let custom = try await bootHarness(environment: ["APP_ENV": "staging"])
        _ = try await custom.getJSON("/config").assertJSON("env", "staging")
    }

    @Test("registers a TestClock as the WallClock")
    func registersATestclockAsTheWallclock() async throws {
        let test = try await bootHarness()
        let clock = test.app.services.require((any WallClock).self)
        #expect(clock is TestClock)
        #expect((clock as? TestClock) === test.clock)
    }

    @Test("runs override after the app hooks, so it can replace services with fakes and change middleware")
    func runsOverrideAfterTheAppHooksSoItCanReplaceServicesWithFakesA() async throws {
        let plain = try await bootHarness()
        _ = try await plain.get("/greet").assertSee("real").assertHeader("X-Tag", "app")

        let faked = try await bootHarness { registrar in
            registrar.service(Greeter.self) { _ in Greeter(message: "fake") }
            registrar.replace(TagMiddleware.self, with: TagMiddleware(tag: "override"), in: .web)
        }
        _ = try await faked.get("/greet").assertSee("fake").assertHeader("X-Tag", "override")
    }
}

@Suite("test-harness.testApp")
struct TestAppContract {
    @Test("is the app that handles the client requests")
    func isTheAppThatHandlesTheClientRequests() async throws {
        let test = try await bootHarness()
        #expect(test.app.routes.contains { $0.path == "/greet" })
        #expect(test.app.config.app.environment == "testing")
        _ = try await test.get("/greet").assertStatus(.ok).assertSee("real")
    }
}

@Suite("test-harness.testClock")
struct TestClockContract {
    @Test("changing it changes clock.now() in the app")
    func changingItChangesClockNowInTheApp() async throws {
        let test = try await bootHarness()
        test.clock.travel(to: Date(timeIntervalSince1970: 1_000_000))
        _ = try await test.get("/now").assertSee("1000000")
        test.clock.advance(by: 60)
        _ = try await test.get("/now").assertSee("1000060")
    }
}

@Suite("test-harness.send")
struct SendContract {
    @Test("sends the cookies of earlier responses and keeps the cookies of this response")
    func sendsTheCookiesOfEarlierResponsesAndKeepsTheCookiesOfThisRes() async throws {
        let test = try await bootHarness()
        #expect(await test.get("/read-cookie").text == "none")
        _ = await test.get("/set-cookie")
        #expect(await test.get("/read-cookie").text == "choc")
        _ = await test.get("/forget-cookie")
        #expect(await test.get("/read-cookie").text == "none")
    }

    @Test("sends Sec-Fetch-Site: same-origin and the URL of the previous request as Referer unless headers set them")
    func sendsSecFetchSiteSameOriginAndTheUrlOfThePreviousRequestAsRe() async throws {
        let test = try await bootHarness()
        _ = try await test.getJSON("/headers")
            .assertJSON("secFetchSite", "same-origin")
            .assertJSON("referer", nil)
            .assertJSON("host", "localhost")
        _ = try await test.getJSON("/headers?page=2")
            .assertJSON("referer", "http://localhost/headers")
        let own = await test.send(
            .get, "/headers",
            headers: [.accept: "application/json", HTTPField.Name("Sec-Fetch-Site")!: "cross-site", .referer: "http://evil.test/"],
            body: []
        )
        _ = try own.assertJSON("secFetchSite", "cross-site").assertJSON("referer", "http://evil.test/")
    }
}

@Suite("test-harness.testGet")
struct TestGetContract {
    @Test("accepts text/html")
    func acceptsTextHtml() async throws {
        let test = try await bootHarness()
        let response = await test.get("/headers")
        #expect(response.text.contains("\"accept\":\"text\\/html\"") || response.text.contains("\"accept\":\"text/html\""))
        _ = try response.assertStatus(.ok)
    }
}

@Suite("test-harness.getJSON")
struct GetJSONContract {
    @Test("sends Accept: application/json")
    func sendsAcceptApplicationJson() async throws {
        let test = try await bootHarness()
        _ = try await test.getJSON("/headers").assertJSON("accept", "application/json")
    }
}

@Suite("test-harness.postForm")
struct PostFormContract {
    @Test("encodes form as application/x-www-form-urlencoded")
    func encodesFormAsApplicationXWwwFormUrlencoded() async throws {
        let test = try await bootHarness()
        let response = await test.post("/headers", form: ["name": "Ada Lovelace", "note": "a&b=c"])
        let json = try JSONDecoder().decode(JSONValue.self, from: Data(response.response.body))
        #expect(json.at("contentType") == "application/x-www-form-urlencoded")
        #expect(json.at("body") == "name=Ada+Lovelace&note=a%26b%3Dc")
        #expect(json.at("input.name") == "Ada Lovelace")
        #expect(json.at("input.note") == "a&b=c")
    }
}

@Suite("test-harness.sendJSON")
struct SendJSONContract {
    @Test("sends Content-Type and Accept application/json")
    func sendsContentTypeAndAcceptApplicationJson() async throws {
        let test = try await bootHarness()
        _ = try await test.json(.post, "/headers", ["name": "Ada", "age": 36])
            .assertJSON("contentType", "application/json")
            .assertJSON("accept", "application/json")
            .assertJSON("input.name", "Ada")
            .assertJSON("input.age", 36)
    }
}

@Suite("test-harness.follow")
struct FollowContract {
    @Test("sends a GET to the Location of response, or returns response when it is not a redirect")
    func sendsAGetToTheLocationOfResponseOrReturnsResponseWhenItIsNot() async throws {
        let test = try await bootHarness()
        let redirect = await test.get("/go")
        _ = try redirect.assertRedirect(to: "/plain")
        let followed = await test.followRedirect(redirect)
        _ = try followed.assertStatus(.ok)
        #expect(followed.text == "Tom & Jerry say <hi>")

        let page = await test.get("/plain")
        let same = await test.followRedirect(page)
        #expect(same.text == page.text)
        #expect(same.response.status == .ok)
    }
}

@Suite("test-harness.testResponse")
struct TestResponseContract {
    @Test("is the response after view rendering")
    func isTheResponseAfterViewRendering() async throws {
        let test = try await bootHarness()
        let response = await test.get("/hello").response
        #expect(String(decoding: response.body, as: UTF8.self) == "<p>Hello Ada &amp; &lt;Bob&gt;</p>")
        #expect(response.headers[.contentType]?.hasPrefix("text/html") == true)
        #expect(response.viewPayload?.name == "pages.hello")
    }
}

@Suite("test-harness.responseText")
struct ResponseTextContract {
    @Test("decodes the body bytes")
    func decodesTheBodyBytes() async throws {
        let test = try await bootHarness()
        #expect(await test.get("/plain").text == "Tom & Jerry say <hi>")
    }
}

@Suite("test-harness.assertStatus")
struct AssertStatusContract {
    @Test("throws TestFailure with the expected and actual status and the start of the body when they differ")
    func throwsTestfailureWithTheExpectedAndActualStatusAndTheStartOf() async throws {
        let test = try await bootHarness()
        let response = await test.get("/plain")
        _ = try response.assertStatus(.ok)
        let error = try #require(failure { () throws(TestFailure) in try response.assertStatus(.notFound) })
        #expect(error.description.contains("404"))
        #expect(error.description.contains("200"))
        #expect(error.description.contains("Tom & Jerry"))
    }
}

@Suite("test-harness.assertRedirect")
struct AssertRedirectContract {
    @Test("passes for a 3xx status with a Location that equals location or ends with it")
    func passesForA3xxStatusWithALocationThatEqualsLocationOrEndsWith() async throws {
        let test = try await bootHarness()
        let redirect = await test.get("/go")
        _ = try redirect.assertRedirect(to: "http://localhost/plain").assertRedirect(to: "/plain")
        #expect(failure { () throws(TestFailure) in try redirect.assertRedirect(to: "/other") } != nil)
        let page = await test.get("/plain")
        #expect(failure { () throws(TestFailure) in try page.assertRedirect(to: "/plain") } != nil)
    }
}

@Suite("test-harness.assertSee")
struct AssertSeeContract {
    @Test("HTML-escapes text before the search, as Laravel does")
    func htmlEscapesTextBeforeTheSearchAsLaravelDoes() async throws {
        let test = try await bootHarness()
        let response = await test.get("/hello")
        _ = try response.assertSee("Ada & <Bob>")
        // The plain text body has no escaping, so the escaped text is not there.
        let plain = await test.get("/plain")
        let error = try #require(failure { () throws(TestFailure) in try plain.assertSee("Tom & Jerry") })
        #expect(error.description.contains("Tom &amp; Jerry"))
    }
}

@Suite("test-harness.assertDontSee")
struct AssertDontSeeContract {
    @Test("HTML-escapes text before the search")
    func htmlEscapesTextBeforeTheSearch() async throws {
        let test = try await bootHarness()
        let plain = await test.get("/plain")
        _ = try plain.assertDontSee("Tom & Jerry").assertDontSee("<hi>")
        let page = await test.get("/hello")
        #expect(failure { () throws(TestFailure) in try page.assertDontSee("Ada & <Bob>") } != nil)
    }
}

@Suite("test-harness.assertJSON")
struct AssertJSONContract {
    @Test("fails when the body is not JSON or the value differs")
    func failsWhenTheBodyIsNotJsonOrTheValueDiffers() async throws {
        let test = try await bootHarness()
        let json = await test.json(.post, "/headers", ["user": ["name": "Ada"]])
        _ = try json.assertJSON("input.user.name", "Ada")
        let differs = try #require(failure { () throws(TestFailure) in try json.assertJSON("input.user.name", "Bob") })
        #expect(differs.description.contains("\"Bob\""))
        #expect(differs.description.contains("\"Ada\""))
        let plain = await test.get("/plain")
        #expect(failure { () throws(TestFailure) in try plain.assertJSON("name", "Ada") } != nil)
    }
}

@Suite("test-harness.assertValidationErrors")
struct AssertValidationErrorsContract {
    @Test("fails when a field has no error")
    func failsWhenAFieldHasNoError() async throws {
        let test = try await bootHarness()
        // JSON: 422 body.
        let api = await test.json(.post, "/api/sign-up", ["email": "nope"])
        _ = try api.assertStatus(.unprocessableContent).assertValidationErrors(["email"])
        #expect(failure { () throws(TestFailure) in try api.assertValidationErrors(["name"]) } != nil)

        // Form: flashed session errors.
        _ = await test.get("/hello")
        let form = await test.post("/sign-up", form: ["email": ""])
        _ = try form.assertRedirect(to: "/hello").assertValidationErrors(["email"])
        #expect(failure { () throws(TestFailure) in try form.assertValidationErrors(["email", "name"]) } != nil)

        // A valid request has no errors.
        let valid = await test.post("/sign-up", form: ["email": "ada@example.com"])
        #expect(failure { () throws(TestFailure) in try valid.assertValidationErrors(["email"]) } != nil)
    }
}

@Suite("test-harness.assertViewIs")
struct AssertViewIsContract {
    @Test("fails when the response has no view payload with name")
    func failsWhenTheResponseHasNoViewPayloadWithName() async throws {
        let test = try await bootHarness()
        let page = await test.get("/hello")
        _ = try page.assertViewIs("pages.hello")
        #expect(failure { () throws(TestFailure) in try page.assertViewIs("pages.other") } != nil)
        let plain = await test.get("/plain")
        #expect(failure { () throws(TestFailure) in try plain.assertViewIs("pages.hello") } != nil)
    }
}

@Suite("test-harness.assertViewHas")
struct AssertViewHasContract {
    @Test("compares the value at the dot path key in the view data")
    func comparesTheValueAtTheDotPathKeyInTheViewData() async throws {
        let test = try await bootHarness()
        let page = await test.get("/hello")
        _ = try page.assertViewHas("name", "Ada & <Bob>").assertViewHas("team", "core")
        #expect(failure { () throws(TestFailure) in try page.assertViewHas("team", "other") } != nil)
        #expect(failure { () throws(TestFailure) in try page.assertViewHas("missing", "x") } != nil)
    }
}

@Suite("test-harness.assertHeader")
struct AssertHeaderContract {
    @Test("fails when the header is missing or different")
    func failsWhenTheHeaderIsMissingOrDifferent() async throws {
        let test = try await bootHarness()
        let page = await test.get("/plain")
        _ = try page.assertHeader("X-Tag", "app")
        #expect(failure { () throws(TestFailure) in try page.assertHeader("X-Tag", "other") } != nil)
        #expect(failure { () throws(TestFailure) in try page.assertHeader("X-Missing", "app") } != nil)
    }
}

@Suite("test-harness.assertSessionHas")
struct AssertSessionHasContract {
    @Test("reads the session that the request saved, also flash data")
    func readsTheSessionThatTheRequestSavedAlsoFlashData() async throws {
        let test = try await bootHarness()
        let response = await test.get("/flash")
        _ = try response.assertSessionHas("visits", 1).assertSessionHas("status", "Saved")
        #expect(failure { () throws(TestFailure) in try response.assertSessionHas("status", "Other") } != nil)

        // The next request uses the flash value, so the record that it saves has no status.
        let later = await test.get("/plain")
        _ = try later.assertSessionHas("visits", 1)
        #expect(failure { () throws(TestFailure) in try later.assertSessionHas("status", "Saved") } != nil)

        // An API request has no session.
        let api = await test.json(.post, "/api/sign-up", ["email": "ada@example.com"])
        #expect(failure { () throws(TestFailure) in try api.assertSessionHas("visits", 1) } != nil)
    }
}

// MARK: - Database

/// A fake driver: records every query and answers count queries with scripted counts.
/// `counts` has one entry for each count query, in order. The last entry repeats.
final class CountingDriver: DatabaseDriver, @unchecked Sendable {
    let dialect = SQLDialect.sqlite
    private let lock = NSLock()
    private var counts: [Int]
    private var recorded: [(sql: String, bindings: [SQLValue])] = []
    private var started = false
    private var stopped = false

    init(counts: [Int]) {
        self.counts = counts
    }

    var queries: [(sql: String, bindings: [SQLValue])] { lock.withLock { recorded } }
    var runStarted: Bool { lock.withLock { started } }
    var runStopped: Bool { lock.withLock { stopped } }

    func nextCount(_ sql: String, _ bindings: [SQLValue]) -> Int {
        lock.withLock {
            recorded.append((sql, bindings))
            return counts.count > 1 ? counts.removeFirst() : (counts.first ?? 0)
        }
    }

    func withConnection<T: Sendable>(_ body: @Sendable (any DatabaseConnection) async throws -> T) async throws -> T {
        try await body(CountingConnection(driver: self))
    }

    func run() async throws {
        lock.withLock { started = true }
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        lock.withLock { stopped = true }
    }
}

struct CountingConnection: DatabaseConnection {
    let driver: CountingDriver

    func query(_ sql: String, _ bindings: [SQLValue]) async throws -> [SQLRow] {
        [SQLRow(columns: ["aggregate"], values: [.int(driver.nextCount(sql, bindings))])]
    }

    func execute(_ sql: String, _ bindings: [SQLValue]) async throws -> Int { 0 }
}

/// A fake driver whose queries fail.
final class BrokenDriver: DatabaseDriver, @unchecked Sendable {
    let dialect = SQLDialect.sqlite

    func withConnection<T: Sendable>(_ body: @Sendable (any DatabaseConnection) async throws -> T) async throws -> T {
        throw DatabaseError(kind: .connection, message: "no connection")
    }

    func run() async throws {}
}

/// An app with a Database service over a fake driver. The harness runs it like an app with DatabasePackage.
struct DBApp: Package {
    let name = "db-app"
    let driver: any DatabaseDriver

    func register(_ registrar: Registrar) throws {
        let driver = driver
        registrar.service(Database.self) { context in
            Database(driver: driver, clock: context.services.require((any WallClock).self))
        }
        registrar.background("db") { _ in try await driver.run() }
    }
}

private func bootDB(_ driver: any DatabaseDriver, environment: [String: String] = [:]) async throws -> TestApp {
    try await TestApp.boot(Options(app: DBApp(driver: driver)), environment: environment, override: { _ in })
}

/// Runs an async assert and returns the TestFailure that it throws.
private func failureText(_ body: () async throws(TestFailure) -> Void) async -> String? {
    do {
        try await body()
        return nil
    } catch {
        return error.description
    }
}

@Suite("test-harness.testDB")
struct TestDBContract {
    @Test("returns the Database service")
    func returnsTheDatabaseService() async throws {
        let driver = CountingDriver(counts: [4])
        let test = try await bootDB(driver)
        let service = try #require(test.app.services.get(Database.self))
        #expect(test.db.dialect == service.dialect)
        #expect(test.db.clock.now() == test.clock.now())
        let value = try await test.db.scalar("SELECT 1", [])
        #expect(value == .int(4))
        await test.shutdown()
    }

    @Test("adds DATABASE_URL=sqlite::memory: and DB_MIGRATE=auto to the default environment, and the caller wins")
    func addsDatabaseDefaults() async throws {
        let plain = try await bootDB(CountingDriver(counts: [0]))
        let env = plain.app.services.require(Env.self)
        #expect(env.string("DATABASE_URL") == "sqlite::memory:")
        #expect(env.string("DB_MIGRATE") == "auto")
        await plain.shutdown()

        let custom = try await bootDB(CountingDriver(counts: [0]), environment: ["DATABASE_URL": "sqlite:/tmp/x.db", "DB_MIGRATE": "never"])
        let customEnv = custom.app.services.require(Env.self)
        #expect(customEnv.string("DATABASE_URL") == "sqlite:/tmp/x.db")
        #expect(customEnv.string("DB_MIGRATE") == "never")
        await custom.shutdown()
    }

    @Test("stops the test with a clear message when the app has no DatabasePackage")
    func stopsTheTestWithAClearMessageWhenTheAppHasNoDatabasepackage() async throws {
        await #expect(processExitsWith: .failure, observing: [\.standardErrorContent]) {
            guard let test = try? await TestApp.boot(Options(app: HarnessApp()), environment: [:], override: { _ in }) else {
                exit(0)
            }
            _ = test.db
        }

        // The asserts report the same text as a TestFailure.
        let test = try await bootHarness()
        let text = await failureText { () async throws(TestFailure) in try await test.assertDatabaseCount("users", 0) }
        #expect(text == "The test app has no database. Add DatabasePackage to Options.packages.")
    }
}

@Suite("test-harness.assertDatabaseHas")
struct AssertDatabaseHasContract {
    @Test("passes when at least one row matches every value (nil matches NULL)")
    func passesWhenAtLeastOneRowMatchesEveryValueNilMatchesNull() async throws {
        let driver = CountingDriver(counts: [2, 1])
        let test = try await bootDB(driver)
        try await test.assertDatabaseHas("users", ["email": "ada@example.com", "age": 36])
        try await test.assertDatabaseHas("users", ["deleted_at": nil, "active": true])

        let queries = driver.queries
        #expect(queries[0].sql == "SELECT count(*) AS \"aggregate\" FROM \"users\" WHERE \"age\" = ? AND \"email\" = ?")
        #expect(queries[0].bindings == [.int(36), .string("ada@example.com")])
        #expect(queries[1].sql == "SELECT count(*) AS \"aggregate\" FROM \"users\" WHERE \"active\" = ? AND \"deleted_at\" IS NULL")
        #expect(queries[1].bindings == [.int(1)])
        await test.shutdown()
    }

    @Test("fails with the table, the values and the row count of the table otherwise")
    func failsWithTheTableTheValuesAndTheRowCountOfTheTableOtherwise() async throws {
        // The first count (matching rows) is 0, the second (all rows) is 3.
        let test = try await bootDB(CountingDriver(counts: [0, 3]))
        let text = await failureText { () async throws(TestFailure) in
            try await test.assertDatabaseHas("users", ["email": "ghost@example.com", "deleted_at": nil])
        }
        #expect(text == "Failed asserting that table \"users\" has a row with {deleted_at: NULL, email: \"ghost@example.com\"}. The table has 3 rows.")
        await test.shutdown()
    }

    @Test("wraps a database error into a TestFailure")
    func wrapsADatabaseError() async throws {
        let test = try await bootDB(BrokenDriver())
        let text = try #require(await failureText { () async throws(TestFailure) in
            try await test.assertDatabaseHas("users", ["id": 1])
        })
        #expect(text.hasPrefix("The database check on table \"users\" failed: "))
        #expect(text.contains("no connection"))
        await test.shutdown()
    }
}

@Suite("test-harness.assertDatabaseMissing")
struct AssertDatabaseMissingContract {
    @Test("fails when a row matches every value")
    func failsWhenARowMatchesEveryValue() async throws {
        let driver = CountingDriver(counts: [0, 2])
        let test = try await bootDB(driver)
        try await test.assertDatabaseMissing("users", ["email": "ghost@example.com"])

        let text = await failureText { () async throws(TestFailure) in
            try await test.assertDatabaseMissing("users", ["email": "ada@example.com", "name": nil])
        }
        #expect(text == "Failed asserting that table \"users\" has no row with {email: \"ada@example.com\", name: NULL}. It has 2 matching rows.")
        #expect(driver.queries[1].sql.hasSuffix("WHERE \"email\" = ? AND \"name\" IS NULL"))
        await test.shutdown()
    }
}

@Suite("test-harness.assertDatabaseCount")
struct AssertDatabaseCountContract {
    @Test("fails with the expected and the real count")
    func failsWithTheExpectedAndTheRealCount() async throws {
        let driver = CountingDriver(counts: [3])
        let test = try await bootDB(driver)
        try await test.assertDatabaseCount("posts", 3)
        #expect(driver.queries.last?.sql == "SELECT count(*) AS \"aggregate\" FROM \"posts\"")

        let text = await failureText { () async throws(TestFailure) in try await test.assertDatabaseCount("posts", 1) }
        #expect(text == "Failed asserting that table \"posts\" has 1 row. It has 3.")
        let many = await failureText { () async throws(TestFailure) in try await test.assertDatabaseCount("posts", 5) }
        #expect(many == "Failed asserting that table \"posts\" has 5 rows. It has 3.")
        await test.shutdown()
    }
}

@Suite("test-harness.testShutdown")
struct TestShutdownContract {
    @Test("calls app.shutdown()")
    func callsAppShutdown() async throws {
        let driver = CountingDriver(counts: [0])
        let test = try await bootDB(driver)
        for _ in 0..<100 where !driver.runStarted {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        #expect(driver.runStarted)
        #expect(!driver.runStopped)
        await test.shutdown()
        // shutdown waits for the background tasks, so the driver has stopped.
        #expect(driver.runStopped)
    }

    @Test("a TestApp that is released without shutdown stops its background tasks")
    func aReleasedTestAppStopsItsBackgroundTasks() async throws {
        let driver = CountingDriver(counts: [0])
        try await bootAndRelease(driver)
        // The app is freed: its tasks are cancelled and the driver stops, with no shutdown call.
        for _ in 0..<300 where !driver.runStopped {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        #expect(driver.runStopped)
    }

    /// Boots a TestApp, waits until its driver runs and drops it without shutdown.
    private func bootAndRelease(_ driver: CountingDriver) async throws {
        let test = try await bootDB(driver)
        for _ in 0..<100 where !driver.runStarted {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        #expect(driver.runStarted)
        _ = test.clock
    }
}
