// Contract tests for routing. Turn each disabled ("todo") test into a real one before you implement.

import Testing
@testable import LaraswiftRouting

@Suite("routing.makeRouter")
struct MakeRouterContract {
    @Test("every route gets group and the path prefix", .disabled("todo"))
    func everyRouteGetsGroupAndThePathPrefix() async throws {}
}

@Suite("routing.get")
struct GetContract {
    @Test("adds a GET route with the group prefix and attributes", .disabled("todo"))
    func addsAGetRouteWithTheGroupPrefixAndAttributes() async throws {}
}

@Suite("routing.post")
struct PostContract {
    @Test("adds a POST route with the group prefix and attributes", .disabled("todo"))
    func addsAPostRouteWithTheGroupPrefixAndAttributes() async throws {}
}

@Suite("routing.put")
struct PutContract {
    @Test("adds a PUT route with the group prefix and attributes", .disabled("todo"))
    func addsAPutRouteWithTheGroupPrefixAndAttributes() async throws {}
}

@Suite("routing.patch")
struct PatchContract {
    @Test("adds a PATCH route with the group prefix and attributes", .disabled("todo"))
    func addsAPatchRouteWithTheGroupPrefixAndAttributes() async throws {}
}

@Suite("routing.delete")
struct DeleteContract {
    @Test("adds a DELETE route with the group prefix and attributes", .disabled("todo"))
    func addsADeleteRouteWithTheGroupPrefixAndAttributes() async throws {}
}

@Suite("routing.match")
struct MatchContract {
    @Test("adds one route for each method", .disabled("todo"))
    func addsOneRouteForEachMethod() async throws {}

    @Test("a get route also answers HEAD", .disabled("todo"))
    func aGetRouteAlsoAnswersHead() async throws {}
}

@Suite("routing.group")
struct GroupContract {
    @Test("joins nested prefixes with one / between them", .disabled("todo"))
    func joinsNestedPrefixesWithOneBetweenThem() async throws {}

    @Test("joins nested name prefixes (\"admin.\" + \"users.\" + \"index\")", .disabled("todo"))
    func joinsNestedNamePrefixesAdminUsersIndex() async throws {}

    @Test("adds group middleware before route middleware and merges without and wheres", .disabled("todo"))
    func addsGroupMiddlewareBeforeRouteMiddlewareAndMergesWithoutAndW() async throws {}
}

@Suite("routing.fallback")
struct FallbackContract {
    @Test("replaces an earlier fallback", .disabled("todo"))
    func replacesAnEarlierFallback() async throws {}
}

@Suite("routing.routes")
struct RoutesContract {
    @Test("returns routes in the order of registration", .disabled("todo"))
    func returnsRoutesInTheOrderOfRegistration() async throws {}
}

@Suite("routing.fallbackHandler")
struct FallbackHandlerContract {
    @Test("is nil until fallback is called", .disabled("todo"))
    func isNilUntilFallbackIsCalled() async throws {}
}

@Suite("routing.problems")
struct ProblemsContract {
    @Test("reports a name that two routes use", .disabled("todo"))
    func reportsANameThatTwoRoutesUse() async throws {}

    @Test("reports two routes with the same method and path", .disabled("todo"))
    func reportsTwoRoutesWithTheSameMethodAndPath() async throws {}

    @Test("reports an invalid {param} path and an invalid where pattern", .disabled("todo"))
    func reportsAnInvalidParamPathAndAnInvalidWherePattern() async throws {}

    @Test("returns an empty array when there is no error", .disabled("todo"))
    func returnsAnEmptyArrayWhenThereIsNoError() async throws {}
}

@Suite("routing.name")
struct NameContract {
    @Test("the route name is the group name prefix followed by name", .disabled("todo"))
    func theRouteNameIsTheGroupNamePrefixFollowedByName() async throws {}
}

@Suite("routing.routeMiddleware")
struct RouteMiddlewareContract {
    @Test("runs it after the group middleware, in the order added", .disabled("todo"))
    func runsItAfterTheGroupMiddlewareInTheOrderAdded() async throws {}
}

@Suite("routing.without")
struct WithoutContract {
    @Test("the route does not run middleware of that type", .disabled("todo"))
    func theRouteDoesNotRunMiddlewareOfThatType() async throws {}
}

@Suite("routing.whereParameter")
struct WhereParameterContract {
    @Test("the route matches only when the whole parameter matches pattern", .disabled("todo"))
    func theRouteMatchesOnlyWhenTheWholeParameterMatchesPattern() async throws {}
}

@Suite("routing.routeAccepts")
struct RouteAcceptsContract {
    @Test("returns false when a parameter does not match its whole pattern", .disabled("todo"))
    func returnsFalseWhenAParameterDoesNotMatchItsWholePattern() async throws {}
}

@Suite("routing.parameterNames")
struct ParameterNamesContract {
    @Test("returns them in path order", .disabled("todo"))
    func returnsThemInPathOrder() async throws {}
}
