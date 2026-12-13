import Foundation
import LaraswiftHttp

/// Collects routes at boot.
public final class Router: @unchecked Sendable {
    /// One registered route and the group name prefix that `RouteHandle.name` adds.
    struct Entry {
        var route: Route
        var namePrefix: String
        /// The registration that added this route. One `match` call adds
        /// several routes with one registration.
        var registration: Int
    }

    private let lock = NSLock()
    // All mutable state below is guarded by `lock`.
    private var entries: [Entry] = []
    private var fallbackStorage: Handler?
    private var registrations = 0
    /// The stack of resolved group attributes. The last item applies to new routes.
    private var stack: [RouteGroup]
    private let groupName: String

    /// A router for a middleware group ("web" or "api").
    public init(group: String, prefix: String) {
        self.groupName = group
        self.stack = [RouteGroup(prefix: PathTools.join("", prefix))]
    }

    /// Registers a GET route.
    @discardableResult
    public func get(_ path: String, _ handler: @escaping Handler) -> RouteHandle {
        match([.get], path, handler)
    }

    /// Registers a POST route.
    @discardableResult
    public func post(_ path: String, _ handler: @escaping Handler) -> RouteHandle {
        match([.post], path, handler)
    }

    /// Registers a PUT route.
    @discardableResult
    public func put(_ path: String, _ handler: @escaping Handler) -> RouteHandle {
        match([.put], path, handler)
    }

    /// Registers a PATCH route.
    @discardableResult
    public func patch(_ path: String, _ handler: @escaping Handler) -> RouteHandle {
        match([.patch], path, handler)
    }

    /// Registers a DELETE route.
    @discardableResult
    public func delete(_ path: String, _ handler: @escaping Handler) -> RouteHandle {
        match([.delete], path, handler)
    }

    /// Registers a route for several methods.
    ///
    /// A GET route also answers HEAD (the kernel does this), so HEAD is not
    /// registered again when GET is in `methods`.
    @discardableResult
    public func match(_ methods: [HTTPRequest.Method], _ path: String, _ handler: @escaping Handler) -> RouteHandle {
        var unique: [HTTPRequest.Method] = []
        for method in methods where !unique.contains(method) {
            unique.append(method)
        }
        if unique.contains(.get) {
            unique.removeAll { $0 == .head }
        }
        let indices: [Int] = lock.withLock {
            let attributes = stack[stack.count - 1]
            let fullPath = PathTools.join(attributes.prefix, path)
            var added: [Int] = []
            registrations += 1
            for method in unique {
                let route = Route(
                    method: method,
                    path: fullPath,
                    name: nil,
                    group: groupName,
                    middleware: attributes.middleware,
                    excluded: attributes.without,
                    wheres: attributes.wheres,
                    handler: handler
                )
                added.append(entries.count)
                entries.append(Entry(route: route, namePrefix: attributes.name, registration: registrations))
            }
            return added
        }
        return RouteHandle(router: self, indices: indices)
    }

    /// Registers routes with shared attributes.
    public func group(_ attributes: RouteGroup, _ body: (Router) -> Void) {
        lock.withLock {
            let outer = stack[stack.count - 1]
            var merged = outer
            merged.prefix = PathTools.join(outer.prefix, attributes.prefix)
            merged.name = outer.name + attributes.name
            merged.middleware = outer.middleware + attributes.middleware
            for id in attributes.without where !merged.without.contains(id) {
                merged.without.append(id)
            }
            merged.wheres.merge(attributes.wheres) { _, inner in inner }
            stack.append(merged)
        }
        defer {
            lock.withLock { _ = stack.removeLast() }
        }
        body(self)
    }

    /// Sets the handler for unmatched requests.
    public func fallback(_ handler: @escaping Handler) {
        lock.withLock { fallbackStorage = handler }
    }

    /// The resolved routes.
    public var routes: [Route] {
        lock.withLock { entries.map(\.route) }
    }

    /// The fallback handler.
    public var fallbackHandler: Handler? {
        lock.withLock { fallbackStorage }
    }

    /// Finds route definition errors for the startup check.
    public func problems() -> [String] {
        let snapshot = lock.withLock { entries }
        let all = snapshot.map(\.route)
        var found: [String] = []

        // Names that more than one registration uses.
        var nameUsers: [String: Set<Int>] = [:]
        var nameOrder: [String] = []
        for entry in snapshot {
            guard let name = entry.route.name else { continue }
            if nameUsers[name] == nil { nameOrder.append(name) }
            nameUsers[name, default: []].insert(entry.registration)
        }
        for name in nameOrder {
            let count = nameUsers[name, default: []].count
            if count > 1 {
                found.append("Route name \"\(name)\" is used by \(count) routes.")
            }
        }

        // The same method and path (parameter names do not count).
        var seen: [String: Int] = [:]
        var keyOrder: [String] = []
        var keyLabel: [String: String] = [:]
        for route in all {
            let key = "\(route.method.rawValue) \(PathTools.shape(route.path))"
            if seen[key] == nil {
                keyOrder.append(key)
                keyLabel[key] = "\(route.method.rawValue) \(route.path)"
            }
            seen[key, default: 0] += 1
        }
        for key in keyOrder where seen[key, default: 0] > 1 {
            found.append("Route \(keyLabel[key] ?? key) is defined \(seen[key, default: 0]) times.")
        }

        // Path syntax and where patterns.
        var reportedPaths: Set<String> = []
        var reportedPatterns: Set<String> = []
        for route in all {
            if let error = PathTools.syntaxError(route.path), !reportedPaths.contains(route.path) {
                reportedPaths.insert(route.path)
                found.append("Route path \"\(route.path)\" is invalid: \(error).")
            }
            for name in route.wheres.keys.sorted() {
                let pattern = route.wheres[name] ?? ""
                let key = "\(route.path)|\(name)|\(pattern)"
                if PathTools.regex(pattern) == nil, !reportedPatterns.contains(key) {
                    reportedPatterns.insert(key)
                    found.append("Route \(route.path) has an invalid where pattern for \"\(name)\": \(pattern)")
                }
            }
        }
        return found
    }

    // MARK: - Changes from RouteHandle

    func update(_ indices: [Int], _ change: (inout Entry) -> Void) {
        lock.withLock {
            for index in indices where entries.indices.contains(index) {
                change(&entries[index])
            }
        }
    }
}

/// Changes one registered route (name, middleware, without, patterns).
public final class RouteHandle: Sendable {
    private let router: Router
    /// The indices of the routes in the router (one for each method).
    private let indices: [Int]

    init(router: Router, indices: [Int]) {
        self.router = router
        self.indices = indices
    }

    /// Names the route.
    @discardableResult
    public func name(_ name: String) -> RouteHandle {
        router.update(indices) { $0.route.name = $0.namePrefix + name }
        return self
    }

    /// Adds middleware to the route.
    @discardableResult
    public func middleware(_ middleware: any Middleware) -> RouteHandle {
        router.update(indices) { $0.route.middleware.append(middleware) }
        return self
    }

    /// Removes a group middleware type from this route.
    @discardableResult
    public func without(_ type: any Middleware.Type) -> RouteHandle {
        let id = ObjectIdentifier(type)
        router.update(indices) { entry in
            if !entry.route.excluded.contains(id) {
                entry.route.excluded.append(id)
            }
        }
        return self
    }

    /// Limits a parameter with a regular expression (Laravel where).
    @discardableResult
    public func whereParameter(_ name: String, matches pattern: String) -> RouteHandle {
        router.update(indices) { $0.route.wheres[name] = pattern }
        return self
    }
}

extension Route {

    /// Checks the where patterns.
    public func accepts(_ parameters: [String: String]) -> Bool {
        for (name, pattern) in wheres {
            guard let value = parameters[name] else { continue }
            guard let regex = PathTools.regex(pattern) else { return false }
            let range = NSRange(value.startIndex..<value.endIndex, in: value)
            guard regex.firstMatch(in: value, options: [.anchored], range: range) != nil else {
                return false
            }
        }
        return true
    }

    /// The {param} names in the path.
    public var parameterNames: [String] {
        PathTools.parameterNames(path)
    }
}
