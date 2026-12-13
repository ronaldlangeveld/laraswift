import Foundation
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
public final class Registrar: @unchecked Sendable {
    private let lock = NSLock()
    private var state = Registrations()

    init() {}

    /// Registers web routes.
    public func routes(_ body: @escaping @Sendable (Router) -> Void) {
        mutate { $0.webRoutes.append(body) }
    }

    /// Registers API routes.
    public func apiRoutes(_ body: @escaping @Sendable (Router) -> Void) {
        mutate { $0.apiRoutes.append(body) }
    }

    /// Adds middleware at the end of a group.
    public func append(_ middleware: any Middleware, to group: MiddlewareGroup) {
        mutate { $0.edits.append(MiddlewareEdit(group: group, kind: .append(middleware))) }
    }

    /// Adds middleware at the start of a group.
    public func prepend(_ middleware: any Middleware, to group: MiddlewareGroup) {
        mutate { $0.edits.append(MiddlewareEdit(group: group, kind: .prepend(middleware))) }
    }

    /// Replaces middleware by its type.
    public func replace(_ type: any Middleware.Type, with middleware: any Middleware, in group: MiddlewareGroup) {
        let id = ObjectIdentifier(type)
        let name = String(describing: type)
        mutate { $0.edits.append(MiddlewareEdit(group: group, kind: .replace(id, name, middleware))) }
    }

    /// Removes middleware by its type.
    public func remove(_ type: any Middleware.Type, from group: MiddlewareGroup) {
        let id = ObjectIdentifier(type)
        let name = String(describing: type)
        mutate { $0.edits.append(MiddlewareEdit(group: group, kind: .remove(id, name))) }
    }

    /// Registers a service factory.
    public func service<T: Sendable>(_ type: T.Type, _ make: @escaping @Sendable (BootContext) throws -> T) {
        let entry = ServiceEntry(id: ObjectIdentifier(type), name: String(describing: type)) { context, services in
            let value = try make(context)
            services.set(value)
        }
        mutate { state in
            if let index = state.services.firstIndex(where: { $0.id == entry.id }) {
                state.services[index] = entry
            } else {
                state.services.append(entry)
            }
        }
    }

    /// Registers a console command.
    public func command(_ make: @escaping @Sendable (App) -> any Command) {
        mutate { $0.commands.append(make) }
    }

    /// Registers a template helper.
    public func viewHelper(_ name: String, _ helper: @escaping ViewHelper) {
        mutate { $0.helpers[name] = helper }
    }

    /// Adds a template folder.
    public func viewDirectory(_ path: String) {
        mutate { $0.directories.append(path) }
    }

    /// Shares data with all views.
    public func share(_ key: String, _ value: JSONValue) {
        mutate { $0.shared[key] = value }
    }

    /// Registers a custom error renderer.
    public func errorRenderer(_ renderer: @escaping ErrorRenderer) {
        mutate { $0.renderers.append(renderer) }
    }

    /// Registers a task that runs while the app is alive (for example a connection pool).
    public func background(_ name: String, _ run: @escaping @Sendable (App) async throws -> Void) {
        mutate { $0.background.append(BackgroundEntry(name: name, run: run)) }
    }

    /// Registers a startup check.
    public func check(_ name: String, _ check: @escaping @Sendable (App) async -> [String]) {
        mutate { $0.checks.append(BootCheck(name: name, run: check)) }
    }

    // MARK: Internal

    var registrations: Registrations {
        lock.lock()
        defer { lock.unlock() }
        return state
    }

    /// The routes that the URLGenerator factory uses. The kernel sets them before it runs the factories.
    var bootRoutes: [Route] {
        get { registrations.bootRoutes }
        set { mutate { $0.bootRoutes = newValue } }
    }

    private func mutate(_ body: (inout Registrations) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        body(&state)
    }
}

/// A booted app: config, services, routes, middleware and commands.
public final class App: Sendable {
    let env: Env
    let options: Options
    let groups: [MiddlewareGroup: [any Middleware]]
    let allRoutes: [Route]
    let fallback: Handler?
    let views: any ViewEngine
    let shared: [String: JSONValue]
    let errors: HandleErrors
    let logger: Logger
    let commandFactories: [@Sendable (App) -> any Command]
    private let configValue: Config
    // Written once during boot, before the app is returned. Read only after that.
    nonisolated(unsafe) private var servicesValue: Services
    // The background tasks. The lock guards them: boot, shutdown and serve can run on different threads.
    private let taskLock = NSLock()
    nonisolated(unsafe) private var tasks: [Task<Void, Never>] = []

    init(
        config: Config,
        env: Env,
        options: Options,
        groups: [MiddlewareGroup: [any Middleware]],
        routes: [Route],
        fallback: Handler?,
        views: any ViewEngine,
        shared: [String: JSONValue],
        errors: HandleErrors,
        logger: Logger,
        commandFactories: [@Sendable (App) -> any Command],
        services: Services
    ) {
        self.configValue = config
        self.env = env
        self.options = options
        self.groups = groups
        self.allRoutes = routes
        self.fallback = fallback
        self.views = views
        self.shared = shared
        self.errors = errors
        self.logger = logger
        self.commandFactories = commandFactories
        var services = services
        self.servicesValue = services
        services.set(self)
        self.servicesValue = services
    }

    /// Builds an app.
    public static func boot(_ options: Options) async throws(BootError) -> App {
        try await Boot.run(options)
    }

    /// The configuration.
    public var config: Config {
        configValue
    }

    /// The services.
    public var services: Services {
        servicesValue
    }

    /// All routes.
    public var routes: [Route] {
        allRoutes
    }

    /// Handles one request in memory.
    public func handle(_ request: Request) async -> Response {
        let chain = compose(groups[.global] ?? []) { [self] request in
            try await dispatch(request)
        }
        var response: Response
        do {
            response = try await errors.handle(request, next: chain)
        } catch {
            response = await errors.render(error, request: request)
        }
        if request.method == .head {
            response = withoutBody(response)
        }
        return response
    }

    /// Runs the HTTP server.
    public func serve() async throws {
        do {
            try await runServer(onRunning: nil)
        } catch {
            await shutdown()
            throw error
        }
        await shutdown()
    }

    /// Stops the background tasks.
    public func shutdown() async {
        let running = taskLock.withLock {
            let running = tasks
            tasks = []
            return running
        }
        for task in running {
            task.cancel()
        }
        for task in running {
            await task.value
        }
    }

    /// Runs a console command.
    public func runCommand(_ arguments: [String], output: CommandOutput) async -> Int32 {
        await makeConsole().run(arguments, output: output)
    }

    /// The entry point: the app binary is also the CLI.
    public static func main(_ options: Options, arguments: [String]) async -> Int32 {
        if arguments.first == "key:generate", !arguments.contains("--show") {
            do {
                try writeKey(EncryptionKey.generate(), to: options.envFile)
                writeStandardOutput("Application key set successfully.\n")
                return 0
            } catch {
                writeStandardError("Could not write the key to \(options.envFile): \(error)\n")
                return 1
            }
        }
        let app: App
        do {
            app = try await boot(options)
        } catch {
            for issue in error.issues {
                writeStandardError(issue + "\n")
            }
            return 1
        }
        let code: Int32
        if arguments.isEmpty || arguments == ["serve"] {
            do {
                try await app.serve()
                code = 0
            } catch {
                writeStandardError("The server stopped with an error: \(error)\n")
                code = 1
            }
        } else {
            code = await app.runCommand(arguments, output: standardCommandOutput())
        }
        await app.shutdown()
        return code
    }

    // MARK: Internal

    /// Starts the background tasks in order. They are unstructured tasks that the app owns until shutdown.
    func startBackground(_ entries: [BackgroundEntry]) {
        let started = entries.map { entry in
            Task { [logger] in
                do {
                    try await entry.run(self)
                } catch is CancellationError {
                    // A normal stop.
                } catch {
                    logger.error("Background task \(entry.name) failed: \(error)", metadata: ["task": "\(entry.name)"])
                }
            }
        }
        taskLock.withLock { tasks += started }
    }

    func makeConsole() -> Console {
        let builtIns: [any Command] = [
            ServeCommand(app: self),
            RouteListCommand(app: self),
            KeyGenerateCommand(envFile: options.envFile),
        ]
        return Console(name: config.app.name, commands: builtIns + commandFactories.map { $0(self) })
    }

    /// Turns an error into a response with the outer error handler.
    func renderError(_ error: any Error, request: Request) async -> Response {
        await errors.render(error, request: request)
    }

    /// The effective middleware of a route: group middleware, then route middleware, without the excluded types.
    func middleware(for route: Route) -> [any Middleware] {
        let group = MiddlewareGroup(rawValue: route.group).flatMap { groups[$0] } ?? []
        return (group + route.middleware).filter { !route.excluded.contains(ObjectIdentifier(type(of: $0))) }
    }

    private func dispatch(_ request: Request) async throws -> Response {
        let segments = pathSegments(request.path).map { $0.removingPercentEncoding ?? $0 }
        var allowed: [HTTPRequest.Method] = []
        for route in allRoutes {
            guard let parameters = match(route.path, segments), route.accepts(parameters) else { continue }
            let methodMatches = route.method == request.method || (request.method == .head && route.method == .get)
            guard methodMatches else {
                allowed.append(route.method)
                continue
            }
            var request = request
            request.parameters = parameters
            return try await run(middleware(for: route), handler: route.handler, request: request)
        }
        if !allowed.isEmpty {
            var methods: [HTTPRequest.Method] = []
            for method in allowed where !methods.contains(method) {
                methods.append(method)
            }
            if methods.contains(.get), !methods.contains(.head) {
                methods.append(.head)
            }
            var headers = HTTPFields()
            headers[.allow] = methods.map(\.rawValue).joined(separator: ", ")
            throw HTTPError(status: .methodNotAllowed, headers: headers)
        }
        if let fallback {
            return try await run(groups[.web] ?? [], handler: fallback, request: request)
        }
        throw HTTPError(status: .notFound)
    }

    private func run(_ middleware: [any Middleware], handler: @escaping Handler, request: Request) async throws -> Response {
        let stack = middleware + [ViewRenderer(engine: views, shared: shared), errors]
        return try await compose(stack, handler)(request)
    }
}

extension Request {

    /// The app of a request.
    public var app: App {
        services.require(App.self)
    }
}
