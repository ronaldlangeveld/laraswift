import LaraswiftHttp

/// Collects routes at boot.
public final class Router: Sendable {
    // stored properties

    /// A router for a middleware group ("web" or "api").
    public init(group: String, prefix: String) {
        fatalError("NOT_IMPLEMENTED: routing.makeRouter")
    }

    /// Registers a GET route.
    public func get(_ path: String, _ handler: @escaping Handler) -> RouteHandle {
        fatalError("NOT_IMPLEMENTED: routing.get")
    }

    /// Registers a POST route.
    public func post(_ path: String, _ handler: @escaping Handler) -> RouteHandle {
        fatalError("NOT_IMPLEMENTED: routing.post")
    }

    /// Registers a PUT route.
    public func put(_ path: String, _ handler: @escaping Handler) -> RouteHandle {
        fatalError("NOT_IMPLEMENTED: routing.put")
    }

    /// Registers a PATCH route.
    public func patch(_ path: String, _ handler: @escaping Handler) -> RouteHandle {
        fatalError("NOT_IMPLEMENTED: routing.patch")
    }

    /// Registers a DELETE route.
    public func delete(_ path: String, _ handler: @escaping Handler) -> RouteHandle {
        fatalError("NOT_IMPLEMENTED: routing.delete")
    }

    /// Registers a route for several methods.
    public func match(_ methods: [HTTPRequest.Method], _ path: String, _ handler: @escaping Handler) -> RouteHandle {
        fatalError("NOT_IMPLEMENTED: routing.match")
    }

    /// Registers routes with shared attributes.
    public func group(_ attributes: RouteGroup, _ body: (Router) -> Void) {
        fatalError("NOT_IMPLEMENTED: routing.group")
    }

    /// Sets the handler for unmatched requests.
    public func fallback(_ handler: @escaping Handler) {
        fatalError("NOT_IMPLEMENTED: routing.fallback")
    }

    /// The resolved routes.
    public var routes: [Route] {
        fatalError("NOT_IMPLEMENTED: routing.routes")
    }

    /// The fallback handler.
    public var fallbackHandler: Handler? {
        fatalError("NOT_IMPLEMENTED: routing.fallbackHandler")
    }

    /// Finds route definition errors for the startup check.
    public func problems() -> [String] {
        fatalError("NOT_IMPLEMENTED: routing.problems")
    }
}

/// Changes one registered route (name, middleware, without, patterns).
public final class RouteHandle: Sendable {
    // stored properties

    /// Names the route.
    public func name(_ name: String) -> RouteHandle {
        fatalError("NOT_IMPLEMENTED: routing.name")
    }

    /// Adds middleware to the route.
    public func middleware(_ middleware: any Middleware) -> RouteHandle {
        fatalError("NOT_IMPLEMENTED: routing.routeMiddleware")
    }

    /// Removes a group middleware type from this route.
    public func without(_ type: any Middleware.Type) -> RouteHandle {
        fatalError("NOT_IMPLEMENTED: routing.without")
    }

    /// Limits a parameter with a regular expression (Laravel where).
    public func whereParameter(_ name: String, matches pattern: String) -> RouteHandle {
        fatalError("NOT_IMPLEMENTED: routing.whereParameter")
    }
}

extension Route {

    /// Checks the where patterns.
    public func accepts(_ parameters: [String: String]) -> Bool {
        fatalError("NOT_IMPLEMENTED: routing.routeAccepts")
    }

    /// The {param} names in the path.
    public var parameterNames: [String] {
        fatalError("NOT_IMPLEMENTED: routing.parameterNames")
    }
}
