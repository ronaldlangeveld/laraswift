// Contract tests for routing.

import Testing
import LaraswiftHttp
@testable import LaraswiftRouting

// MARK: - Helpers

private struct Tag: Middleware {
    let label: String
    func handle(_ request: Request, next: Next) async throws -> Response {
        try await next(request)
    }
}

private struct Other: Middleware {
    func handle(_ request: Request, next: Next) async throws -> Response {
        try await next(request)
    }
}

private let ok: Handler = { _ in Response.text("ok") }

private func labels(_ route: Route) -> [String] {
    route.middleware.compactMap { ($0 as? Tag)?.label }
}

private func body(of handler: Handler?) async throws -> String {
    let request = Request(method: .get, uri: "/missing", headers: [:], body: [], services: Services())
    let unwrapped = try #require(handler)
    let response = try await unwrapped(request)
    return String(decoding: response.body, as: UTF8.self)
}

private func verb(
    _ register: (Router) -> (String, @escaping Handler) -> RouteHandle,
    _ method: HTTPRequest.Method
) throws {
    let router = Router(group: "web", prefix: "")
    router.group(RouteGroup(prefix: "admin", name: "admin.", middleware: [Tag(label: "g")], without: [ObjectIdentifier(Other.self)], wheres: ["id": "[0-9]+"])) { r in
        _ = register(r)("users/{id}", ok).name("show")
    }
    let route = try #require(router.routes.first)
    #expect(router.routes.count == 1)
    #expect(route.method == method)
    #expect(route.path == "/admin/users/{id}")
    #expect(route.name == "admin.show")
    #expect(route.group == "web")
    #expect(labels(route) == ["g"])
    #expect(route.excluded == [ObjectIdentifier(Other.self)])
    #expect(route.wheres == ["id": "[0-9]+"])
}

// MARK: - Router

@Suite("routing.makeRouter")
struct MakeRouterContract {
    @Test("every route gets group and the path prefix")
    func everyRouteGetsGroupAndThePathPrefix() async throws {
        let router = Router(group: "api", prefix: "/api/")
        _ = router.get("/", ok)
        _ = router.post("users", ok)
        #expect(router.routes.map(\.path) == ["/api", "/api/users"])
        #expect(router.routes.allSatisfy { $0.group == "api" })

        let root = Router(group: "web", prefix: "")
        _ = root.get("/", ok)
        _ = root.get("about/", ok)
        #expect(root.routes.map(\.path) == ["/", "/about"])
    }
}

@Suite("routing.get")
struct GetContract {
    @Test("adds a GET route with the group prefix and attributes")
    func addsAGetRouteWithTheGroupPrefixAndAttributes() async throws {
        try verb(Router.get, .get)
    }
}

@Suite("routing.post")
struct PostContract {
    @Test("adds a POST route with the group prefix and attributes")
    func addsAPostRouteWithTheGroupPrefixAndAttributes() async throws {
        try verb(Router.post, .post)
    }
}

@Suite("routing.put")
struct PutContract {
    @Test("adds a PUT route with the group prefix and attributes")
    func addsAPutRouteWithTheGroupPrefixAndAttributes() async throws {
        try verb(Router.put, .put)
    }
}

@Suite("routing.patch")
struct PatchContract {
    @Test("adds a PATCH route with the group prefix and attributes")
    func addsAPatchRouteWithTheGroupPrefixAndAttributes() async throws {
        try verb(Router.patch, .patch)
    }
}

@Suite("routing.delete")
struct DeleteContract {
    @Test("adds a DELETE route with the group prefix and attributes")
    func addsADeleteRouteWithTheGroupPrefixAndAttributes() async throws {
        try verb(Router.delete, .delete)
    }
}

@Suite("routing.match")
struct MatchContract {
    @Test("adds one route for each method")
    func addsOneRouteForEachMethod() async throws {
        let router = Router(group: "web", prefix: "")
        router.match([.put, .patch], "/posts/{post}", ok).name("posts.update").middleware(Tag(label: "m"))
        #expect(router.routes.map(\.method) == [.put, .patch])
        #expect(router.routes.allSatisfy { $0.path == "/posts/{post}" })
        #expect(router.routes.allSatisfy { $0.name == "posts.update" })
        #expect(router.routes.allSatisfy { labels($0) == ["m"] })
        // One registration with one name is not a duplicate name.
        #expect(router.problems().isEmpty)
    }

    @Test("a get route also answers HEAD")
    func aGetRouteAlsoAnswersHead() async throws {
        // The GET route answers HEAD, so HEAD is not registered a second time.
        let router = Router(group: "web", prefix: "")
        router.match([.get, .head], "/feed", ok)
        _ = router.get("/home", ok)
        #expect(router.routes.map(\.method) == [.get, .get])
        #expect(router.problems().isEmpty)

        // HEAD alone stays a HEAD route.
        let headOnly = Router(group: "web", prefix: "")
        headOnly.match([.head], "/ping", ok)
        #expect(headOnly.routes.map(\.method) == [.head])
    }
}

@Suite("routing.group")
struct GroupContract {
    @Test("joins nested prefixes with one / between them")
    func joinsNestedPrefixesWithOneBetweenThem() async throws {
        let router = Router(group: "web", prefix: "/app/")
        router.group(RouteGroup(prefix: "/admin/")) { r in
            r.group(RouteGroup(prefix: "users")) { r in
                _ = r.get("/{user}/", ok)
                _ = r.get("/", ok)
            }
        }
        _ = router.get("after", ok)
        #expect(router.routes.map(\.path) == ["/app/admin/users/{user}", "/app/admin/users", "/app/after"])
    }

    @Test("joins nested name prefixes (\"admin.\" + \"users.\" + \"index\")")
    func joinsNestedNamePrefixesAdminUsersIndex() async throws {
        let router = Router(group: "web", prefix: "")
        router.group(RouteGroup(name: "admin.")) { r in
            r.group(RouteGroup(name: "users.")) { r in
                r.get("/users", ok).name("index")
            }
            r.get("/dashboard", ok).name("dashboard")
        }
        router.get("/", ok).name("home")
        #expect(router.routes.map(\.name) == ["admin.users.index", "admin.dashboard", "home"])
    }

    @Test("adds group middleware before route middleware and merges without and wheres")
    func addsGroupMiddlewareBeforeRouteMiddlewareAndMergesWithoutAndW() async throws {
        let router = Router(group: "web", prefix: "")
        router.group(RouteGroup(middleware: [Tag(label: "outer")], without: [ObjectIdentifier(Other.self)], wheres: ["id": "[0-9]+"])) { r in
            r.group(RouteGroup(middleware: [Tag(label: "inner")], without: [ObjectIdentifier(Tag.self)], wheres: ["slug": "[a-z-]+"])) { r in
                r.get("/{id}/{slug}", ok).middleware(Tag(label: "route"))
            }
        }
        let route = try #require(router.routes.first)
        #expect(labels(route) == ["outer", "inner", "route"])
        #expect(route.excluded == [ObjectIdentifier(Other.self), ObjectIdentifier(Tag.self)])
        #expect(route.wheres == ["id": "[0-9]+", "slug": "[a-z-]+"])
    }
}

@Suite("routing.fallback")
struct FallbackContract {
    @Test("replaces an earlier fallback")
    func replacesAnEarlierFallback() async throws {
        let router = Router(group: "web", prefix: "")
        router.fallback { _ in Response.text("first") }
        router.fallback { _ in Response.text("second") }
        #expect(try await body(of: router.fallbackHandler) == "second")
    }
}

@Suite("routing.routes")
struct RoutesContract {
    @Test("returns routes in the order of registration")
    func returnsRoutesInTheOrderOfRegistration() async throws {
        let router = Router(group: "web", prefix: "")
        _ = router.post("/b", ok)
        router.group(RouteGroup(prefix: "g")) { r in
            _ = r.get("/c", ok)
        }
        _ = router.get("/a", ok)
        #expect(router.routes.map(\.path) == ["/b", "/g/c", "/a"])
    }
}

@Suite("routing.fallbackHandler")
struct FallbackHandlerContract {
    @Test("is nil until fallback is called")
    func isNilUntilFallbackIsCalled() async throws {
        let router = Router(group: "web", prefix: "")
        #expect(router.fallbackHandler == nil)
        router.fallback { _ in Response.text("missing") }
        #expect(try await body(of: router.fallbackHandler) == "missing")
    }
}

@Suite("routing.problems")
struct ProblemsContract {
    @Test("reports a name that two routes use")
    func reportsANameThatTwoRoutesUse() async throws {
        let router = Router(group: "web", prefix: "")
        router.get("/a", ok).name("same")
        router.get("/b", ok).name("same")
        let problems = router.problems()
        #expect(problems.count == 1)
        #expect(problems.first?.contains("same") == true)
    }

    @Test("reports two routes with the same method and path")
    func reportsTwoRoutesWithTheSameMethodAndPath() async throws {
        let router = Router(group: "web", prefix: "")
        _ = router.get("/users/{id}", ok)
        _ = router.get("users/{user}/", ok)
        _ = router.post("/users/{id}", ok)
        let problems = router.problems()
        #expect(problems.count == 1)
        #expect(problems.first?.contains("GET /users/{id}") == true)
    }

    @Test("reports an invalid {param} path and an invalid where pattern")
    func reportsAnInvalidParamPathAndAnInvalidWherePattern() async throws {
        for path in ["/a/{id", "/a/id}", "/a/{}", "/a/{user-id}", "/a/{{id}}", "/a/{id}/{id}"] {
            let router = Router(group: "web", prefix: "")
            _ = router.get(path, ok)
            #expect(router.problems().count == 1, "path \(path)")
        }
        let router = Router(group: "web", prefix: "")
        router.get("/posts/{id}", ok).whereParameter("id", matches: "[0-9+")
        let problems = router.problems()
        #expect(problems.count == 1)
        #expect(problems.first?.contains("[0-9+") == true)
    }

    @Test("returns an empty array when there is no error")
    func returnsAnEmptyArrayWhenThereIsNoError() async throws {
        let router = Router(group: "web", prefix: "")
        router.get("/", ok).name("home")
        router.get("/users/{user_id}/posts/{post2}", ok).name("posts").whereParameter("user_id", matches: "[0-9]+")
        router.post("/", ok).name("store")
        #expect(router.problems() == [])
    }
}

// MARK: - RouteHandle

@Suite("routing.name")
struct NameContract {
    @Test("the route name is the group name prefix followed by name")
    func theRouteNameIsTheGroupNamePrefixFollowedByName() async throws {
        let router = Router(group: "web", prefix: "")
        router.group(RouteGroup(name: "admin.")) { r in
            r.get("/x", ok).name("first").name("second")
        }
        router.get("/y", ok)
        #expect(router.routes.map(\.name) == ["admin.second", nil])
    }
}

@Suite("routing.routeMiddleware")
struct RouteMiddlewareContract {
    @Test("runs it after the group middleware, in the order added")
    func runsItAfterTheGroupMiddlewareInTheOrderAdded() async throws {
        let router = Router(group: "web", prefix: "")
        router.group(RouteGroup(middleware: [Tag(label: "group")])) { r in
            r.get("/", ok).middleware(Tag(label: "one")).middleware(Tag(label: "two"))
        }
        #expect(labels(try #require(router.routes.first)) == ["group", "one", "two"])
    }
}

@Suite("routing.without")
struct WithoutContract {
    @Test("the route does not run middleware of that type")
    func theRouteDoesNotRunMiddlewareOfThatType() async throws {
        let router = Router(group: "web", prefix: "")
        router.group(RouteGroup(middleware: [Tag(label: "g"), Other()])) { r in
            r.get("/", ok).without(Other.self).without(Other.self)
            r.get("/kept", ok)
        }
        let routes = router.routes
        #expect(routes[0].excluded == [ObjectIdentifier(Other.self)])
        #expect(routes[1].excluded.isEmpty)
        let running = routes[0].middleware.filter { !routes[0].excluded.contains(ObjectIdentifier(type(of: $0))) }
        #expect(running.count == 1)
        #expect((running.first as? Tag)?.label == "g")
    }
}

@Suite("routing.whereParameter")
struct WhereParameterContract {
    @Test("the route matches only when the whole parameter matches pattern")
    func theRouteMatchesOnlyWhenTheWholeParameterMatchesPattern() async throws {
        let router = Router(group: "web", prefix: "")
        router.get("/users/{id}", ok).whereParameter("id", matches: "[0-9]+")
        let route = try #require(router.routes.first)
        #expect(route.wheres == ["id": "[0-9]+"])
        #expect(route.accepts(["id": "42"]))
        #expect(!route.accepts(["id": "42a"]))
        #expect(!route.accepts(["id": "a42"]))
    }
}

// MARK: - Route

@Suite("routing.routeAccepts")
struct RouteAcceptsContract {
    @Test("returns false when a parameter does not match its whole pattern")
    func returnsFalseWhenAParameterDoesNotMatchItsWholePattern() async throws {
        let route = Route(method: .get, path: "/{a}/{b}", name: nil, group: "web", middleware: [], excluded: [], wheres: ["a": "[a-z]+|x", "b": "\\d{2}"], handler: ok)
        #expect(route.accepts(["a": "abc", "b": "12"]))
        #expect(!route.accepts(["a": "abc1", "b": "12"]))
        #expect(!route.accepts(["a": "abc", "b": "123"]))
        #expect(!route.accepts(["a": "abc", "b": "12\n"]))
        // A parameter without a pattern is always accepted.
        #expect(route.accepts(["a": "x", "b": "99", "c": "anything"]))
    }
}

@Suite("routing.parameterNames")
struct ParameterNamesContract {
    @Test("returns them in path order")
    func returnsThemInPathOrder() async throws {
        let route = Route(method: .get, path: "/users/{user}/posts/{post_id}/c/{c2}", name: nil, group: "web", middleware: [], excluded: [], wheres: [:], handler: ok)
        #expect(route.parameterNames == ["user", "post_id", "c2"])
        let plain = Route(method: .get, path: "/", name: nil, group: "web", middleware: [], excluded: [], wheres: [:], handler: ok)
        #expect(plain.parameterNames == [])
    }
}
