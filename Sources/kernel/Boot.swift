import Foundation
import LaraswiftClock
import LaraswiftConfig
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

/// The boot steps of an app.
enum Boot {
    static func run(_ options: Options) async throws(BootError) -> App {
        // 1. Env and Config. The services need them, but the registrations and the
        //    routes do not: when Env or Config fails, boot still checks those, so that
        //    one BootError reports every problem together.
        var issues: [String] = []
        let process = options.environment ?? ProcessInfo.processInfo.environment
        var env: Env?
        do {
            env = try Env.load(path: options.envFile, process: process)
        } catch {
            issues.append("\(error.path):\(error.line): \(error.message)")
        }
        var config: Config?
        if let env {
            do {
                config = try Config.load(from: env)
            } catch {
                issues += error.issues
            }
        }

        // 2. Registrations: framework services first, then packages, then the app.
        let registrar = Registrar()
        registerFrameworkServices(registrar)
        for package in options.packages + [options.app] {
            do {
                try package.register(registrar)
            } catch {
                issues.append("\(package.name): \(error)")
            }
        }

        // 3. Routes.
        var registrations = registrar.registrations
        let web = Router(group: "web", prefix: "")
        for body in registrations.webRoutes {
            body(web)
        }
        let api = Router(group: "api", prefix: "/api")
        for body in registrations.apiRoutes {
            body(api)
        }
        issues += web.problems()
        issues += api.problems()
        let up = Route(method: .get, path: "/up", name: nil, group: "", middleware: [], excluded: [], wheres: [:]) { _ in
            Response.text("OK")
        }
        let routes = web.routes + api.routes + [up]
        registrar.bootRoutes = routes
        registrations = registrar.registrations

        // Without Env and Config, the later steps cannot run.
        guard let env, let config else {
            throw BootError(issues: issues)
        }

        // 4. Services, in registration order.
        var services = Services()
        for entry in registrations.services {
            let context = BootContext(config: config, env: env, services: services)
            do {
                try entry.make(context, &services)
            } catch {
                issues.append("Service \(entry.name): \(error)")
            }
        }
        guard
            let clock = services.get((any WallClock).self),
            let encrypter = services.get(Encrypter.self),
            let store = services.get((any SessionStore).self),
            let logger = services.get(Logger.self),
            let urls = services.get(URLGenerator.self)
        else {
            issues.append("The framework services (WallClock, Encrypter, SessionStore, Logger, URLGenerator) are not available.")
            throw BootError(issues: issues)
        }

        // 5. Middleware groups.
        var groups = defaultGroups(config: config, encrypter: encrypter, store: store, clock: clock)
        issues += apply(registrations.edits, to: &groups)

        // 6. Views.
        var helpers = standardViewHelpers()
        helpers["route"] = routeHelper(urls)
        helpers["url"] = urlHelper(urls)
        helpers.merge(registrations.helpers) { _, registered in registered }
        let directories = [config.view.path] + registrations.directories
        let views: any ViewEngine = options.viewEngine?(directories, config.view.cache, helpers) ?? MissingViewEngine()

        // 7. The app.
        let errors = HandleErrors(debug: config.app.debug, logger: logger, views: views, renderers: registrations.renderers)
        let app = App(
            config: config,
            env: env,
            options: options,
            groups: groups,
            routes: routes,
            fallback: web.fallbackHandler,
            views: views,
            shared: registrations.shared,
            errors: errors,
            logger: logger,
            commandFactories: registrations.commands,
            services: services
        )

        // 8. Background tasks, then commands and checks. The tasks start before the checks,
        //    because a check can need them (the database check needs a running pool).
        app.startBackground(registrations.background)
        await Task.yield()
        issues += app.makeConsole().problems()
        for check in registrations.checks {
            for text in await check.run(app) {
                issues.append("\(check.name): \(text)")
            }
        }
        // 9. Boot steps change state, so they run only when boot has no other problem.
        //    The first step with a problem stops the later steps.
        if issues.isEmpty {
            for step in registrations.bootSteps {
                let problems = await step.run(app)
                issues += problems.map { "\(step.name): \($0)" }
                if !problems.isEmpty { break }
            }
        }
        if !issues.isEmpty {
            await app.shutdown()
            throw BootError(issues: issues)
        }
        return app
    }

    static func registerFrameworkServices(_ registrar: Registrar) {
        registrar.service(Config.self) { $0.config }
        registrar.service(Env.self) { $0.env }
        registrar.service((any WallClock).self) { _ in SystemClock() }
        registrar.service(Encrypter.self) { context in
            Encrypter(key: context.config.app.key, cipher: context.config.app.cipher, previousKeys: context.config.app.previousKeys)
        }
        registrar.service(BcryptHasher.self) { context in
            try BcryptHasher(rounds: context.config.hashing.rounds)
        }
        registrar.service(Logger.self) { context in
            var logger = Logger(label: "laraswift")
            if let level = Logger.Level(rawValue: context.config.log.level) {
                logger.logLevel = level
            }
            return logger
        }
        registrar.service((any SessionStore).self) { context in
            let clock = context.services.require((any WallClock).self)
            switch context.config.session.driver {
            case .memory:
                return MemorySessionStore(clock: clock)
            case .cookie:
                return CookieSessionStore(encrypter: context.services.require(Encrypter.self), clock: clock)
            }
        }
        registrar.service(URLGenerator.self) { [registrar] context in
            URLGenerator(
                routes: registrar.bootRoutes,
                baseURL: context.config.app.url,
                keys: context.services.require(Encrypter.self).allKeys,
                clock: context.services.require((any WallClock).self)
            )
        }
    }

    static func defaultGroups(config: Config, encrypter: Encrypter, store: any SessionStore, clock: any WallClock) -> [MiddlewareGroup: [any Middleware]] {
        // The cookie session store encrypts its cookie itself.
        let cookieExceptions = config.session.driver == .cookie ? [config.session.cookie] : []
        return [
            .global: [
                TrustProxies(proxies: config.server.trustedProxies),
                TrustHosts(hosts: config.server.trustedHosts),
                HandleCors(config: config.cors),
                SpoofMethod(),
                TrimStrings(except: ["password", "password_confirmation", "current_password"]),
                ConvertEmptyStringsToNull(),
                SecurityHeaders(),
            ],
            .web: [
                EncryptCookies(encrypter: encrypter, except: cookieExceptions),
                StartSession(store: store, config: config.session, clock: clock),
                ValidateCSRFToken(encrypter: encrypter, except: []),
            ],
            .api: [],
        ]
    }

    static func routeHelper(_ urls: URLGenerator) -> ViewHelper {
        { arguments, _ in
            guard let name = arguments.first?.stringValue else {
                throw ViewHelperError(message: "route() needs a route name.")
            }
            var parameters: [String: String] = [:]
            if arguments.count > 1, case .object(let values) = arguments[1] {
                for (key, value) in values {
                    parameters[key] = plainText(value)
                }
            }
            return .value(.string(try urls.route(name, parameters)))
        }
    }

    static func urlHelper(_ urls: URLGenerator) -> ViewHelper {
        { arguments, _ in
            .value(.string(urls.to(arguments.first.map(plainText) ?? "/")))
        }
    }
}

/// A view helper was called with wrong arguments.
struct ViewHelperError: Error, CustomStringConvertible {
    var message: String
    var description: String { message }
}

/// The engine when the app has no view engine: every view is missing.
struct MissingViewEngine: ViewEngine {
    func render(_ name: String, context: ViewContext) async throws -> String {
        throw ViewNotFoundError(name: name)
    }
}

/// A JSON value as text for a URL.
func plainText(_ value: JSONValue) -> String {
    switch value {
    case .string(let text): text
    case .int(let number): String(number)
    case .double(let number): String(number)
    case .bool(let flag): flag ? "1" : "0"
    case .null: ""
    default: value.stringValue ?? ""
    }
}
