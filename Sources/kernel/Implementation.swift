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
import LaraswiftValidation
import LaraswiftViews
import LaraswiftWebMiddleware
import Logging

/// Collects the registrations of packages and the app at boot.
public final class Registrar: Sendable {
    // stored properties

    /// Registers web routes.
    public func routes(_ body: @escaping @Sendable (Router) -> Void) {
        fatalError("NOT_IMPLEMENTED: kernel.webRoutes")
    }

    /// Registers API routes.
    public func apiRoutes(_ body: @escaping @Sendable (Router) -> Void) {
        fatalError("NOT_IMPLEMENTED: kernel.apiRoutes")
    }

    /// Adds middleware at the end of a group.
    public func append(_ middleware: any Middleware, to group: MiddlewareGroup) {
        fatalError("NOT_IMPLEMENTED: kernel.appendMiddleware")
    }

    /// Adds middleware at the start of a group.
    public func prepend(_ middleware: any Middleware, to group: MiddlewareGroup) {
        fatalError("NOT_IMPLEMENTED: kernel.prependMiddleware")
    }

    /// Replaces middleware by its type.
    public func replace(_ type: any Middleware.Type, with middleware: any Middleware, in group: MiddlewareGroup) {
        fatalError("NOT_IMPLEMENTED: kernel.replaceMiddleware")
    }

    /// Removes middleware by its type.
    public func remove(_ type: any Middleware.Type, from group: MiddlewareGroup) {
        fatalError("NOT_IMPLEMENTED: kernel.removeMiddleware")
    }

    /// Registers a service factory.
    public func service<T: Sendable>(_ type: T.Type, _ make: @escaping @Sendable (BootContext) throws -> T) {
        fatalError("NOT_IMPLEMENTED: kernel.service")
    }

    /// Registers a console command.
    public func command(_ make: @escaping @Sendable (App) -> any Command) {
        fatalError("NOT_IMPLEMENTED: kernel.command")
    }

    /// Registers a template helper.
    public func viewHelper(_ name: String, _ helper: @escaping ViewHelper) {
        fatalError("NOT_IMPLEMENTED: kernel.viewHelper")
    }

    /// Adds a template folder.
    public func viewDirectory(_ path: String) {
        fatalError("NOT_IMPLEMENTED: kernel.viewDirectory")
    }

    /// Shares data with all views.
    public func share(_ key: String, _ value: JSONValue) {
        fatalError("NOT_IMPLEMENTED: kernel.share")
    }

    /// Registers a custom error renderer.
    public func errorRenderer(_ renderer: @escaping ErrorRenderer) {
        fatalError("NOT_IMPLEMENTED: kernel.errorRenderer")
    }

    /// Registers a startup check.
    public func check(_ name: String, _ check: @escaping @Sendable (App) async -> [String]) {
        fatalError("NOT_IMPLEMENTED: kernel.check")
    }
}

/// A booted app: config, services, routes, middleware and commands.
public final class App: Sendable {
    // stored properties

    /// Builds an app.
    public static func boot(_ options: Options) async throws(BootError) -> App {
        fatalError("NOT_IMPLEMENTED: kernel.boot")
    }

    /// The configuration.
    public var config: Config {
        fatalError("NOT_IMPLEMENTED: kernel.config")
    }

    /// The services.
    public var services: Services {
        fatalError("NOT_IMPLEMENTED: kernel.appServices")
    }

    /// All routes.
    public var routes: [Route] {
        fatalError("NOT_IMPLEMENTED: kernel.appRoutes")
    }

    /// Handles one request in memory.
    public func handle(_ request: Request) async -> Response {
        fatalError("NOT_IMPLEMENTED: kernel.handle")
    }

    /// Runs the HTTP server.
    public func serve() async throws {
        fatalError("NOT_IMPLEMENTED: kernel.serve")
    }

    /// Runs a console command.
    public func runCommand(_ arguments: [String], output: CommandOutput) async -> Int32 {
        fatalError("NOT_IMPLEMENTED: kernel.runCommand")
    }

    /// The entry point: the app binary is also the CLI.
    public static func main(_ options: Options, arguments: [String]) async -> Int32 {
        fatalError("NOT_IMPLEMENTED: kernel.main")
    }
}

extension Request {

    /// The app of a request.
    public var app: App {
        fatalError("NOT_IMPLEMENTED: kernel.requestApp")
    }
}
