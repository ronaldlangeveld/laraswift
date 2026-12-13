// Contract tests for kernel.

import Foundation
import HummingbirdTesting
import LaraswiftClock
import LaraswiftConfig
import LaraswiftConsole
import LaraswiftEncryption
import LaraswiftEnv
import LaraswiftErrorHandling
import LaraswiftHashing
import LaraswiftHttp
import LaraswiftMiddleware
import LaraswiftRouting
import LaraswiftSession
import LaraswiftUrls
import LaraswiftViews
import LaraswiftWebMiddleware
import Logging
import Testing
import struct Hummingbird.ByteBuffer
@testable import LaraswiftKernel

// MARK: Helpers

/// A test package that runs a closure.
struct TestPackage: Package {
    var name: String = "test-app"
    var body: @Sendable (Registrar) throws -> Void

    func register(_ registrar: Registrar) throws {
        try body(registrar)
    }
}

/// A thread-safe list for test records.
final class Recorder<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [T] = []

    func add(_ item: T) {
        lock.lock()
        defer { lock.unlock() }
        items.append(item)
    }

    var all: [T] {
        lock.lock()
        defer { lock.unlock() }
        return items
    }
}

enum A {}
enum B {}
enum C {}
enum D {}

/// A middleware that records its tag. Each tag type is a different middleware type.
struct Tag<T>: Middleware {
    let log: Recorder<String>

    func handle(_ request: Request, next: Next) async throws -> Response {
        log.add(String(describing: T.self))
        return try await next(request)
    }
}

struct FailingPackage: Package {
    struct Failure: Error, CustomStringConvertible {
        var description: String { "cannot register" }
    }

    var name: String { "broken-package" }

    func register(_ registrar: Registrar) throws {
        throw Failure()
    }
}

struct ExitCommand: Command {
    let code: Int32
    var signature: String { "exit:with" }
    var description: String { "Exits with a code" }

    func run(_ input: CommandInput, _ output: CommandOutput) async throws -> Int32 {
        code
    }
}

struct AppNameCommand: Command {
    let app: App
    var signature: String { "app:name" }
    var description: String { "Prints the app name" }

    func run(_ input: CommandInput, _ output: CommandOutput) async throws -> Int32 {
        output.line(app.config.app.name)
        return 0
    }
}

/// A view engine that renders the name and the sorted data as text.
struct EchoEngine: ViewEngine {
    func render(_ name: String, context: ViewContext) async throws -> String {
        let data = context.data.keys.sorted().map { "\($0)=\(context.data[$0]?.stringValue ?? "?")" }
        let token = context.csrfToken == nil ? "no-token" : "token"
        return "\(name)|\(token)|\(data.joined(separator: ","))"
    }
}

/// What the view engine factory received.
final class EngineProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var values: (directories: [String], cache: Bool, helpers: [String: ViewHelper])?

    func factory() -> Engine {
        Engine { directories, cache, helpers in
            self.lock.lock()
            self.values = (directories, cache, helpers)
            self.lock.unlock()
            return EchoEngine()
        }
    }

    var directories: [String] { lock.withLock { values?.directories ?? [] } }
    var helpers: [String: ViewHelper] { lock.withLock { values?.helpers ?? [:] } }
}

func baseEnvironment(_ extra: [String: String] = [:]) -> [String: String] {
    var environment = ["APP_KEY": EncryptionKey.generate().text, "SESSION_DRIVER": "memory"]
    environment.merge(extra) { _, new in new }
    return environment
}

func missingEnvFile() -> String {
    NSTemporaryDirectory() + "laraswift-kernel-missing-\(UUID().uuidString).env"
}

/// Wraps a view engine factory, so that a trailing closure always means the app body.
struct Engine {
    var factory: ViewEngineFactory

    static var echo: Engine { Engine { _, _, _ in EchoEngine() } }
}

func makeOptions(
    _ extra: [String: String] = [:],
    packages: [any Package] = [],
    viewEngine: Engine? = nil,
    _ body: @escaping @Sendable (Registrar) throws -> Void = { _ in }
) -> Options {
    Options(
        app: TestPackage(body: body),
        packages: packages,
        environment: baseEnvironment(extra),
        envFile: missingEnvFile(),
        viewEngine: viewEngine?.factory
    )
}

func bootApp(
    _ extra: [String: String] = [:],
    packages: [any Package] = [],
    viewEngine: Engine? = nil,
    _ body: @escaping @Sendable (Registrar) throws -> Void = { _ in }
) async throws -> App {
    try await App.boot(makeOptions(extra, packages: packages, viewEngine: viewEngine, body))
}

func bootIssues(_ options: Options) async -> [String] {
    do {
        _ = try await App.boot(options)
        return []
    } catch {
        return error.issues
    }
}

func send(_ app: App, _ method: HTTPRequest.Method, _ uri: String, headers: HTTPFields = [:], body: [UInt8] = []) async -> Response {
    await app.handle(Request(method: method, uri: uri, headers: headers, body: body, services: app.services))
}

func text(_ response: Response) -> String {
    String(decoding: response.body, as: UTF8.self)
}

func typeNames(_ middleware: [any Middleware]) -> [String] {
    middleware.map { String(describing: type(of: $0)) }
}

func captureOutput() -> (CommandOutput, Recorder<String>) {
    let lines = Recorder<String>()
    let output = CommandOutput(ansi: false, write: { lines.add($0) }, writeError: { lines.add($0) })
    return (output, lines)
}

func temporaryFile(_ contents: String?) throws -> String {
    let path = NSTemporaryDirectory() + "laraswift-kernel-\(UUID().uuidString).env"
    if let contents {
        try contents.write(toFile: path, atomically: true, encoding: .utf8)
    }
    return path
}

func freePort() -> Int {
    Int.random(in: 41_000...59_000)
}

/// Sends GET path to a live server. Retries until the server answers or the time is up.
func getLive(port: Int, _ path: String) async throws -> (status: HTTPResponse.Status, body: String) {
    var lastError: (any Error)?
    for _ in 0..<100 {
        let client = TestClient(host: "127.0.0.1", port: port, configuration: .init(timeout: .seconds(5)))
        client.connect()
        do {
            let response = try await client.get(path)
            try? await client.shutdown()
            let body = response.body.map { String(buffer: $0) } ?? ""
            return (response.status, body)
        } catch {
            lastError = error
            try? await client.shutdown()
            try await Task.sleep(for: .milliseconds(50))
        }
    }
    throw lastError ?? CancellationError()
}

// MARK: Registrar

@Suite("kernel.webRoutes")
struct WebRoutesContract {
    @Test("routes get the web middleware group")
    func routesGetTheWebMiddlewareGroup() async throws {
        let app = try await bootApp { registrar in
            registrar.routes { router in
                _ = router.get("/home") { _ in .text("home") }
            }
        }
        let route = try #require(app.routes.first { $0.path == "/home" })
        #expect(route.group == "web")
        #expect(typeNames(app.middleware(for: route)) == ["EncryptCookies", "StartSession", "ValidateCSRFToken"])
        let response = await send(app, .get, "/home")
        #expect(text(response) == "home")
        #expect(response.cookies.contains { $0.name == "laraswift_session" })
    }
}

@Suite("kernel.apiRoutes")
struct ApiRoutesContract {
    @Test("routes get the prefix /api, the name prefix api. is not added, and the api group")
    func routesGetThePrefixApiTheNamePrefixApiIsNotAddedAndTheApiGrou() async throws {
        let app = try await bootApp { registrar in
            registrar.apiRoutes { router in
                _ = router.get("/users") { _ in .text("users") }.name("users.index")
            }
        }
        let route = try #require(app.routes.first { $0.path == "/api/users" })
        #expect(route.name == "users.index")
        #expect(route.group == "api")
        #expect(app.middleware(for: route).isEmpty)
        let response = await send(app, .get, "/api/users")
        #expect(text(response) == "users")
        #expect(response.cookies.isEmpty)
    }
}

@Suite("kernel.appendMiddleware")
struct AppendMiddlewareContract {
    @Test("runs after the middleware already in the group")
    func runsAfterTheMiddlewareAlreadyInTheGroup() async throws {
        let log = Recorder<String>()
        let app = try await bootApp { registrar in
            registrar.append(Tag<A>(log: log), to: .api)
            registrar.append(Tag<B>(log: log), to: .api)
            registrar.append(Tag<C>(log: log), to: .global)
            registrar.apiRoutes { router in
                _ = router.get("/ping") { _ in
                    log.add("handler")
                    return .text("pong")
                }
            }
        }
        #expect(typeNames(app.groups[.global] ?? []).last == "Tag<C>")
        _ = await send(app, .get, "/api/ping")
        #expect(log.all == ["C", "A", "B", "handler"])
    }
}

@Suite("kernel.prependMiddleware")
struct PrependMiddlewareContract {
    @Test("runs before the middleware already in the group")
    func runsBeforeTheMiddlewareAlreadyInTheGroup() async throws {
        let log = Recorder<String>()
        let app = try await bootApp { registrar in
            registrar.append(Tag<A>(log: log), to: .api)
            registrar.prepend(Tag<B>(log: log), to: .api)
            registrar.prepend(Tag<C>(log: log), to: .global)
            registrar.apiRoutes { router in
                _ = router.get("/ping") { _ in .text("pong") }
            }
        }
        #expect(typeNames(app.groups[.global] ?? []).first == "Tag<C>")
        _ = await send(app, .get, "/api/ping")
        #expect(log.all == ["C", "B", "A"])
    }
}

@Suite("kernel.replaceMiddleware")
struct ReplaceMiddlewareContract {
    @Test("keeps the position of the replaced middleware")
    func keepsThePositionOfTheReplacedMiddleware() async throws {
        let log = Recorder<String>()
        let app = try await bootApp { registrar in
            registrar.replace(TrimStrings.self, with: Tag<A>(log: log), in: .global)
        }
        #expect(typeNames(app.groups[.global] ?? []) == [
            "TrustProxies", "TrustHosts", "HandleCors", "SpoofMethod", "Tag<A>", "ConvertEmptyStringsToNull", "SecurityHeaders",
        ])
        _ = await send(app, .get, "/up")
        #expect(log.all == ["A"])
    }

    @Test("adds a boot issue when the group has no middleware of that type")
    func addsABootIssueWhenTheGroupHasNoMiddlewareOfThatType() async throws {
        let issues = await bootIssues(makeOptions { registrar in
            registrar.replace(StartSession.self, with: Tag<A>(log: Recorder()), in: .api)
        })
        #expect(issues.count == 1)
        #expect(issues.first?.contains("StartSession") == true)
        #expect(issues.first?.contains("api") == true)
    }
}

@Suite("kernel.removeMiddleware")
struct RemoveMiddlewareContract {
    @Test("adds a boot issue when the group has no middleware of that type")
    func addsABootIssueWhenTheGroupHasNoMiddlewareOfThatType() async throws {
        let app = try await bootApp { registrar in
            registrar.remove(ValidateCSRFToken.self, from: .web)
        }
        #expect(typeNames(app.groups[.web] ?? []) == ["EncryptCookies", "StartSession"])

        let issues = await bootIssues(makeOptions { registrar in
            registrar.remove(Tag<D>.self, from: .global)
        })
        #expect(issues.count == 1)
        #expect(issues.first?.contains("Tag<D>") == true)
        #expect(issues.first?.contains("global") == true)
    }
}

@Suite("kernel.service")
struct ServiceContract {
    @Test("a later registration of the same type replaces an earlier one (fakes in tests)")
    func aLaterRegistrationOfTheSameTypeReplacesAnEarlierOneFakesInTe() async throws {
        let clock = TestClock(Date(timeIntervalSince1970: 1_000_000))
        let app = try await bootApp { registrar in
            registrar.service(Int.self) { _ in 1 }
            registrar.service(String.self) { context in "int=\(context.services.require(Int.self))" }
            registrar.service(Int.self) { _ in 2 }
            registrar.service((any WallClock).self) { _ in clock }
            registrar.apiRoutes { router in
                _ = router.get("/signed") { _ in .text("ok") }.name("signed")
            }
        }
        // The fake keeps the position of the first registration, so the String factory sees 2.
        #expect(app.services.require(String.self) == "int=2")
        #expect(app.services.require((any WallClock).self) as? TestClock === clock)
        // The URLGenerator (a framework factory after the clock) uses the fake clock.
        let urls = app.services.require(URLGenerator.self)
        let url = try urls.temporarySignedRoute("signed", expiresAt: clock.now().addingTimeInterval(60), [:])
        let uri = String(url.dropFirst("http://localhost".count))
        let host: HTTPFields = [HTTPField.Name("Host")!: "localhost"]
        #expect(urls.hasValidSignature(Request(method: .get, uri: uri, headers: host, body: [], services: app.services)))
        clock.advance(by: 120)
        #expect(!urls.hasValidSignature(Request(method: .get, uri: uri, headers: host, body: [], services: app.services)))
    }

    @Test("factories run in registration order and see the services made before them")
    func factoriesRunInRegistrationOrderAndSeeTheServicesMadeBeforeTh() async throws {
        let order = Recorder<String>()
        let app = try await bootApp(["APP_NAME": "Shop"]) { registrar in
            registrar.service(Int.self) { _ in
                order.add("int")
                return 40
            }
            registrar.service(String.self) { context in
                order.add("string")
                let config = context.services.require(Config.self)
                return "\(config.app.name)-\(context.services.require(Int.self) + 2)"
            }
            registrar.service(Bool.self) { context in
                order.add("bool")
                return context.services.get(Double.self) == nil
            }
        }
        #expect(order.all == ["int", "string", "bool"])
        #expect(app.services.require(String.self) == "Shop-42")
        #expect(app.services.require(Bool.self))
    }
}

@Suite("kernel.command")
struct CommandContract {
    @Test("the command gets the booted app")
    func theCommandGetsTheBootedApp() async throws {
        let app = try await bootApp(["APP_NAME": "Booted"]) { registrar in
            registrar.command { app in AppNameCommand(app: app) }
        }
        let (output, lines) = captureOutput()
        let code = await app.runCommand(["app:name"], output: output)
        #expect(code == 0)
        #expect(lines.all.joined().contains("Booted"))
    }
}

@Suite("kernel.viewHelper")
struct ViewHelperContract {
    @Test("replaces a helper with the same name")
    func replacesAHelperWithTheSameName() async throws {
        let probe = EngineProbe()
        _ = try await bootApp(viewEngine: probe.factory()) { registrar in
            registrar.viewHelper("shout") { _, _ in .value("first") }
            registrar.viewHelper("shout") { _, _ in .value("second") }
            registrar.viewHelper("url") { _, _ in .value("custom url") }
            registrar.apiRoutes { router in
                _ = router.get("/named") { _ in .text("") }.name("named")
            }
        }
        let helpers = probe.helpers
        #expect(try helpers["shout"]?([], ViewContext()) == .value("second"))
        #expect(try helpers["url"]?([], ViewContext()) == .value("custom url"))
        #expect(try helpers["route"]?(["named"], ViewContext()) == .value("http://localhost/api/named"))
        for (name, _) in standardViewHelpers() {
            #expect(helpers[name] != nil)
        }
    }
}

@Suite("kernel.viewDirectory")
struct ViewDirectoryContract {
    @Test("the app view folder is searched first, then these folders in registration order")
    func theAppViewFolderIsSearchedFirstThenTheseFoldersInRegistratio() async throws {
        let probe = EngineProbe()
        _ = try await bootApp(["VIEW_PATH": "/app/views"], packages: [
            TestPackage(name: "blog") { $0.viewDirectory("/blog/views") },
        ], viewEngine: probe.factory()) { registrar in
            registrar.viewDirectory("/first/views")
            registrar.viewDirectory("/second/views")
        }
        #expect(probe.directories == ["/app/views", "/blog/views", "/first/views", "/second/views"])
    }
}

@Suite("kernel.share")
struct ShareContract {
    struct ShareUser: Middleware {
        func handle(_ request: Request, next: Next) async throws -> Response {
            var request = request
            request.share("user", "request user")
            return try await next(request)
        }
    }

    @Test("request data and shared request data win over it")
    func requestDataAndSharedRequestDataWinOverIt() async throws {
        let app = try await bootApp(viewEngine: .echo) { registrar in
            registrar.share("site", "Shop")
            registrar.share("title", "Shared title")
            registrar.share("user", "shared user")
            registrar.apiRoutes { router in
                _ = router.get("/page") { _ in try .view("page", ["title": "Page title"]) }.middleware(ShareUser())
            }
        }
        let response = await send(app, .get, "/api/page")
        #expect(text(response) == "page|no-token|site=Shop,title=Page title,user=request user")
    }
}

@Suite("kernel.errorRenderer")
struct ErrorRendererContract {
    struct Teapot: Error {}

    @Test("renderers run in registration order")
    func renderersRunInRegistrationOrder() async throws {
        let calls = Recorder<String>()
        let app = try await bootApp { registrar in
            registrar.errorRenderer { error, _ in
                calls.add("first")
                return error is HTTPError ? nil : .text("first")
            }
            registrar.errorRenderer { _, _ in
                calls.add("second")
                return .text("second")
            }
            registrar.apiRoutes { router in
                _ = router.get("/teapot") { _ in throw Teapot() }
                _ = router.get("/http") { _ in throw HTTPError(status: .badRequest) }
            }
        }
        #expect(text(await send(app, .get, "/api/teapot")) == "first")
        #expect(calls.all == ["first"])
        #expect(text(await send(app, .get, "/api/http")) == "second")
        #expect(calls.all == ["first", "first", "second"])
    }
}

@Suite("kernel.check")
struct CheckContract {
    @Test("each returned text becomes a boot issue with the check name")
    func eachReturnedTextBecomesABootIssueWithTheCheckName() async throws {
        let issues = await bootIssues(makeOptions(["APP_NAME": "Checked"]) { registrar in
            registrar.check("database") { app in ["\(app.config.app.name) has no database", "no migrations"] }
            registrar.check("cache") { _ in [] }
        })
        #expect(issues == ["database: Checked has no database", "database: no migrations"])
    }
}

// MARK: Boot

@Suite("kernel.boot")
struct BootContract {
    @Test("reads options.environment (or the process environment) with options.envFile, and builds Config")
    func readsOptionsEnvironmentOrTheProcessEnvironmentWithOptionsEnv() async throws {
        let file = try temporaryFile("APP_NAME=FromFile\nAPP_URL=https://file.test\n")
        defer { try? FileManager.default.removeItem(atPath: file) }
        let options = Options(
            app: TestPackage { _ in },
            environment: baseEnvironment(["APP_NAME": "FromEnvironment"]),
            envFile: file
        )
        let app = try await App.boot(options)
        #expect(app.config.app.name == "FromEnvironment")
        #expect(app.config.app.url == "https://file.test")
        #expect(app.env.string("APP_URL") == "https://file.test")
    }

    @Test("registers the framework services (Config, Env, WallClock, Encrypter, BcryptHasher, SessionStore, URLGenerator, Logger), then runs the package hooks, then the app hooks")
    func registersTheFrameworkServicesConfigEnvWallclockEncrypterBcry() async throws {
        let order = Recorder<String>()
        let app = try await bootApp(["LOG_LEVEL": "warning"], packages: [
            TestPackage(name: "one") { registrar in
                order.add("one")
                registrar.service(String.self) { _ in "one" }
            },
            TestPackage(name: "two") { _ in order.add("two") },
        ]) { registrar in
            order.add("app")
            registrar.service(String.self) { _ in "app" }
        }
        #expect(order.all == ["one", "two", "app"])
        #expect(app.services.require(String.self) == "app")
        let services = app.services
        #expect(services.get(Config.self) == app.config)
        #expect(services.get(Env.self) != nil)
        #expect(services.get((any WallClock).self) is SystemClock)
        #expect(services.get(Encrypter.self) != nil)
        #expect(services.get(BcryptHasher.self) != nil)
        #expect(services.get((any SessionStore).self) is MemorySessionStore)
        #expect(services.get(URLGenerator.self) != nil)
        let logger = try #require(services.get(Logger.self))
        #expect(logger.label == "laraswift")
        #expect(logger.logLevel == .warning)

        let cookieApp = try await bootApp(["SESSION_DRIVER": "cookie"])
        #expect(cookieApp.services.get((any SessionStore).self) is CookieSessionStore)
    }

    @Test("sets the default groups: global (TrustProxies, TrustHosts, HandleCors, SpoofMethod, TrimStrings, ConvertEmptyStringsToNull, SecurityHeaders), web (EncryptCookies, StartSession, ValidateCSRFToken), api (empty)")
    func setsTheDefaultGroupsGlobalTrustproxiesTrusthostsHandlecorsSp() async throws {
        let app = try await bootApp()
        #expect(typeNames(app.groups[.global] ?? []) == [
            "TrustProxies", "TrustHosts", "HandleCors", "SpoofMethod", "TrimStrings", "ConvertEmptyStringsToNull", "SecurityHeaders",
        ])
        #expect(typeNames(app.groups[.web] ?? []) == ["EncryptCookies", "StartSession", "ValidateCSRFToken"])
        #expect(app.groups[.api]?.isEmpty == true)
    }

    @Test("registers GET /up, which returns 200 \"OK\"")
    func registersGetUpWhichReturns200Ok() async throws {
        let app = try await bootApp()
        let response = await send(app, .get, "/up")
        #expect(response.status == .ok)
        #expect(text(response) == "OK")
        #expect(app.routes.last?.path == "/up")
        #expect(app.routes.last?.method == .get)
    }

    @Test("collects every Env, Config, registration, route, command, service and check problem, and throws them together in one BootError")
    func collectsEveryEnvConfigRegistrationRouteCommandServiceAndChec() async throws {
        struct FactoryFailure: Error, CustomStringConvertible {
            var description: String { "no connection" }
        }
        let issues = await bootIssues(makeOptions(packages: [FailingPackage()]) { registrar in
            registrar.remove(Tag<A>.self, from: .web)
            registrar.service(Int.self) { _ in throw FactoryFailure() }
            registrar.check("disk") { _ in ["full"] }
        })
        #expect(issues.count == 4)
        #expect(issues.contains { $0.contains("broken-package") && $0.contains("cannot register") })
        #expect(issues.contains { $0.contains("Tag<A>") })
        #expect(issues.contains { $0.contains("Int") && $0.contains("no connection") })
        #expect(issues.contains("disk: full"))

        // Config problems.
        let configIssues = await bootIssues(Options(app: TestPackage { _ in }, environment: [:], envFile: missingEnvFile()))
        #expect(configIssues == ["APP_KEY is not set. Run key:generate."])

        // A Config problem does not hide the registration and route problems.
        let mixedIssues = await bootIssues(Options(app: FailingPackage(), environment: [:], envFile: missingEnvFile()))
        #expect(mixedIssues.contains("APP_KEY is not set. Run key:generate."))
        #expect(mixedIssues.contains { $0.contains("broken-package") })

        // Env file problems.
        let file = try temporaryFile("APP_NAME=\"unterminated\n")
        defer { try? FileManager.default.removeItem(atPath: file) }
        let envIssues = await bootIssues(Options(app: TestPackage { _ in }, environment: baseEnvironment(), envFile: file))
        #expect(envIssues.count == 1)
        #expect(envIssues.first?.hasPrefix(file) == true)
    }
}

@Suite("kernel.config")
struct ConfigContract {
    @Test("returns the Config built at boot")
    func returnsTheConfigBuiltAtBoot() async throws {
        let environment = baseEnvironment(["APP_NAME": "Configured", "SERVER_PORT": "9000"])
        let app = try await App.boot(Options(app: TestPackage { _ in }, environment: environment, envFile: missingEnvFile()))
        #expect(app.config == (try Config.load(from: Env(environment))))
        #expect(app.config.server.port == 9000)
    }
}

@Suite("kernel.appServices")
struct AppServicesContract {
    @Test("contains the App itself and every registered service")
    func containsTheAppItselfAndEveryRegisteredService() async throws {
        let app = try await bootApp { registrar in
            registrar.service(Int.self) { _ in 7 }
        }
        #expect(app.services.require(App.self) === app)
        #expect(app.services.require(Int.self) == 7)
    }
}

@Suite("kernel.appRoutes")
struct AppRoutesContract {
    @Test("returns web routes, then API routes, then /up")
    func returnsWebRoutesThenApiRoutesThenUp() async throws {
        let app = try await bootApp { registrar in
            registrar.apiRoutes { router in _ = router.get("/b") { _ in .text("b") } }
            registrar.routes { router in _ = router.get("/a") { _ in .text("a") } }
            registrar.routes { router in _ = router.post("/c") { _ in .text("c") } }
        }
        #expect(app.routes.map(\.path) == ["/a", "/c", "/api/b", "/up"])
    }
}

// MARK: Handle

@Suite("kernel.handle")
struct HandleContract {
    struct StatusProbe: Middleware {
        let log: Recorder<String>

        func handle(_ request: Request, next: Next) async throws -> Response {
            let response = try await next(request)
            log.add("saw \(response.status.code)")
            return response
        }
    }

    struct Boom: Middleware {
        func handle(_ request: Request, next: Next) async throws -> Response {
            throw HTTPError(status: .serviceUnavailable)
        }
    }

    @Test("runs the global group, then the route group and route middleware without the excluded types, then the handler")
    func runsTheGlobalGroupThenTheRouteGroupAndRouteMiddlewareWithout() async throws {
        let log = Recorder<String>()
        let app = try await bootApp { registrar in
            registrar.append(Tag<A>(log: log), to: .global)
            registrar.append(Tag<B>(log: log), to: .api)
            registrar.append(Tag<C>(log: log), to: .api)
            registrar.apiRoutes { router in
                _ = router.get("/run") { _ in
                    log.add("handler")
                    return .text("done")
                }
                .middleware(Tag<D>(log: log))
                .without(Tag<C>.self)
            }
        }
        let response = await send(app, .get, "/api/run")
        #expect(text(response) == "done")
        #expect(log.all == ["A", "B", "D", "handler"])
    }

    @Test("renders views inside the session middleware, and turns errors into responses inside the route middleware and around the global group")
    func rendersViewsInsideTheSessionMiddlewareAndTurnsErrorsIntoResp() async throws {
        let log = Recorder<String>()
        let app = try await bootApp(viewEngine: .echo) { registrar in
            registrar.routes { router in
                _ = router.get("/home") { _ in .view("home") }
                _ = router.get("/fail") { _ in throw HTTPError(status: .conflict) }.middleware(StatusProbe(log: log))
            }
        }
        // The view gets the CSRF token, so it renders while the session is open.
        let page = await send(app, .get, "/home")
        #expect(text(page) == "home|token|")
        // The route middleware sees a response, not an error.
        let failed = await send(app, .get, "/fail")
        #expect(failed.status == .conflict)
        #expect(log.all == ["saw 409"])

        // An error in the global group becomes a response too.
        let broken = try await bootApp { registrar in
            registrar.append(Boom(), to: .global)
        }
        #expect(await send(broken, .get, "/up").status == .serviceUnavailable)
    }

    @Test("sets the route parameters (percent-decoded); a GET route also answers HEAD with an empty body")
    func setsTheRouteParametersPercentDecodedAGetRouteAlsoAnswersHead() async throws {
        let app = try await bootApp { registrar in
            registrar.apiRoutes { router in
                _ = router.get("/users/{name}/posts/{id}") { request in
                    .text("\(request.parameter("name") ?? "-") \(request.parameter("id") ?? "-")")
                        .withHeader("X-Test", "yes")
                }
            }
        }
        let response = await send(app, .get, "/api/users/John%20Doe/posts/5?x=1")
        #expect(text(response) == "John Doe 5")
        let head = await send(app, .head, "/api/users/John%20Doe/posts/5")
        #expect(head.status == .ok)
        #expect(head.body.isEmpty)
        #expect(head.headers[HTTPField.Name("X-Test")!] == "yes")
    }

    @Test("returns 404 for no route (or the fallback handler) and for a where pattern that does not match, and 405 with Allow when only the method differs")
    func returns404ForNoRouteOrTheFallbackHandlerAndForAWherePatternT() async throws {
        let app = try await bootApp { registrar in
            registrar.apiRoutes { router in
                _ = router.get("/posts/{id}") { _ in .text("post") }.whereParameter("id", matches: "[0-9]+")
                _ = router.delete("/posts/{id}") { _ in .text("deleted") }.whereParameter("id", matches: "[0-9]+")
            }
        }
        #expect(await send(app, .get, "/missing").status == .notFound)
        #expect(await send(app, .get, "/api/posts/abc").status == .notFound)
        #expect(text(await send(app, .get, "/api/posts/12")) == "post")
        let wrongMethod = await send(app, .post, "/api/posts/12")
        #expect(wrongMethod.status == .methodNotAllowed)
        #expect(wrongMethod.headers[.allow] == "GET, DELETE, HEAD")

        let withFallback = try await bootApp { registrar in
            registrar.routes { router in
                router.fallback { _ in Response.text("fallback").withStatus(.notFound) }
            }
        }
        let fallback = await send(withFallback, .get, "/nothing/here")
        #expect(fallback.status == .notFound)
        #expect(text(fallback) == "fallback")
    }

    @Test("never throws")
    func neverThrows() async throws {
        struct Unexpected: Error {}
        let app = try await bootApp { registrar in
            registrar.apiRoutes { router in
                _ = router.get("/crash") { _ in throw Unexpected() }
            }
        }
        let response = await send(app, .get, "/api/crash")
        #expect(response.status == .internalServerError)
    }
}

// MARK: Serve

@Suite("kernel.serve")
struct ServeContract {
    @Test("listens on config.server host and port with Hummingbird")
    func listensOnConfigServerHostAndPortWithHummingbird() async throws {
        let port = freePort()
        let app = try await bootApp(["SERVER_HOST": "127.0.0.1", "SERVER_PORT": String(port)])
        let server = Task { try await app.serve() }
        defer { server.cancel() }
        let response = try await getLive(port: port, "/up")
        #expect(response.status == .ok)
        #expect(response.body == "OK")
    }

    @Test("rejects a body larger than config.server.maxBodySize with 413")
    func rejectsABodyLargerThanConfigServerMaxbodysizeWith413() async throws {
        let app = try await bootApp(["SERVER_MAX_BODY_SIZE": "16"]) { registrar in
            registrar.apiRoutes { router in
                _ = router.post("/echo") { request in .text(String(decoding: request.body, as: UTF8.self)) }
            }
        }
        try await app.makeServer(onRunning: nil).test(.router) { client in
            let small = try await client.execute(uri: "/api/echo", method: .post, body: ByteBuffer(string: "small"))
            #expect(small.status == .ok)
            #expect(String(buffer: small.body) == "small")
            let large = try await client.execute(uri: "/api/echo", method: .post, body: ByteBuffer(string: String(repeating: "x", count: 100)))
            #expect(large.status == .contentTooLarge)
        }
    }

    @Test("calls request.finish() after the response is written")
    func callsRequestFinishAfterTheResponseIsWritten() async throws {
        let events = Recorder<String>()
        let app = try await bootApp { registrar in
            registrar.apiRoutes { router in
                _ = router.get("/later") { request in
                    request.onFinish { events.add("finished") }
                    events.add("handled")
                    return .text("now")
                }
            }
        }
        try await app.makeServer(onRunning: nil).test(.router) { client in
            let response = try await client.execute(uri: "/api/later", method: .get)
            #expect(String(buffer: response.body) == "now")
            #expect(response.headers[.setCookie] == nil)
        }
        #expect(events.all == ["handled", "finished"])

        // A response cookie becomes one Set-Cookie header.
        let cookieApp = try await bootApp { registrar in
            registrar.apiRoutes { router in
                _ = router.get("/cookies") { _ in
                    Response.text("c")
                        .withCookie(Cookie(name: "a", value: "1"))
                        .withCookie(Cookie(name: "b", value: "2"))
                }
            }
        }
        try await cookieApp.makeServer(onRunning: nil).test(.live) { client in
            let response = try await client.execute(uri: "/api/cookies", method: .get)
            #expect(response.headers[values: .setCookie].count == 2)
            #expect(response.headers[values: .setCookie].first == Cookie(name: "a", value: "1").headerValue)
        }
    }

    @Test("stops gracefully on SIGINT and SIGTERM through ServiceLifecycle")
    func stopsGracefullyOnSigintAndSigtermThroughServicelifecycle() async throws {
        // Sending a real signal would also stop the servers of other tests in this process.
        // Task cancellation takes the same graceful shutdown path in the ServiceGroup.
        let app = try await bootApp(["SERVER_PORT": String(freePort())])
        let started = Recorder<Int>()
        let server = Task { try await app.runServer { port in started.add(port) } }
        for _ in 0..<200 where started.all.isEmpty {
            try await Task.sleep(for: .milliseconds(20))
        }
        let port = try #require(started.all.first)
        #expect(port > 0)
        #expect(try await getLive(port: port, "/up").body == "OK")
        server.cancel()
        try await server.value
    }
}

// MARK: Commands

@Suite("kernel.runCommand")
struct RunCommandContract {
    @Test("provides serve, route:list (method, URI, name, middleware; --json) and key:generate --show next to the registered commands")
    func providesServeRouteListMethodUriNameMiddlewareJsonAndKeyGener() async throws {
        let app = try await bootApp { registrar in
            registrar.command { _ in ExitCommand(code: 0) }
            registrar.routes { router in
                _ = router.get("/dashboard") { _ in .text("") }.name("dashboard")
            }
        }
        let (listOutput, listLines) = captureOutput()
        #expect(await app.runCommand([], output: listOutput) == 0)
        let list = listLines.all.joined()
        for name in ["serve", "route:list", "key:generate", "exit:with"] {
            #expect(list.contains(name))
        }

        let (tableOutput, tableLines) = captureOutput()
        #expect(await app.runCommand(["route:list"], output: tableOutput) == 0)
        let table = tableLines.all.joined()
        for part in ["Method", "URI", "Name", "Middleware", "/dashboard", "dashboard", "StartSession", "/up"] {
            #expect(table.contains(part))
        }

        let (jsonOutput, jsonLines) = captureOutput()
        #expect(await app.runCommand(["route:list", "--json"], output: jsonOutput) == 0)
        let json = try JSONDecoder().decode(JSONValue.self, from: Data(jsonLines.all.joined().utf8))
        guard case .array(let routes) = json else {
            Issue.record("route:list --json does not print an array")
            return
        }
        #expect(routes.count == 2)
        #expect(routes.first?.at("uri") == "/dashboard")
        #expect(routes.first?.at("name") == "dashboard")
        #expect(routes.first?.at("method") == "GET|HEAD")
        #expect(routes.first?.at("middleware") == ["EncryptCookies", "StartSession", "ValidateCSRFToken"])

        let (keyOutput, keyLines) = captureOutput()
        #expect(await app.runCommand(["key:generate", "--show"], output: keyOutput) == 0)
        let key = keyLines.all.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(key.hasPrefix("base64:"))
        #expect((try? EncryptionKey.parse(key)) != nil)
        #expect(!FileManager.default.fileExists(atPath: app.options.envFile))
    }

    @Test("returns the exit code of the command")
    func returnsTheExitCodeOfTheCommand() async throws {
        let app = try await bootApp { registrar in
            registrar.command { _ in ExitCommand(code: 7) }
        }
        let (output, _) = captureOutput()
        #expect(await app.runCommand(["exit:with"], output: output) == 7)
        #expect(await app.runCommand(["no:such-command"], output: output) != 0)
    }
}

@Suite("kernel.main")
struct MainContract {
    @Test("runs key:generate before boot, so it works without APP_KEY: it writes APP_KEY=base64:… into options.envFile (replaces the line or adds it)")
    func runsKeyGenerateBeforeBootSoItWorksWithoutAppKeyItWritesAppKe() async throws {
        let existing = try temporaryFile("APP_NAME=Demo\nAPP_KEY=old\nAPP_DEBUG=true\n")
        let missing = try temporaryFile(nil)
        defer {
            try? FileManager.default.removeItem(atPath: existing)
            try? FileManager.default.removeItem(atPath: missing)
        }
        let replaceOptions = Options(app: TestPackage { _ in }, environment: [:], envFile: existing)
        #expect(await App.main(replaceOptions, arguments: ["key:generate"]) == 0)
        let lines = try String(contentsOfFile: existing, encoding: .utf8).split(separator: "\n").map(String.init)
        #expect(lines.count == 3)
        #expect(lines[0] == "APP_NAME=Demo")
        #expect(lines[1].hasPrefix("APP_KEY=base64:"))
        #expect(lines[2] == "APP_DEBUG=true")

        let addOptions = Options(app: TestPackage { _ in }, environment: [:], envFile: missing)
        #expect(await App.main(addOptions, arguments: ["key:generate"]) == 0)
        let added = try String(contentsOfFile: missing, encoding: .utf8)
        #expect(added.hasPrefix("APP_KEY=base64:"))
        #expect(added.hasSuffix("\n"))

        // The key works: the app now boots with the file alone.
        let app = try await App.boot(Options(app: TestPackage { _ in }, environment: ["SESSION_DRIVER": "memory"], envFile: missing))
        #expect(app.config.app.key.text == String(added.dropFirst("APP_KEY=".count)).trimmingCharacters(in: .newlines))
    }

    @Test("prints each BootError issue and returns 1 when boot fails")
    func printsEachBooterrorIssueAndReturns1WhenBootFails() async throws {
        let options = Options(app: TestPackage { registrar in
            registrar.check("one") { _ in ["first issue"] }
        }, environment: baseEnvironment(), envFile: missingEnvFile())
        #expect(await App.main(options, arguments: ["route:list"]) == 1)
        let noKey = Options(app: TestPackage { _ in }, environment: [:], envFile: missingEnvFile())
        #expect(await App.main(noKey, arguments: []) == 1)
    }

    @Test("serves for no arguments or serve, and runs the command otherwise")
    func servesForNoArgumentsOrServeAndRunsTheCommandOtherwise() async throws {
        let commandOptions = makeOptions { registrar in
            registrar.command { _ in ExitCommand(code: 5) }
        }
        #expect(await App.main(commandOptions, arguments: ["exit:with"]) == 5)

        for arguments in [[], ["serve"]] {
            let port = freePort()
            let options = makeOptions(["SERVER_PORT": String(port)])
            let server = Task { await App.main(options, arguments: arguments) }
            let response = try await getLive(port: port, "/up")
            #expect(response.body == "OK")
            server.cancel()
            #expect(await server.value == 0)
        }
    }
}

@Suite("kernel.requestApp")
struct RequestAppContract {
    @Test("returns the App in request.services")
    func returnsTheAppInRequestServices() async throws {
        let app = try await bootApp { registrar in
            registrar.apiRoutes { router in
                _ = router.get("/name") { request in .text(request.app.config.app.name) }
            }
        }
        let request = Request(method: .get, uri: "/", headers: [:], body: [], services: app.services)
        #expect(request.app === app)
        #expect(text(await send(app, .get, "/api/name")) == app.config.app.name)
    }
}

// MARK: Background tasks

/// One captured log line.
struct LogLine: Sendable {
    var level: Logger.Level
    var message: String
}

/// A log handler that keeps every line.
struct CapturingLogHandler: LogHandler {
    let sink: Recorder<LogLine>
    var metadata: Logger.Metadata = [:]
    var logLevel: Logger.Level = .trace

    subscript(metadataKey key: String) -> Logger.Metadata.Value? {
        get { metadata[key] }
        set { metadata[key] = newValue }
    }

    func log(event: LogEvent) {
        sink.add(LogLine(level: event.level, message: "\(event.message)"))
    }
}

struct TaskFailure: Error, CustomStringConvertible {
    var description: String { "pool exploded" }
}

/// A background task that records its start, waits for cancellation, and then needs some time to stop.
func probeTask(_ name: String, _ events: Recorder<String>) -> @Sendable (App) async throws -> Void {
    { _ in
        events.add("start:\(name)")
        do {
            try await Task.sleep(for: .seconds(3600))
        } catch {
            events.add("cancelled:\(name)")
            // A detached task is not cancelled with this one, so this wait always runs to its end.
            await Task.detached { try? await Task.sleep(for: .milliseconds(100)) }.value
        }
        events.add("finished:\(name)")
    }
}

/// Polls until the condition holds. Returns false after five seconds.
func waitUntil(_ condition: @Sendable () -> Bool) async -> Bool {
    for _ in 0..<500 {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return condition()
}

@Suite("kernel.background")
struct BackgroundContract {
    @Test("boot starts each task after the services and before the checks, in registration order")
    func bootStartsEachTaskAfterTheServicesAndBeforeTheChecksInRegist() async throws {
        let events = Recorder<String>()
        let app = try await bootApp { registrar in
            registrar.background("first", probeTask("first", events))
            registrar.background("second", probeTask("second", events))
            registrar.service(Directory.self) { _ in
                events.add("service")
                return Directory()
            }
            registrar.check("tasks") { app in
                // The task bodies can run only after boot started them.
                let started = await waitUntil { events.all.contains("start:first") && events.all.contains("start:second") }
                events.add(started ? "check:tasks-running" : "check:tasks-missing")
                return []
            }
        }
        let all = events.all
        #expect(all.first == "service")
        #expect(all.contains("check:tasks-running"))
        #expect(!all.contains("check:tasks-missing"))
        #expect(all.firstIndex(of: "check:tasks-running")! > all.firstIndex(of: "start:first")!)
        #expect(all.firstIndex(of: "check:tasks-running")! > all.firstIndex(of: "start:second")!)
        // The tasks stay alive after boot until shutdown.
        #expect(!all.contains("finished:first"))
        await app.shutdown()
        #expect(events.all.contains("finished:first"))
        #expect(events.all.contains("finished:second"))
    }

    @Test("a task that throws is logged at error level with its name")
    func aTaskThatThrowsIsLoggedAtErrorLevelWithItsName() async throws {
        let lines = Recorder<LogLine>()
        let app = try await bootApp { registrar in
            registrar.service(Logger.self) { _ in Logger(label: "test", factory: { _ in CapturingLogHandler(sink: lines) }) }
            registrar.background("database-pool") { _ in throw TaskFailure() }
            registrar.background("quiet") { _ in }
        }
        let logged = await waitUntil { !lines.all.isEmpty }
        #expect(logged)
        let line = try #require(lines.all.first)
        #expect(line.level == .error)
        #expect(line.message.contains("database-pool"))
        #expect(line.message.contains("pool exploded"))
        // A task that returns or is cancelled is not an error, and boot did not fail.
        #expect(lines.all.count == 1)
        await app.shutdown()
        #expect(lines.all.count == 1)
        #expect(text(await send(app, .get, "/up")) == "OK")
    }

    @Test("when boot throws BootError after the tasks started, it cancels them and waits for them first")
    func whenBootThrowsBooterrorAfterTheTasksStartedItCancelsThemAndW() async throws {
        let events = Recorder<String>()
        let options = makeOptions { registrar in
            registrar.background("pool", probeTask("pool", events))
            registrar.check("database") { _ in
                _ = await waitUntil { events.all.contains("start:pool") }
                return ["cannot connect"]
            }
        }
        do {
            _ = try await App.boot(options)
            Issue.record("boot must throw")
        } catch {
            #expect(error.issues == ["database: cannot connect"])
        }
        // The task needs 100 ms to stop after the cancel: boot waited for it.
        #expect(events.all == ["start:pool", "cancelled:pool", "finished:pool"])
    }
}

/// A service that tells the order of boot.
struct Directory: Sendable {}

@Suite("kernel.shutdown")
struct ShutdownContract {
    @Test("cancels every background task and waits until each one returns")
    func cancelsEveryBackgroundTaskAndWaitsUntilEachOneReturns() async throws {
        let events = Recorder<String>()
        let app = try await bootApp { registrar in
            registrar.background("one", probeTask("one", events))
            registrar.background("two", probeTask("two", events))
        }
        #expect(await waitUntil { events.all.filter { $0.hasPrefix("start:") }.count == 2 })
        await app.shutdown()
        // Every task is finished when shutdown returns, although each one needs 100 ms to stop.
        #expect(Set(events.all) == ["start:one", "start:two", "cancelled:one", "cancelled:two", "finished:one", "finished:two"])
        #expect(events.all.count == 6)
    }

    @Test("a second call returns at once")
    func aSecondCallReturnsAtOnce() async throws {
        let events = Recorder<String>()
        let app = try await bootApp { registrar in
            registrar.background("one", probeTask("one", events))
        }
        await app.shutdown()
        let before = events.all
        let clock = ContinuousClock()
        let elapsed = await clock.measure { await app.shutdown() }
        #expect(elapsed < .milliseconds(50))
        #expect(events.all == before)
        // An app without tasks also stops at once.
        let plain = try await bootApp()
        await plain.shutdown()
        await plain.shutdown()
    }

    @Test("serve() calls it after a graceful shutdown, and App.main calls it after the command or the server ends")
    func serveCallsItAfterAGracefulShutdownAndAppMainCallsItAfterTheC() async throws {
        // serve()
        let serveEvents = Recorder<String>()
        let port = freePort()
        let app = try await bootApp(["SERVER_HOST": "127.0.0.1", "SERVER_PORT": String(port)]) { registrar in
            registrar.background("pool", probeTask("pool", serveEvents))
        }
        let server = Task { try await app.serve() }
        let response = try await getLive(port: port, "/up")
        #expect(response.body == "OK")
        #expect(!serveEvents.all.contains("finished:pool"))
        server.cancel()
        try await server.value
        #expect(serveEvents.all.contains("finished:pool"))

        // App.main with a command.
        let commandEvents = Recorder<String>()
        let commandOptions = makeOptions { registrar in
            registrar.background("pool", probeTask("pool", commandEvents))
            registrar.command { _ in ExitCommand(code: 5) }
        }
        #expect(await App.main(commandOptions, arguments: ["exit:with"]) == 5)
        #expect(commandEvents.all == ["start:pool", "cancelled:pool", "finished:pool"])

        // App.main with the server.
        let mainEvents = Recorder<String>()
        let mainPort = freePort()
        let mainOptions = makeOptions(["SERVER_PORT": String(mainPort)]) { registrar in
            registrar.background("pool", probeTask("pool", mainEvents))
        }
        let main = Task { await App.main(mainOptions, arguments: ["serve"]) }
        _ = try await getLive(port: mainPort, "/up")
        main.cancel()
        #expect(await main.value == 0)
        #expect(mainEvents.all == ["start:pool", "cancelled:pool", "finished:pool"])
    }
}

@Suite("kernel.bootStep")
struct BootStepContract {
    @Test("runs after every check, in registration order, and only when boot has no other problem")
    func runsAfterEveryCheckInRegistrationOrderAndOnlyWhenBootHasNoOt() async throws {
        // Without a problem: the checks first, then the steps in registration order.
        let events = Recorder<String>()
        let app = try await bootApp { registrar in
            registrar.bootStep("one") { _ in
                events.add("step:one")
                return []
            }
            registrar.check("first") { _ in
                events.add("check:first")
                return []
            }
            registrar.bootStep("two") { _ in
                events.add("step:two")
                return []
            }
            registrar.check("second") { _ in
                events.add("check:second")
                return []
            }
        }
        await app.shutdown()
        #expect(events.all == ["check:first", "check:second", "step:one", "step:two"])

        // A check problem, a registration problem or a route problem: no step runs.
        let ran = Recorder<String>()
        let step: @Sendable (App) async -> [String] = { _ in
            ran.add("step")
            return []
        }
        let checkIssues = await bootIssues(makeOptions { registrar in
            registrar.check("db") { _ in ["broken"] }
            registrar.bootStep("migrate", step)
        })
        #expect(checkIssues == ["db: broken"])
        let routeIssues = await bootIssues(makeOptions { registrar in
            registrar.routes { router in
                _ = router.get("/a") { _ in .text("a") }.name("same")
                _ = router.get("/b") { _ in .text("b") }.name("same")
            }
            registrar.bootStep("migrate", step)
        })
        #expect(!routeIssues.isEmpty)
        let packageIssues = await bootIssues(makeOptions(packages: [FailingPackage()]) { registrar in
            registrar.bootStep("migrate", step)
        })
        #expect(!packageIssues.isEmpty)
        #expect(ran.all.isEmpty)
    }

    @Test("its problems fail the boot like check problems")
    func itsProblemsFailTheBootLikeCheckProblems() async throws {
        let ran = Recorder<String>()
        let issues = await bootIssues(makeOptions { registrar in
            registrar.bootStep("migrate") { _ in
                ran.add("migrate")
                return ["cannot run", "second problem"]
            }
            registrar.bootStep("later") { _ in
                ran.add("later")
                return []
            }
        })
        #expect(issues == ["migrate: cannot run", "migrate: second problem"])
        // The first failing step stops the later steps.
        #expect(ran.all == ["migrate"])
    }
}

@Suite("kernel.appLifetime")
struct AppLifetimeContract {
    /// Boots an app with a background task and drops it without shutdown.
    private func bootAndRelease(_ events: Recorder<String>) async throws -> WeakApp {
        let app = try await bootApp { registrar in
            registrar.background("pool", probeTask("pool", events))
        }
        #expect(await waitUntil { events.all.contains("start:pool") })
        return WeakApp(app)
    }

    @Test("an app that is not shut down cancels its background tasks when it is freed")
    func anAppThatIsNotShutDownCancelsItsBackgroundTasksWhenItIsFreed() async throws {
        let events = Recorder<String>()
        let weak = try await bootAndRelease(events)
        #expect(await waitUntil { events.all.contains("cancelled:pool") })
        #expect(await waitUntil { weak.app == nil })
    }
}

/// A weak reference to an app, so that a test can check that the app is freed.
final class WeakApp: @unchecked Sendable {
    weak var app: App?
    init(_ app: App) { self.app = app }
}
