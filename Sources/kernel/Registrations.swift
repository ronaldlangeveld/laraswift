import LaraswiftConsole
import LaraswiftErrorHandling
import LaraswiftHttp
import LaraswiftRouting
import LaraswiftViews

/// Everything that packages and the app register at boot.
struct Registrations: Sendable {
    var webRoutes: [@Sendable (Router) -> Void] = []
    var apiRoutes: [@Sendable (Router) -> Void] = []
    var edits: [MiddlewareEdit] = []
    var services: [ServiceEntry] = []
    var commands: [@Sendable (App) -> any Command] = []
    var helpers: [String: ViewHelper] = [:]
    var directories: [String] = []
    var shared: [String: JSONValue] = [:]
    var renderers: [ErrorRenderer] = []
    var checks: [BootCheck] = []
    var background: [BackgroundEntry] = []
    var bootRoutes: [Route] = []
}

/// One change to a middleware group.
struct MiddlewareEdit: Sendable {
    enum Kind: Sendable {
        case append(any Middleware)
        case prepend(any Middleware)
        case replace(ObjectIdentifier, String, any Middleware)
        case remove(ObjectIdentifier, String)
    }

    var group: MiddlewareGroup
    var kind: Kind
}

/// One service factory, keyed by the registered type.
struct ServiceEntry: Sendable {
    var id: ObjectIdentifier
    var name: String
    var make: @Sendable (BootContext, inout Services) throws -> Void
}

/// One startup check.
struct BootCheck: Sendable {
    var name: String
    var run: @Sendable (App) async -> [String]
}

/// One background task.
struct BackgroundEntry: Sendable {
    var name: String
    var run: @Sendable (App) async throws -> Void
}

/// Applies the edits to the groups in order. Returns the problems.
func apply(_ edits: [MiddlewareEdit], to groups: inout [MiddlewareGroup: [any Middleware]]) -> [String] {
    var problems: [String] = []
    for edit in edits {
        var list = groups[edit.group] ?? []
        switch edit.kind {
        case .append(let middleware):
            list.append(middleware)
        case .prepend(let middleware):
            list.insert(middleware, at: 0)
        case .replace(let id, let name, let middleware):
            if let index = list.firstIndex(where: { ObjectIdentifier(type(of: $0)) == id }) {
                list[index] = middleware
            } else {
                problems.append("Cannot replace \(name): the \(edit.group.rawValue) middleware group does not contain it.")
            }
        case .remove(let id, let name):
            if list.contains(where: { ObjectIdentifier(type(of: $0)) == id }) {
                list.removeAll { ObjectIdentifier(type(of: $0)) == id }
            } else {
                problems.append("Cannot remove \(name): the \(edit.group.rawValue) middleware group does not contain it.")
            }
        }
        groups[edit.group] = list
    }
    return problems
}

/// Composes middleware around a handler. The first middleware runs first.
func compose(_ middleware: [any Middleware], _ handler: @escaping Handler) -> Handler {
    middleware.reversed().reduce(handler) { next, middleware in
        { request in try await middleware.handle(request, next: next) }
    }
}

/// The non-empty segments of a path.
func pathSegments(_ path: String) -> [String] {
    path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
}

/// Matches decoded request segments against a route path. Returns the parameters, or nil.
func match(_ routePath: String, _ segments: [String]) -> [String: String]? {
    let pattern = pathSegments(routePath)
    guard pattern.count == segments.count else { return nil }
    var parameters: [String: String] = [:]
    for (part, segment) in zip(pattern, segments) {
        if part.hasPrefix("{"), part.hasSuffix("}") {
            guard !segment.isEmpty else { return nil }
            parameters[String(part.dropFirst().dropLast())] = segment
        } else if part != segment {
            return nil
        }
    }
    return parameters
}

/// A copy of a response without its body. The status, the headers and the cookies stay.
func withoutBody(_ response: Response) -> Response {
    var copy = Response(status: response.status, headers: response.headers, body: [])
    for cookie in response.cookies {
        copy = copy.withCookie(cookie)
    }
    return copy
}

extension Registrar {
    /// Registers a boot step that changes state (for example migrations).
    public func bootStep(_ name: String, _ step: @escaping @Sendable (App) async -> [String]) {
        fatalError("NOT_IMPLEMENTED: kernel.bootStep")
    }
}
