// End-to-end flow tests, one for each blueprint flow. Build the real app
// (override only what must not leave the process) and drive it through its public API, as a user does.
// Keep these tests: they are the acceptance tests of every iteration.

import ExampleApp
import Foundation
import Laraswift
import LaraswiftClock
import LaraswiftDatabase
import LaraswiftDatabasePackage
import LaraswiftMigrations
import LaraswiftModels
import LaraswiftQuery
import LaraswiftSchema
import LaraswiftSql
import LaraswiftSqliteDriver
import LaraswiftTestHarness
import Logging
import Testing

// MARK: - Helpers

/// Boots the example app, runs the body and always shuts the app down, also when the body fails,
/// so that a failing test does not leave a connection pool behind.
private func withExampleApp<R>(
    environment: [String: String] = [:],
    override: @escaping @Sendable (Registrar) throws -> Void = { _ in },
    _ body: (TestApp) async throws -> R
) async throws -> R {
    try await withTestApp(exampleOptions(), environment: ["BCRYPT_ROUNDS": "4"].merging(environment) { _, new in new }, override: override, body)
}

/// Boots a TestApp, runs the body and always shuts the app down.
private func withTestApp<R>(
    _ options: Options,
    environment: [String: String],
    override: @escaping @Sendable (Registrar) throws -> Void = { _ in },
    _ body: (TestApp) async throws -> R
) async throws -> R {
    let test = try await TestApp.boot(options, environment: environment, override: override)
    do {
        let result = try await body(test)
        await test.shutdown()
        return result
    } catch {
        await test.shutdown()
        throw error
    }
}

/// The options of the example app with the database package. TestApp gives it SQLite in memory
/// and DB_MIGRATE=auto, so each test has a fresh, migrated database.
private func exampleOptions(
    environment: [String: String]? = nil,
    envFile: String = ".env",
    migrations: [any Migration] = ExampleApp.migrations
) -> Options {
    Options(
        app: ExampleApp(),
        packages: [DatabasePackage(migrations: migrations)],
        environment: environment,
        envFile: envFile,
        viewEngine: leafViewEngine()
    )
}

/// A new empty temporary folder.
private func temporaryFolder() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("laraswift-flow-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
}

/// Encodes a form body as application/x-www-form-urlencoded.
private func formBody(_ form: [String: String]) -> [UInt8] {
    var allowed = CharacterSet.alphanumerics
    allowed.insert(charactersIn: "-._*")
    let text = form.sorted { $0.key < $1.key }
        .map { "\($0.key.addingPercentEncoding(withAllowedCharacters: allowed)!)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed)!)" }
        .joined(separator: "&")
    return Array(text.utf8)
}

/// Headers of a form post from another site: only a valid _token lets it pass.
private let crossSiteForm: HTTPFields = [
    .contentType: "application/x-www-form-urlencoded",
    .accept: "text/html",
    HTTPField.Name("Sec-Fetch-Site")!: "cross-site",
]

/// The value of the hidden _token field in a page.
private func csrfToken(in html: String) -> String? {
    guard let match = html.firstMatch(of: /name="_token" value="([^"]+)"/) else { return nil }
    return String(match.1)
}

/// The path and query of an absolute URL.
private func pathAndQuery(_ url: String) -> String {
    guard let components = URLComponents(string: url) else { return url }
    return components.percentEncodedPath + (components.percentEncodedQuery.map { "?" + $0 } ?? "")
}

/// Collects lines from command output or a log handler.
private final class Lines: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String] = []

    func append(_ line: String) {
        lock.withLock { values.append(line) }
    }

    var all: [String] {
        lock.withLock { values }
    }

    func reset() {
        lock.withLock { values.removeAll() }
    }

    var text: String {
        all.joined(separator: "\n")
    }
}

/// Command output that writes into two line collectors.
private func capturedOutput() -> (output: CommandOutput, lines: Lines, errors: Lines) {
    let lines = Lines()
    let errors = Lines()
    let output = CommandOutput(ansi: false, write: { lines.append($0) }, writeError: { errors.append($0) })
    return (output, lines, errors)
}

/// A log handler that keeps the messages with their metadata.
private struct CapturingLogHandler: LogHandler {
    let lines: Lines
    var metadata: Logger.Metadata = [:]
    var logLevel: Logger.Level = .trace
    var metadataProvider: Logger.MetadataProvider?

    subscript(metadataKey key: String) -> Logger.Metadata.Value? {
        get { metadata[key] }
        set { metadata[key] = newValue }
    }

    func log(event: LogEvent) {
        let details = (event.metadata ?? [:]).sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " ")
        lines.append("[\(event.level)] \(event.message) \(details)")
    }
}

// MARK: - Flows

/// Flow: The app boots and reports all startup problems together
///
/// Modules: env, config, routing, kernel
///
/// 1. boot with a valid .env: routes, services and middleware groups are ready
/// 2. boot with a missing APP_KEY, an invalid SERVER_PORT and two routes with the same name
/// 3. one BootError lists all three problems
@Test("flow: The app boots and reports all startup problems together")
func flowBoot() async throws {
    // 1. A valid .env file.
    let folder = try temporaryFolder()
    let envFile = folder.appendingPathComponent(".env")
    try "APP_NAME=\"Flow App\"\nAPP_KEY=\(EncryptionKey.generate().text)\nSERVER_PORT=8081\nDATABASE_URL=sqlite::memory:\n"
        .write(to: envFile, atomically: true, encoding: .utf8)
    let app = try await App.boot(exampleOptions(environment: [:], envFile: envFile.path))
    #expect(app.config.app.name == "Flow App")
    #expect(app.config.server.port == 8081)
    let names = Set(app.routes.compactMap(\.name))
    #expect(names.isSuperset(of: ["home", "users.index", "users.create", "users.store", "api.users.store", "api.users.show"]))
    #expect(app.services.get(Database.self) != nil)
    #expect(app.services.get(Encrypter.self) != nil)
    #expect(app.services.get(URLGenerator.self) != nil)

    let (output, lines, _) = capturedOutput()
    #expect(await app.runCommand(["route:list", "--json"], output: output) == 0)
    let table = try JSONDecoder().decode(JSONValue.self, from: Data(lines.text.utf8))
    guard case .array(let rows) = table else {
        Issue.record("route:list --json did not print an array: \(lines.text)")
        return
    }
    let usersIndex = rows.first { $0.at("name") == "users.index" }
    #expect(usersIndex?.at("middleware") == ["EncryptCookies", "StartSession", "ValidateCSRFToken"])
    let apiStore = rows.first { $0.at("name") == "api.users.store" }
    #expect(apiStore?.at("middleware") == [])
    await app.shutdown()

    // 2. No APP_KEY, a bad SERVER_PORT and a second route named "home".
    let badEnv = folder.appendingPathComponent("bad.env")
    try "SERVER_PORT=eighty\nDATABASE_URL=sqlite::memory:\n".write(to: badEnv, atomically: true, encoding: .utf8)
    struct DuplicateNameApp: Package {
        let name = "example"
        func register(_ registrar: Registrar) throws {
            try ExampleApp().register(registrar)
            registrar.routes { router in
                router.get("/welcome") { _ in Response.text("Welcome") }.name("home")
            }
        }
    }
    var issues: [String] = []
    do {
        _ = try await App.boot(Options(
            app: DuplicateNameApp(),
            packages: [DatabasePackage(migrations: ExampleApp.migrations)],
            environment: [:],
            envFile: badEnv.path,
            viewEngine: leafViewEngine()
        ))
        Issue.record("The boot did not fail.")
    } catch {
        issues = error.issues
    }

    // 3. One BootError with all three problems.
    #expect(issues.contains { $0.contains("APP_KEY") }, "\(issues)")
    #expect(issues.contains { $0.contains("SERVER_PORT") }, "\(issues)")
    #expect(issues.contains { $0.contains("home") }, "\(issues)")
}

/// Flow: A browser gets an HTML page
///
/// Modules: kernel, middleware, web-middleware, session, routing, http
///
/// 1. GET / with cookies
/// 2. the global and web middleware run, the session starts
/// 3. the handler returns text
/// 4. the response has the security headers and an encrypted session cookie
@Test("flow: A browser gets an HTML page")
func flowWebRequest() async throws {
    try await withExampleApp { test in
        let sessionCookie = test.app.config.session.cookie
        let encrypter = test.app.services.require(Encrypter.self)
        let store = test.app.services.require((any SessionStore).self)

        /// The session id inside the encrypted cookie ("<hmac prefix>|<id>").
        func sessionID(_ response: TestResponse) throws -> String {
            let cookie = try #require(response.response.cookies.first { $0.name == sessionCookie })
            let plain = try encrypter.decryptString(cookie.value)
            let id = try #require(plain.split(separator: "|", maxSplits: 1).last.map(String.init))
            #expect(!cookie.value.contains(id), "The cookie value must be encrypted.")
            #expect(cookie.httpOnly)
            return id
        }

        // The first visit starts a session.
        let first = await test.get("/")
        _ = try first.assertStatus(.ok)
            .assertSee("Welcome to Laraswift Example")
            .assertHeader("Content-Type", "text/html; charset=utf-8")
            .assertHeader("X-Content-Type-Options", "nosniff")
            .assertHeader("X-Frame-Options", "SAMEORIGIN")
            .assertHeader("Referrer-Policy", "strict-origin-when-cross-origin")
        let firstID = try sessionID(first)
        #expect(try await store.read(firstID) != nil)
        #expect(first.response.cookies.contains { $0.name == "XSRF-TOKEN" && !$0.httpOnly })

        // 1. GET / with the cookies of the first response (the client keeps them) and a plain cookie.
        let second = await test.send(.get, "/", headers: [.accept: "text/html", .cookie: "theme=dark"], body: [])
        _ = try second.assertStatus(.ok).assertSee("Laraswift Example")
        // 2. The same session continues.
        #expect(try sessionID(second) == firstID)
    }
}

/// Flow: A form post fails validation, then passes
///
/// Modules: kernel, web-middleware, session, validation, error-handling, views, leaf-views, urls
///
/// 1. GET /users/create and read the CSRF token
/// 2. POST /users with an invalid email: redirect back with errors and old input
/// 3. GET /users/create shows the error and the old value
/// 4. POST /users with valid input: redirect to users.index with a flash status
/// 5. the next page shows the status once
@Test("flow: A form post fails validation, then passes")
func flowFormValidation() async throws {
    try await withExampleApp { test in

        // A cross-site post without a token is rejected.
        let forged = await test.send(.post, "/users", headers: crossSiteForm, body: formBody(["name": "Mallory"]))
        _ = try forged.assertStatus(HTTPResponse.Status(code: 419))

        // 1. The form has a CSRF token.
        let form = await test.get("/users/create")
        _ = try form.assertStatus(.ok).assertViewIs("users.create")
        let token = try #require(csrfToken(in: form.text))

        // 2. An invalid email: redirect back with errors and old input. The token passes the CSRF check.
        let invalid = await test.send(.post, "/users", headers: crossSiteForm, body: formBody([
            "_token": token,
            "name": "Ada Lovelace",
            "email": "ada-at-example",
            "password": "analytical",
            "password_confirmation": "analytical",
        ]))
        _ = try invalid.assertRedirect(to: "/users/create").assertValidationErrors(["email"])

        // 3. The form shows the error and the old value, but not the password.
        let again = await test.followRedirect(invalid)
        _ = try again.assertStatus(.ok)
            .assertSee("The email field must be a valid email address.")
        #expect(again.text.contains(#"value="Ada Lovelace""#))
        #expect(again.text.contains(#"value="ada-at-example""#))
        _ = try again.assertDontSee("analytical")

        // 4. Valid input: redirect to users.index with a flash status.
        let valid = await test.send(.post, "/users", headers: crossSiteForm, body: formBody([
            "_token": token,
            "name": "Ada Lovelace",
            "email": "ada@example.com",
            "password": "analytical",
            "password_confirmation": "analytical",
        ]))
        let usersIndex = try test.app.services.require(URLGenerator.self).route("users.index")
        _ = try valid.assertRedirect(to: usersIndex).assertSessionHas("status", "User Ada Lovelace was created.")

        // 5. The next page shows the status once.
        let index = await test.followRedirect(valid)
        _ = try index.assertStatus(.ok).assertViewIs("users.index")
            .assertSee("User Ada Lovelace was created.")
            .assertSee("Ada Lovelace <ada@example.com>")
        _ = try await test.get("/users").assertStatus(.ok).assertDontSee("was created").assertSee("Ada Lovelace")
    }
}

/// Flow: A JSON client uses the API
///
/// Modules: kernel, routing, validation, error-handling, http
///
/// 1. POST /api/users with JSON and no CSRF token
/// 2. invalid input gives 422 JSON with errors
/// 3. valid input gives 201 JSON
/// 4. GET /api/users/{id} with a non-numeric id gives 404 JSON
@Test("flow: A JSON client uses the API")
func flowApiRequest() async throws {
    try await withExampleApp { test in
        // 1. A client on another site: no CSRF token and no same-origin header.
        let headers: HTTPFields = [
            .contentType: "application/json",
            .accept: "application/json",
            HTTPField.Name("Sec-Fetch-Site")!: "cross-site",
        ]
        func post(_ body: JSONValue) async throws -> TestResponse {
            await test.send(.post, "/api/users", headers: headers, body: Array(try JSONEncoder().encode(body)))
        }

        // 2. Invalid input: 422 with the errors of each field.
        let invalid = try await post(["name": "", "email": "nope", "password": "short"])
        _ = try invalid.assertStatus(.unprocessableContent)
            .assertHeader("Content-Type", "application/json")
            .assertValidationErrors(["name", "email", "password"])
            .assertJSON("errors.name.0", "The name field is required.")
            .assertJSON("errors.email.0", "The email field must be a valid email address.")
        #expect(invalid.text.contains("more errors"))
        #expect(invalid.response.cookies.isEmpty, "The API has no session.")

        // 3. Valid input: 201 with the new user, without the password.
        let created = try await post(["name": "Grace Hopper", "email": "grace@example.com", "password": "compilers", "password_confirmation": "compilers"])
        _ = try created.assertStatus(.created)
            .assertJSON("data.id", 1)
            .assertJSON("data.name", "Grace Hopper")
            .assertJSON("data", ["id": 1, "name": "Grace Hopper", "email": "grace@example.com"])
        _ = try await test.getJSON("/api/users/1").assertStatus(.ok).assertJSON("data.email", "grace@example.com")
        _ = try await test.getJSON("/api/users").assertStatus(.ok).assertJSON("total", 1).assertJSON("data.0.name", "Grace Hopper")

        // The same email again is a validation error.
        let duplicate = try await post(["name": "Grace", "email": "grace@example.com", "password": "compilers", "password_confirmation": "compilers"])
        _ = try duplicate.assertStatus(.unprocessableContent).assertJSON("errors.email.0", "The email has already been taken.")

        // 4. A non-numeric id does not match the route: 404 JSON.
        _ = try await test.getJSON("/api/users/grace").assertStatus(.notFound)
            .assertHeader("Content-Type", "application/json")
            .assertJSON("message", "Not Found")
        _ = try await test.getJSON("/api/users/42").assertStatus(.notFound).assertJSON("message", "No query results for model User 42.")
    }
}

/// The steps of the long email check. An email of 262 characters is valid for the email rule,
/// but a varchar(255) column on Postgres rejects it, so the rules must catch it first.
private func runLongEmailCheck(_ test: TestApp) async throws {
    let tooLong = String(repeating: "a", count: 255) + "@b.test"
    #expect(tooLong.count == 262)
    let headers: HTTPFields = [
        .contentType: "application/json",
        .accept: "application/json",
        HTTPField.Name("Sec-Fetch-Site")!: "cross-site",
    ]
    func post(_ email: String) async throws -> TestResponse {
        let body: JSONValue = ["name": "Long", "email": .string(email), "password": "compilers", "password_confirmation": "compilers"]
        return await test.send(.post, "/api/users", headers: headers, body: Array(try JSONEncoder().encode(body)))
    }

    // The API: 422 and no row, not 500.
    let response = try await post(tooLong)
    _ = try response.assertStatus(.unprocessableContent).assertValidationErrors(["email"])
    try await test.assertDatabaseCount("users", 0)
    // The form: the same rule.
    let form = await test.post("/users", form: newUserForm(name: "Long", email: tooLong))
    #expect(form.response.status != .internalServerError)
    try await test.assertDatabaseCount("users", 0)
    // The command: exit code 1 and no row.
    let captured = capturedOutput()
    #expect(await test.app.runCommand(["users:create", "Long", tooLong, "--password=compilers"], output: captured.output) == 1)
    try await test.assertDatabaseCount("users", 0)
    // An email of 255 characters passes.
    let limit = String(repeating: "a", count: 248) + "@b.test"
    #expect(limit.count == 255)
    _ = try await post(limit).assertStatus(.created)
    try await test.assertDatabaseCount("users", 1)
}

/// Flow: An email that is too long gives 422, not 500
///
/// Modules: validation, database-validation, models, kernel
///
/// 1. POST /api/users with a 262-character email gives 422 and stores nothing
/// 2. the form and users:create refuse it too
@Test("flow: An email that is too long gives 422")
func flowLongEmail() async throws {
    try await withExampleApp { test in
        try await runLongEmailCheck(test)
    }
}

/// The same check on Postgres, where varchar(255) rejects a long email.
private func longEmailOnPostgres() async throws {
    let url = try #require(ProcessInfo.processInfo.environment["DATABASE_TEST_URL"])
    try await withExampleApp(environment: ["DATABASE_URL": url]) { test in
        let captured = capturedOutput()
        #expect(await test.app.runCommand(["migrate:fresh", "--force"], output: captured.output) == 0, "\(captured.errors.text)")
        try await runLongEmailCheck(test)
    }
}

/// Flow: Errors become safe responses
///
/// Modules: kernel, error-handling, views, http
///
/// 1. abort(403) on a web route renders errors/403
/// 2. a thrown error with debug off gives 500 Server Error and is logged
/// 3. the same error with debug on shows its description
/// 4. an unknown path gives 404 and a wrong method gives 405
@Test("flow: Errors become safe responses")
func flowErrors() async throws {
    let logs = Lines()
    try await withExampleApp(environment: ["APP_DEBUG": "false", "APP_ENV": "production"], override: { registrar in
        registrar.service(Logger.self) { _ in
            Logger(label: "flow") { _ in CapturingLogHandler(lines: logs) }
        }
    }) { production in

        // 1. abort(403) renders errors/403 with the layout.
        let forbidden = await production.get("/admin")
        _ = try forbidden.assertStatus(.forbidden).assertSee("403 Forbidden").assertSee("Forbidden · Laraswift Example")
        #expect(forbidden.text.contains("<nav>"))
        #expect(logs.all.isEmpty, "A 4xx error is not logged.")

        // 2. Debug off: 500 Server Error, no details, and a log line.
        let hidden = await production.get("/reactor")
        _ = try hidden.assertStatus(.internalServerError)
            .assertSee("500 Server Error")
            .assertDontSee("The reactor overheated.")
        #expect(logs.all.count == 1)
        #expect(logs.text.contains("[error] The reactor overheated."))
        #expect(logs.text.contains("path=/reactor"))

        // A JSON client gets JSON.
        _ = try await production.getJSON("/reactor").assertStatus(.internalServerError).assertJSON("message", "Server Error")

        // 3. Debug on: the page shows the description.
        try await withExampleApp(environment: ["APP_DEBUG": "true"]) { debug in
            _ = try await debug.get("/reactor").assertStatus(.internalServerError).assertSee("The reactor overheated.")
        }

        // 4. An unknown path gives 404 and a wrong method gives 405.
        _ = try await production.get("/missing").assertStatus(.notFound).assertSee("404 Not Found")
        let wrongMethod = await production.send(.delete, "/users", headers: [.accept: "text/html"], body: [])
        _ = try wrongMethod.assertStatus(.methodNotAllowed)
        let allow = try #require(wrongMethod.response.headers[.allow])
        #expect(allow.contains("GET") && allow.contains("POST"))
    }
}

/// Flow: The app binary runs commands
///
/// Modules: kernel, console, encryption
///
/// 1. key:generate writes APP_KEY into .env without a booted app
/// 2. route:list prints the route table
/// 3. a registered app command runs with arguments and options
/// 4. an unknown command prints an error and returns 1
@Test("flow: The app binary runs commands")
func flowConsoleCommand() async throws {
    // 1. key:generate works without APP_KEY and keeps the other lines.
    let folder = try temporaryFolder()
    let envFile = folder.appendingPathComponent(".env")
    try "APP_NAME=Console\nBCRYPT_ROUNDS=4\nDATABASE_URL=sqlite::memory:\nDB_MIGRATE=auto\n".write(to: envFile, atomically: true, encoding: .utf8)
    let options = exampleOptions(environment: [:], envFile: envFile.path)
    #expect(await App.main(options, arguments: ["key:generate"]) == 0)
    let contents = try String(contentsOf: envFile, encoding: .utf8)
    #expect(contents.contains("APP_NAME=Console"))
    let keyLine = try #require(contents.split(separator: "\n").first { $0.hasPrefix("APP_KEY=") })
    let key = String(keyLine.dropFirst("APP_KEY=".count))
    #expect(key.hasPrefix("base64:"))
    #expect((try? EncryptionKey.parse(key)) != nil)

    // The app now boots with the new key.
    let app = try await App.boot(options)
    #expect(app.config.app.key.text == key)

    // 2. route:list prints the route table.
    let list = capturedOutput()
    #expect(await app.runCommand(["route:list"], output: list.output) == 0)
    #expect(list.lines.text.contains("users.index"))
    #expect(list.lines.text.contains("/api/users/{id}"))
    #expect(list.lines.text.contains("ValidateSignature"))

    // 3. App commands with arguments and options.
    let create = capturedOutput()
    #expect(await app.runCommand(["users:create", "Ada Lovelace", "ada@example.com", "--password=analytical"], output: create.output) == 0)
    #expect(create.lines.text.contains("Created user #1: Ada Lovelace <ada@example.com>"))
    let invalid = capturedOutput()
    #expect(await app.runCommand(["users:create", "Bob", "not-an-email"], output: invalid.output) == 1)
    #expect(invalid.errors.text.contains("The email field must be a valid email address."))
    let count = capturedOutput()
    #expect(await app.runCommand(["users:count", "--domain=example.com"], output: count.output) == 0)
    #expect(count.lines.text.contains("1 user(s) at example.com"))

    // 4. An unknown command prints an error and returns 1.
    let unknown = capturedOutput()
    #expect(await app.runCommand(["users:delete"], output: unknown.output) == 1)
    #expect(unknown.errors.text.contains("users:delete"))
    await app.shutdown()
}

/// Flow: A feature test drives the app in memory
///
/// Modules: test-harness, kernel, session, clock
///
/// 1. boot a TestApp with a fake service
/// 2. post a form and follow the redirect
/// 3. assert status, view, view data and session values
/// 4. move the TestClock and see the session expire
@Test("flow: A feature test drives the app in memory")
func flowFeatureTest() async throws {
    // 1. A fresh database (SQLite in memory) with one user and a fake service next to it.
    try await withExampleApp(override: { registrar in
        registrar.service(Greeting.self) { _ in Greeting(text: "Fake") }
    }) { test in
        #expect(test.app.services.require(Greeting.self).text == "Fake")
        let grace = try await User.create(test.db, User(name: "Grace Hopper", email: "grace@example.com", passwordHash: "-"))
        _ = try await test.get("/users").assertViewHas("users.0.name", "Grace Hopper")

        // 2. Post the form and follow the redirect.
        let created = await test.post("/users", form: [
            "name": "Ada Lovelace",
            "email": "ada@example.com",
            "password": "analytical",
            "password_confirmation": "analytical",
        ])
        _ = try created.assertRedirect(to: "/users").assertSessionHas("status", "User Ada Lovelace was created.")
        let page = await test.followRedirect(created)

        // 3. Status, view, view data and session values.
        _ = try page.assertStatus(.ok)
            .assertViewIs("users.index")
            .assertViewHas("users.1.name", "Ada Lovelace")
            .assertViewHas("users.1.id", 2)
            .assertViewHas("lastAdded", "Ada Lovelace")
            .assertSessionHas("last_added", "Ada Lovelace")
            .assertSee("User Ada Lovelace was created.")
            .assertSee("You last added Ada Lovelace.")
        #expect(try await User.query(test.db).count() == 2)
        let ada = try #require(try await User.query(test.db).where("email", "ada@example.com").first(User.self))
        #expect(ada.passwordHash.hasPrefix("$2"))

        // The signed invitation link works, and a changed link gives 403.
        let link = try #require(page.response.viewPayload?.data["users"]?.at("1.invitation")?.stringValue)
        _ = try await test.get(pathAndQuery(link)).assertStatus(.ok).assertSee("Welcome, Ada Lovelace")
        _ = try await test.get(pathAndQuery(link).replacingOccurrences(of: "/users/2/", with: "/users/\(grace.id ?? 0)/")).assertStatus(.forbidden)

        // 4. Move the clock past the session lifetime: the session is gone.
        test.clock.advance(by: TimeInterval(test.app.config.session.lifetime * 60 + 1))
        let expired = await test.get("/users")
        _ = try expired.assertStatus(.ok).assertViewHas("lastAdded", nil).assertDontSee("You last added")
        #expect(throws: TestFailure.self) {
            _ = try expired.assertSessionHas("last_added", "Ada Lovelace")
        }
    }
}

/// Flow: An HTML page uses a layout, helpers and error views
///
/// Modules: views, leaf-views, urls, kernel, error-handling
///
/// 1. GET /users/create renders users.create with the layout
/// 2. the page has the CSRF field, old input and error messages
/// 3. a link uses route("users.index")
/// 4. GET /missing renders errors/404 with the layout
@Test("flow: An HTML page uses a layout, helpers and error views")
func flowHtmlPage() async throws {
    try await withExampleApp { test in

        // 1. The view and the layout.
        let page = await test.get("/users/create")
        _ = try page.assertStatus(.ok).assertViewIs("users.create").assertSee("New user · Laraswift Example")
        #expect(page.text.contains("<title>New user · Laraswift Example</title>"))
        #expect(page.text.contains("<h1>New user</h1>"))

        // 2. The CSRF field, then old input and error messages after a failed post.
        #expect(csrfToken(in: page.text)?.count == 40)
        let failed = await test.post("/users", form: ["name": "", "email": "ada@", "password": "short", "password_confirmation": "other"])
        let again = await test.followRedirect(failed)
        _ = try again.assertViewIs("users.create")
            .assertSee("The name field is required.")
            .assertSee("The email field must be a valid email address.")
            .assertSee("The password field must be at least 8 characters.")
        #expect(again.text.contains(#"<input type="email" name="email" value="ada@">"#))
        #expect(again.text.contains(#"<input name="name" value="">"#))

        // 3. Links use route(...), which makes absolute URLs from APP_URL.
        let urls = test.app.services.require(URLGenerator.self)
        let usersIndex = try urls.route("users.index")
        #expect(usersIndex == "http://localhost/users")
        #expect(page.text.contains(#"<a href="\#(usersIndex)">Back to users</a>"#))
        #expect(page.text.contains(#"<form method="POST" action="\#(try urls.route("users.store"))">"#))

        // 4. An unknown path renders errors/404 with the layout.
        let missing = await test.get("/missing")
        _ = try missing.assertStatus(.notFound).assertSee("404 Not Found")
        #expect(missing.text.contains("<title>Not Found · Laraswift Example</title>"))
        #expect(missing.text.contains(#"<a href="\#(usersIndex)">Users</a>"#))
    }
}

// MARK: - Package flow

/// A service of the hello package.
private struct Greeting: Sendable {
    var text: String
}

/// Web middleware of the package: the app replaces it by type.
private struct GreetingHeader: Middleware {
    var value: String

    func handle(_ request: Request, next: Next) async throws -> Response {
        try await next(request).withHeader("X-Greeting-By", value)
    }
}

/// Global middleware of the package.
private struct PoweredBy: Middleware {
    func handle(_ request: Request, next: Next) async throws -> Response {
        try await next(request).withHeader("X-Powered-By", "hello-package")
    }
}

/// API middleware of the package: the app removes it.
private struct ApiBadge: Middleware {
    func handle(_ request: Request, next: Next) async throws -> Response {
        try await next(request).withHeader("X-Api-Badge", "hello")
    }
}

/// An error that the package renders itself.
private struct TeapotError: Error {}

/// hello:greet {name} {--loud}
private struct GreetCommand: Command {
    let greeting: Greeting
    var signature: String { "hello:greet {name} {--loud}" }
    var description: String { "Greet someone" }

    func run(_ input: CommandInput, _ output: CommandOutput) async throws -> Int32 {
        let text = "\(greeting.text), \(input.argument("name") ?? "")!"
        output.line(input.flag("loud") ? text.uppercased() : text)
        return 0
    }
}

/// A package that uses the Registrar hooks: routes, API routes, middleware, a view folder,
/// a view helper, shared data, a service, a command, an error renderer and a check.
private struct HelloPackage: Package {
    let name = "hello"
    let viewsPath: String

    func register(_ registrar: Registrar) throws {
        registrar.viewDirectory(viewsPath)
        registrar.viewHelper("shout") { arguments, _ in
            .value(.string((arguments.first?.stringValue ?? "").uppercased()))
        }
        registrar.share("package", ["name": "hello"])
        registrar.service(Greeting.self) { context in
            Greeting(text: context.env.string("HELLO_GREETING") ?? "Hello")
        }
        registrar.append(GreetingHeader(value: "package"), to: .web)
        registrar.prepend(PoweredBy(), to: .global)
        registrar.append(ApiBadge(), to: .api)
        registrar.routes { router in
            router.get("/hello/{name}") { request in
                try Response.view("hello.greeting", [
                    "name": request.parameter("name") ?? "",
                    "greeting": request.services.require(Greeting.self).text,
                ])
            }.name("hello.greeting")
            router.get("/hello-teapot") { _ in throw TeapotError() }
        }
        registrar.apiRoutes { router in
            router.get("/hello") { request in
                try Response.json(["greeting": request.services.require(Greeting.self).text])
            }
        }
        registrar.command { app in GreetCommand(greeting: app.services.require(Greeting.self)) }
        registrar.errorRenderer { error, _ in
            guard error is TeapotError else { return nil }
            return Response.text("I am a teapot").withStatus(HTTPResponse.Status(code: 418))
        }
        let path = viewsPath
        registrar.check("hello") { _ in
            FileManager.default.fileExists(atPath: path) ? [] : ["The view folder \(path) is missing."]
        }
    }
}

/// The example app with the hello package: it replaces the package web middleware and removes its API middleware.
private struct ExampleWithHello: Package {
    let name = "example"

    func register(_ registrar: Registrar) throws {
        try ExampleApp().register(registrar)
        registrar.replace(GreetingHeader.self, with: GreetingHeader(value: "app"), in: .web)
        registrar.remove(ApiBadge.self, from: .api)
    }
}

/// Flow: A package extends the app with no core change
///
/// Modules: kernel, views, routing, console
///
/// 1. a package registers a route, a middleware in the web group, a view folder, a view helper, a service, a command, an error renderer and a check
/// 2. the app replaces the package middleware by type
/// 3. a request uses all package parts
/// 4. a failing package check stops the boot
@Test("flow: A package extends the app with no core change")
func flowPackage() async throws {
    // 1. The package and its view folder. Its view uses the layout of the app.
    let views = try temporaryFolder()
    try FileManager.default.createDirectory(at: views.appendingPathComponent("hello"), withIntermediateDirectories: true)
    try #"#extend("layouts/app"):#export("title"):Hello#endexport#export("content"):<p class="greeting">#shout(greeting), #(name)! (from #(package.name))</p>#endexport#endextend"#
        .write(to: views.appendingPathComponent("hello/greeting.leaf"), atomically: true, encoding: .utf8)
    let database = DatabasePackage(migrations: ExampleApp.migrations)
    let options = Options(app: ExampleWithHello(), packages: [database, HelloPackage(viewsPath: views.path)], viewEngine: leafViewEngine())
    try await withTestApp(options, environment: ["HELLO_GREETING": "Ahoy"]) { test in

        // 2 and 3. A request uses the route, view folder, helper, shared data, service and middleware.
        let page = await test.get("/hello/Ada")
        _ = try page.assertStatus(.ok)
            .assertViewIs("hello.greeting")
            .assertSee("AHOY, Ada! (from hello)")
            .assertSee("Hello · Laraswift Example")
            .assertHeader("X-Greeting-By", "app")
            .assertHeader("X-Powered-By", "hello-package")
        // The error renderer.
        _ = try await test.get("/hello-teapot").assertStatus(HTTPResponse.Status(code: 418)).assertSee("I am a teapot")
        // The API route: the app removed the package API middleware.
        let api = await test.getJSON("/api/hello")
        _ = try api.assertStatus(.ok).assertJSON("greeting", "Ahoy").assertHeader("X-Powered-By", "hello-package")
        #expect(api.response.headers[HTTPField.Name("X-Api-Badge")!] == nil)
        // The app routes still work next to the package.
        _ = try await test.get("/users").assertStatus(.ok).assertHeader("X-Greeting-By", "app")
        // The command.
        let (output, lines, _) = capturedOutput()
        #expect(await test.app.runCommand(["hello:greet", "Ada", "--loud"], output: output) == 0)
        #expect(lines.text.trimmingCharacters(in: .whitespacesAndNewlines) == "AHOY, ADA!")
    }

    // 4. A failing package check stops the boot.
    let missing = views.appendingPathComponent("missing").path
    let broken = Options(app: ExampleWithHello(), packages: [database, HelloPackage(viewsPath: missing)], viewEngine: leafViewEngine())
    do {
        _ = try await TestApp.boot(broken, environment: [:], override: { _ in })
        Issue.record("The boot did not fail.")
    } catch {
        #expect(error.issues == ["hello: The view folder \(missing) is missing."])
    }
}

// MARK: - Database flows

/// A migration that creates a table and then fails: the table must not stay.
private struct BrokenMigration: Migration {
    var name: String { "2026_12_13_000099_break_things" }

    func up(_ schema: Schema) async throws {
        try await schema.create("broken") { table in
            table.id()
        }
        throw PlannedFailure(text: "The flow broke this migration.")
    }
}

/// A migration after the failing one: the run must stop before it.
private struct NeverRunsMigration: Migration {
    var name: String { "2026_12_13_000100_never_runs" }

    func up(_ schema: Schema) async throws {
        try await schema.create("never_created") { table in
            table.id()
        }
    }
}

/// An error that a test throws on purpose.
private struct PlannedFailure: Error, CustomStringConvertible {
    var text = "planned"
    var description: String { text }
}

/// The example app with a second route named "home".
private struct ExampleWithDuplicateRoute: Package {
    let name = "example"

    func register(_ registrar: Registrar) throws {
        try ExampleApp().register(registrar)
        registrar.routes { router in
            router.get("/welcome") { _ in Response.text("Welcome") }.name("home")
        }
    }
}

/// A driver that records every SQL statement and passes it on to a real driver.
private final class CountingDriver: DatabaseDriver, @unchecked Sendable {
    let inner: any DatabaseDriver
    let statements: Lines

    init(inner: any DatabaseDriver, statements: Lines) {
        self.inner = inner
        self.statements = statements
    }

    var dialect: SQLDialect { inner.dialect }

    func withConnection<T: Sendable>(_ body: @Sendable (any DatabaseConnection) async throws -> T) async throws -> T {
        let statements = statements
        return try await inner.withConnection { connection in
            try await body(CountingConnection(inner: connection, statements: statements))
        }
    }

    func run() async throws {
        try await inner.run()
    }
}

private struct CountingConnection: DatabaseConnection {
    let inner: any DatabaseConnection
    let statements: Lines

    func query(_ sql: String, _ bindings: [SQLValue]) async throws -> [SQLRow] {
        statements.append(sql)
        return try await inner.query(sql, bindings)
    }

    func execute(_ sql: String, _ bindings: [SQLValue]) async throws -> Int {
        statements.append(sql)
        return try await inner.execute(sql, bindings)
    }
}

/// The form fields of a valid new user.
private func newUserForm(name: String, email: String, teamId: String? = nil) -> [String: String] {
    var form = ["name": name, "email": email, "password": "analytical", "password_confirmation": "analytical"]
    if let teamId { form["team_id"] = teamId }
    return form
}

/// Flow: The operator runs the migrations
///
/// Modules: database-package, migrations, schema, database, sqlite-driver, console, kernel
///
/// 1. example migrate runs the pending migrations in name order and records them
/// 2. migrate:status lists them as ran with batch 1
/// 3. a second migrate prints Nothing to migrate.
/// 4. a failing migration rolls back, stops the run and returns 1
@Test("flow: The operator runs the migrations")
func flowMigrate() async throws {
    let folder = try temporaryFolder()
    let noEnvFile = folder.appendingPathComponent("none.env").path
    /// Boots the app on a SQLite file. DB_MIGRATE is not set, so the boot check does not migrate.
    func boot(file: String, migrations: [any Migration]) async throws -> App {
        let environment = [
            "APP_KEY": EncryptionKey.generate().text,
            "DATABASE_URL": "sqlite:\(file)",
            "BCRYPT_ROUNDS": "4",
        ]
        return try await App.boot(exampleOptions(environment: environment, envFile: noEnvFile, migrations: migrations))
    }
    func run(_ app: App, _ arguments: [String]) async -> (code: Int32, out: String, err: String) {
        let captured = capturedOutput()
        let code = await app.runCommand(arguments, output: captured.output)
        return (code, captured.lines.text, captured.errors.text)
    }
    func tables(_ app: App) async throws -> Set<String> {
        let rows = try await app.db.rows("SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'", [])
        return Set(rows.compactMap { $0.value("name").flatMap { value in if case .string(let text) = value { text } else { nil } } })
    }

    // 1. The boot did not migrate: the database is empty and every migration is pending.
    let file = folder.appendingPathComponent("app.sqlite").path
    let app = try await boot(file: file, migrations: ExampleApp.migrations)
    #expect(try await tables(app).isEmpty)
    let before = await run(app, ["migrate:status"])
    #expect(before.code == 0)
    #expect(before.out.components(separatedBy: "Pending").count - 1 == 3, "\(before.out)")

    // The pending migrations run in name order.
    let first = await run(app, ["migrate"])
    #expect(first.code == 0)
    #expect(first.out.split(separator: "\n").map(String.init) == [
        "Migrated: 2026_12_13_000001_create_teams_table",
        "Migrated: 2026_12_13_000002_create_users_table",
        "Migrated: 2026_12_13_000003_create_posts_table",
    ], "\(first.out)")
    #expect(try await tables(app) == ["migrations", "teams", "users", "posts"])

    // 2. migrate:status lists them as ran with batch 1.
    let status = await run(app, ["migrate:status"])
    #expect(status.code == 0)
    let rows = status.out.split(separator: "\n").filter { $0.contains("2026_12_13_") }
    #expect(rows.count == 3)
    #expect(rows.allSatisfy { $0.contains("Yes") && $0.hasSuffix("| 1     |") }, "\(status.out)")

    // 3. A second migrate does nothing.
    let second = await run(app, ["migrate"])
    #expect(second.code == 0)
    #expect(second.out.trimmingCharacters(in: .whitespacesAndNewlines) == "Nothing to migrate.")
    await app.shutdown()

    // 4. A failing migration: the run stops, the failing migration rolls back, the earlier ones stay.
    let brokenFile = folder.appendingPathComponent("broken.sqlite").path
    let broken = try await boot(file: brokenFile, migrations: ExampleApp.migrations + [BrokenMigration(), NeverRunsMigration()])
    let failed = await run(broken, ["migrate"])
    #expect(failed.code == 1)
    #expect(failed.err.contains("Migration 2026_12_13_000099_break_things failed: The flow broke this migration."), "\(failed.err)")
    // The migrations that committed before the failure are printed before the error.
    #expect(failed.out.split(separator: "\n").map(String.init) == [
        "Migrated: 2026_12_13_000001_create_teams_table",
        "Migrated: 2026_12_13_000002_create_users_table",
        "Migrated: 2026_12_13_000003_create_posts_table",
    ], "\(failed.out)")
    #expect(try await tables(broken) == ["migrations", "teams", "users", "posts"], "The broken table must be rolled back.")
    let afterFailure = await run(broken, ["migrate:status"])
    let lines = afterFailure.out.split(separator: "\n").filter { $0.contains("2026_12_13_") }
    #expect(lines.count == 5)
    #expect(lines.filter { $0.contains("Yes") }.count == 3, "\(afterFailure.out)")
    #expect(lines.filter { $0.contains("Pending") }.count == 2, "\(afterFailure.out)")
    // The same failure comes again: nothing was recorded for the failing migration.
    #expect(await run(broken, ["migrate"]).code == 1)
    await broken.shutdown()
}

/// The steps of the CRUD flow. They run on SQLite and, when DATABASE_TEST_URL is set, on Postgres.
private func runCrudFlow(_ test: TestApp) async throws {
    let db = test.db

    // 1. User.create gives an id and timestamps.
    let created = try await User.create(db, User(name: "Ada Lovelace", email: "ada@example.com", passwordHash: "-"))
    let id = try #require(created.id)
    let createdAt = try #require(created.createdAt)
    #expect(created.updatedAt == createdAt)
    #expect(createdAt == test.clock.now())

    // 2. Find it, change it and save it: updated_at changes, created_at does not.
    var found = try #require(try await User.find(db, id))
    #expect(found.name == "Ada Lovelace")
    test.clock.advance(by: 3600)
    found.name = "Ada King"
    try await found.save(db)
    let reloaded = try #require(try await User.find(db, id))
    #expect(reloaded.name == "Ada King")
    #expect(abs(try #require(reloaded.createdAt).timeIntervalSince(createdAt)) < 1)
    #expect(try #require(reloaded.updatedAt).timeIntervalSince(createdAt) > 3599)

    // 3. The query builder and pagination (Laravel JSON). 11 more users make 12 users and 2 pages.
    for number in 2...12 {
        _ = try await User.create(db, User(name: "User \(number)", email: "user\(number)@example.org", passwordHash: "-"))
    }
    let others = try await User.query(db).where("email", "like", "%@example.org").orderBy("name", .desc).get(User.self)
    #expect(others.count == 11)
    #expect(others.first?.name == "User 9")
    #expect(try await User.query(db).where("id", ">", 10).count() == 2)
    let second = await test.getJSON("/api/users?page=2")
    _ = try second.assertStatus(.ok)
        .assertJSON("current_page", 2)
        .assertJSON("per_page", 10)
        .assertJSON("total", 12)
        .assertJSON("last_page", 2)
        .assertJSON("from", 11)
        .assertJSON("to", 12)
        .assertJSON("data.0.name", "User 11")
        .assertJSON("data.1.name", "User 12")
    #expect(second.text.contains("password") == false, "The API must not show the password hash.")
    _ = try await test.getJSON("/api/users").assertJSON("current_page", 1).assertJSON("data.0.name", "Ada King")

    // 4. Delete one: find gives nil, findOrFail gives 404.
    try await reloaded.delete(db)
    #expect(try await User.find(db, id) == nil)
    do {
        _ = try await User.findOrFail(db, id)
        Issue.record("findOrFail did not throw.")
    } catch let error as HTTPError {
        #expect(error.status == .notFound)
        #expect(error.message == "No query results for model User \(id).")
    }
    _ = try await test.getJSON("/api/users/\(id)").assertStatus(.notFound)
        .assertJSON("message", .string("No query results for model User \(id)."))
    try await test.assertDatabaseCount("users", 11)
}

/// Flow: A handler creates, reads, updates, lists and deletes models
///
/// Modules: models, query, database, sqlite-driver, database-package, kernel
///
/// 1. create a user with User.create; it gets an id and timestamps
/// 2. find it, change it and save it; updated_at changes
/// 3. list users with the query builder and pagination (Laravel JSON)
/// 4. delete one; findOrFail for its id gives 404
@Test("flow: A handler creates, reads, updates, lists and deletes models")
func flowCrudModels() async throws {
    try await withExampleApp { test in
        try await runCrudFlow(test)
    }
}

/// The same flow on Postgres. Set DATABASE_TEST_URL, for example
/// postgres://postgres:secret@127.0.0.1:55433/laraswift.
private func crudOnPostgres() async throws {
    let url = try #require(ProcessInfo.processInfo.environment["DATABASE_TEST_URL"])
    try await withExampleApp(environment: ["DATABASE_URL": url]) { test in
        // A Postgres database keeps its tables between runs: start from an empty schema.
        let captured = capturedOutput()
        #expect(await test.app.runCommand(["migrate:fresh", "--force"], output: captured.output) == 0, "\(captured.errors.text)")
        try await runCrudFlow(test)
    }
}

/// Flow: Writes in a transaction commit together or not at all
///
/// Modules: database, query, sqlite-driver, database-package, kernel
///
/// 1. a handler runs two writes in db.transaction and the second throws: neither row is stored
/// 2. a nested transaction that throws rolls back only its savepoint
/// 3. an afterCommit callback runs only after the outer commit
@Test("flow: Writes in a transaction commit together or not at all")
func flowTransaction() async throws {
    try await withExampleApp(override: { registrar in
        registrar.routes { router in
            // Two writes in one transaction. The second email is taken, so the second write throws.
            router.get("/tx/pair") { request in
                do {
                    try await request.db.transaction { tx in
                        _ = try await User.create(tx, User(name: "First", email: "pair@example.com", passwordHash: "-"))
                        _ = try await User.create(tx, User(name: "Second", email: "pair@example.com", passwordHash: "-"))
                    }
                    return Response.text("stored")
                } catch let error as DatabaseError {
                    return Response.text("rolled back: \(error.kind)").withStatus(HTTPResponse.Status(code: 409))
                }
            }
        }
    }) { test in
        let db = test.db

        // 1. The second write throws: neither row is stored.
        let pair = await test.get("/tx/pair")
        _ = try pair.assertStatus(HTTPResponse.Status(code: 409)).assertSee("rolled back: constraint")
        try await test.assertDatabaseCount("users", 0)
        try await test.assertDatabaseMissing("users", ["email": "pair@example.com"])
        // Without a failure both writes commit together.
        try await db.transaction { tx in
            #expect(tx.inTransaction)
            _ = try await User.create(tx, User(name: "First", email: "one@example.com", passwordHash: "-"))
            _ = try await User.create(tx, User(name: "Second", email: "two@example.com", passwordHash: "-"))
        }
        try await test.assertDatabaseCount("users", 2)
        #expect(db.inTransaction == false)

        // 2. A nested transaction that throws rolls back only its savepoint.
        try await db.transaction { tx in
            _ = try await User.create(tx, User(name: "Outer A", email: "outer-a@example.com", passwordHash: "-"))
            do {
                try await tx.transaction { inner in
                    _ = try await User.create(inner, User(name: "Inner", email: "inner@example.com", passwordHash: "-"))
                    throw PlannedFailure()
                }
                Issue.record("The nested transaction did not throw.")
            } catch is PlannedFailure {}
            _ = try await User.create(tx, User(name: "Outer B", email: "outer-b@example.com", passwordHash: "-"))
        }
        try await test.assertDatabaseHas("users", ["email": "outer-a@example.com"])
        try await test.assertDatabaseHas("users", ["email": "outer-b@example.com"])
        try await test.assertDatabaseMissing("users", ["email": "inner@example.com"])
        try await test.assertDatabaseCount("users", 4)

        // 3. afterCommit runs only after the outer commit, also when a nested transaction registered it.
        let events = Lines()
        try await db.transaction { tx in
            await tx.afterCommit { events.append("after commit (outer)") }
            try await tx.transaction { inner in
                await inner.afterCommit { events.append("after commit (nested)") }
                _ = try await User.create(inner, User(name: "Nested", email: "nested@example.com", passwordHash: "-"))
            }
            events.append("body done")
            #expect(events.all == ["body done"], "No callback may run before the commit.")
        }
        #expect(events.all == ["body done", "after commit (outer)", "after commit (nested)"])

        // A rolled back transaction never runs its callbacks.
        let skipped = Lines()
        do {
            try await db.transaction { tx in
                await tx.afterCommit { skipped.append("must not run") }
                _ = try await User.create(tx, User(name: "Lost", email: "lost@example.com", passwordHash: "-"))
                throw PlannedFailure()
            }
            Issue.record("The transaction did not throw.")
        } catch is PlannedFailure {}
        #expect(skipped.all.isEmpty)
        try await test.assertDatabaseMissing("users", ["email": "lost@example.com"])
    }
}

/// Flow: Form validation checks the database
///
/// Modules: database-validation, validation, query, database, kernel
///
/// 1. a form post with an email that exists fails unique and redirects back with the error
/// 2. a post with an unknown team_id fails exists
/// 3. a JSON client gets 422 with the same messages
@Test("flow: Form validation checks the database")
func flowDatabaseValidation() async throws {
    try await withExampleApp { test in
        let team = try await Team.create(test.db, Team(name: "Analysts"))
        let teamId = try #require(team.id)
        _ = try await User.create(test.db, User(name: "Ada Lovelace", email: "ada@example.com", passwordHash: "-"))
        let taken = "The email has already been taken."
        let unknownTeam = "The selected team id is invalid."

        // 1. A taken email: redirect back with the error and the old input.
        _ = try await test.get("/users/create").assertStatus(.ok)
        let duplicate = await test.post("/users", form: newUserForm(name: "Ada Two", email: "ada@example.com"))
        _ = try duplicate.assertRedirect(to: "/users/create").assertValidationErrors(["email"])
        let again = await test.followRedirect(duplicate)
        _ = try again.assertStatus(.ok).assertSee(taken)
        #expect(again.text.contains(#"value="ada@example.com""#))
        try await test.assertDatabaseCount("users", 1)

        // 2. An unknown team_id fails exists. The team id is not a sentence about a missing page.
        _ = try await test.get("/users/create").assertStatus(.ok)
        let wrongTeam = await test.post("/users", form: newUserForm(name: "Grace", email: "grace@example.com", teamId: "999"))
        _ = try wrongTeam.assertRedirect(to: "/users/create").assertValidationErrors(["team_id"])
        _ = try await test.followRedirect(wrongTeam).assertSee(unknownTeam)
        try await test.assertDatabaseMissing("users", ["email": "grace@example.com"])
        // An empty team id is allowed (nullable) and a known team passes.
        _ = try await test.get("/users/create").assertStatus(.ok)
        _ = try await test.post("/users", form: newUserForm(name: "Grace", email: "grace@example.com", teamId: "")).assertRedirect(to: "/users")
        try await test.assertDatabaseHas("users", ["email": "grace@example.com", "team_id": nil])
        _ = try await test.get("/users/create").assertStatus(.ok)
        _ = try await test.post("/users", form: newUserForm(name: "Linus", email: "linus@example.com", teamId: String(teamId))).assertRedirect(to: "/users")
        try await test.assertDatabaseHas("users", ["email": "linus@example.com", "team_id": teamId])

        // 3. A JSON client gets 422 with the same messages.
        let both = await test.json(.post, "/api/users", [
            "name": "Ada Three", "email": "ada@example.com", "password": "analytical", "password_confirmation": "analytical", "team_id": 999,
        ])
        _ = try both.assertStatus(.unprocessableContent)
            .assertValidationErrors(["email", "team_id"])
            .assertJSON("errors.email.0", .string(taken))
            .assertJSON("errors.team_id.0", .string(unknownTeam))
        let ok = await test.json(.post, "/api/users", [
            "name": "Ken", "email": "ken@example.com", "password": "analytical", "password_confirmation": "analytical", "team_id": .int(teamId),
        ])
        _ = try ok.assertStatus(.created).assertJSON("data.team_id", .int(teamId))
        try await test.assertDatabaseCount("users", 4)
    }
}

/// Flow: Pages show related models without hidden queries
///
/// Modules: models, query, database, views, kernel
///
/// 1. the users page lists each user with their posts, loaded in two queries
/// 2. a post page shows its author (belongsTo)
@Test("flow: Pages show related models without hidden queries")
func flowRelationships() async throws {
    // The test database is a counting driver over SQLite in memory. The override replaces the Database
    // service, which the migrations, the models and the handlers all use. Each SQL text goes into `statements`.
    // This counts the real queries, so a hidden query for each user would show up as an extra statement.
    let statements = Lines()
    let driver = CountingDriver(inner: try SQLiteDriver(url: "sqlite::memory:"), statements: statements)
    try await withExampleApp(override: { registrar in
        registrar.service(Database.self) { context in
            Database(driver: driver, clock: context.services.require((any WallClock).self))
        }
    }) { test in
        let db = test.db

        // Three users: two posts, one post and none.
        let ada = try await User.create(db, User(name: "Ada Lovelace", email: "ada@example.com", passwordHash: "-"))
        let grace = try await User.create(db, User(name: "Grace Hopper", email: "grace@example.com", passwordHash: "-"))
        _ = try await User.create(db, User(name: "Linus Torvalds", email: "linus@example.com", passwordHash: "-"))
        let notes = try await Post.create(db, Post(userId: try #require(ada.id), title: "Notes on the Engine", body: "Bernoulli numbers."))
        _ = try await Post.create(db, Post(userId: try #require(ada.id), title: "Poetical Science", body: "Flights of fancy."))
        _ = try await Post.create(db, Post(userId: try #require(grace.id), title: "The first bug", body: "A moth in a relay."))

        // 1. The users page: each user with their posts.
        statements.reset()
        let page = await test.get("/users")
        _ = try page.assertStatus(.ok).assertViewIs("users.index")
            .assertViewHas("users.0.name", "Ada Lovelace")
            .assertViewHas("users.0.posts.0.title", "Notes on the Engine")
            .assertViewHas("users.0.posts.1.title", "Poetical Science")
            .assertViewHas("users.1.posts.0.title", "The first bug")
            .assertViewHas("users.2.posts", [])
            .assertSee("Notes on the Engine")
            .assertSee("The first bug")
        // Three statements: the page count, the page of users, and ONE query for the posts of all users.
        // The relation query is "WHERE user_id IN (...)". A query for each user would give 3 post queries here.
        let postQueries = statements.all.filter { $0.contains(#"FROM "posts""#) }
        #expect(postQueries.count == 1, "\(statements.all)")
        #expect(postQueries.first?.contains(#""user_id" IN (?, ?, ?)"#) == true, "\(postQueries)")
        #expect(statements.all.count == 3, "\(statements.all)")

        // The number of statements does not grow with the number of users: 10 more users, still 3 statements.
        for number in 1...7 {
            let user = try await User.create(db, User(name: "User \(number)", email: "user\(number)@example.org", passwordHash: "-"))
            _ = try await Post.create(db, Post(userId: try #require(user.id), title: "Post \(number)", body: "-"))
        }
        statements.reset()
        _ = try await test.get("/users").assertStatus(.ok).assertViewHas("users.9.posts.0.title", "Post 7")
        #expect(statements.all.filter { $0.contains(#"FROM "posts""#) }.count == 1, "\(statements.all)")
        #expect(statements.all.count == 3, "\(statements.all)")

        // 2. The post page shows its author: the post, then the author (two statements, nothing else).
        statements.reset()
        let postPage = await test.get("/posts/\(try #require(notes.id))")
        _ = try postPage.assertStatus(.ok).assertViewIs("posts.show")
            .assertSee("Notes on the Engine")
            .assertSee("By Ada Lovelace")
            .assertViewHas("author.email", "ada@example.com")
        #expect(statements.all.count == 2, "\(statements.all)")
        #expect(statements.all.last?.contains(#"FROM "users""#) == true, "\(statements.all)")
        _ = try await test.get("/posts/999").assertStatus(.notFound)

    }
}

/// Flow: A feature test uses a fresh database
///
/// Modules: test-harness, database-package, migrations, sqlite-driver, kernel
///
/// 1. TestApp boots the app with SQLite in memory and the migrations run
/// 2. the test posts a form
/// 3. assertDatabaseHas finds the row; a second TestApp has an empty database
@Test("flow: A feature test uses a fresh database")
func flowDatabaseFeatureTest() async throws {
    // 1. The migrations ran at boot: the tables exist and are empty.
    try await withExampleApp { test in
        try await test.assertDatabaseCount("users", 0)
        try await test.assertDatabaseCount("posts", 0)
        let applied = try await test.db.rows("SELECT migration FROM migrations ORDER BY migration", [])
        #expect(applied.count == ExampleApp.migrations.count)

        // 2. The test posts a form.
        _ = try await test.get("/users/create").assertStatus(.ok)
        let response = await test.post("/users", form: newUserForm(name: "Ada Lovelace", email: "ada@example.com"))
        _ = try response.assertRedirect(to: "/users")

        // 3. assertDatabaseHas finds the row, and only the right values match.
        try await test.assertDatabaseHas("users", ["email": "ada@example.com", "name": "Ada Lovelace"])
        try await test.assertDatabaseHas("users", ["email": "ada@example.com", "team_id": nil])
        try await test.assertDatabaseMissing("users", ["email": "nobody@example.com"])
        try await test.assertDatabaseMissing("users", ["password_hash": "analytical"])
        try await test.assertDatabaseCount("users", 1)
        await #expect(throws: TestFailure.self) {
            try await test.assertDatabaseHas("users", ["email": "nobody@example.com"])
        }
        await #expect(throws: TestFailure.self) {
            try await test.assertDatabaseCount("users", 2)
        }

        // A second TestApp has its own empty database.
        try await withExampleApp { other in
            try await other.assertDatabaseCount("users", 0)
            try await other.assertDatabaseMissing("users", ["email": "ada@example.com"])
            try await test.assertDatabaseCount("users", 1)
        }
    }
}

/// Flow: Boot reports database problems together with the other problems
///
/// Modules: database-package, postgres-driver, kernel
///
/// 1. boot with DATABASE_URL=mysql://x and a duplicate route name: one BootError lists both
/// 2. boot with a Postgres URL that does not answer: the database check reports it
@Test("flow: Boot reports database problems together with the other problems")
func flowBootBadDatabase() async throws {
    // 1. An unsupported URL and a second route named "home": one BootError with both problems.
    let options = Options(
        app: ExampleWithDuplicateRoute(),
        packages: [DatabasePackage(migrations: ExampleApp.migrations)],
        viewEngine: leafViewEngine()
    )
    var issues: [String] = []
    do {
        _ = try await TestApp.boot(options, environment: ["DATABASE_URL": "mysql://x"], override: { _ in })
        Issue.record("The boot did not fail.")
    } catch {
        issues = error.issues
    }
    #expect(issues.count == 2, "\(issues)")
    #expect(issues.contains { $0.contains("DATABASE_URL must start with postgres://, postgresql:// or sqlite:.") }, "\(issues)")
    #expect(issues.contains { $0.contains("home") }, "\(issues)")

    // 2. A Postgres server that does not answer (port 1 is closed): the check reports it. The check waits 5 seconds at most.
    // The whole boot takes about 10 seconds: after the failed boot, the pool stops only when its own connect timeout (10 s) ends.
    let started = ContinuousClock.now
    var unreachable: [String] = []
    do {
        _ = try await TestApp.boot(
            exampleOptions(),
            environment: ["DATABASE_URL": "postgres://u:p@127.0.0.1:1/db"],
            override: { _ in }
        )
        Issue.record("The boot did not fail.")
    } catch {
        unreachable = error.issues
    }
    let elapsed = ContinuousClock.now - started
    #expect(unreachable.count == 1, "\(unreachable)")
    #expect(unreachable.first?.contains("Database: cannot connect") == true, "\(unreachable)")
    #expect(elapsed < .seconds(20), "The boot took \(elapsed).")
}

// MARK: - Postgres flows

/// The Postgres flows share one database, and each one starts with migrate:fresh. They run one after the other.
@Suite("flows on Postgres", .serialized, .enabled(if: ProcessInfo.processInfo.environment["DATABASE_TEST_URL"] != nil))
struct PostgresFlows {
    @Test("flow: models CRUD on Postgres")
    func crud() async throws {
        try await crudOnPostgres()
    }

    @Test("flow: An email that is too long gives 422 on Postgres")
    func longEmail() async throws {
        try await longEmailOnPostgres()
    }
}
