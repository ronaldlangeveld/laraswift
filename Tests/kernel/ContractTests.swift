// Contract tests for kernel. Turn each disabled ("todo") test into a real one before you implement.

import Testing
@testable import LaraswiftKernel

@Suite("kernel.webRoutes")
struct WebRoutesContract {
    @Test("routes get the web middleware group", .disabled("todo"))
    func routesGetTheWebMiddlewareGroup() async throws {}
}

@Suite("kernel.apiRoutes")
struct ApiRoutesContract {
    @Test("routes get the prefix /api, the name prefix api. is not added, and the api group", .disabled("todo"))
    func routesGetThePrefixApiTheNamePrefixApiIsNotAddedAndTheApiGrou() async throws {}
}

@Suite("kernel.appendMiddleware")
struct AppendMiddlewareContract {
    @Test("runs after the middleware already in the group", .disabled("todo"))
    func runsAfterTheMiddlewareAlreadyInTheGroup() async throws {}
}

@Suite("kernel.prependMiddleware")
struct PrependMiddlewareContract {
    @Test("runs before the middleware already in the group", .disabled("todo"))
    func runsBeforeTheMiddlewareAlreadyInTheGroup() async throws {}
}

@Suite("kernel.replaceMiddleware")
struct ReplaceMiddlewareContract {
    @Test("keeps the position of the replaced middleware", .disabled("todo"))
    func keepsThePositionOfTheReplacedMiddleware() async throws {}

    @Test("adds a boot issue when the group has no middleware of that type", .disabled("todo"))
    func addsABootIssueWhenTheGroupHasNoMiddlewareOfThatType() async throws {}
}

@Suite("kernel.removeMiddleware")
struct RemoveMiddlewareContract {
    @Test("adds a boot issue when the group has no middleware of that type", .disabled("todo"))
    func addsABootIssueWhenTheGroupHasNoMiddlewareOfThatType() async throws {}
}

@Suite("kernel.service")
struct ServiceContract {
    @Test("a later registration of the same type replaces an earlier one (fakes in tests)", .disabled("todo"))
    func aLaterRegistrationOfTheSameTypeReplacesAnEarlierOneFakesInTe() async throws {}

    @Test("factories run in registration order and see the services made before them", .disabled("todo"))
    func factoriesRunInRegistrationOrderAndSeeTheServicesMadeBeforeTh() async throws {}
}

@Suite("kernel.command")
struct CommandContract {
    @Test("the command gets the booted app", .disabled("todo"))
    func theCommandGetsTheBootedApp() async throws {}
}

@Suite("kernel.viewHelper")
struct ViewHelperContract {
    @Test("replaces a helper with the same name", .disabled("todo"))
    func replacesAHelperWithTheSameName() async throws {}
}

@Suite("kernel.viewDirectory")
struct ViewDirectoryContract {
    @Test("the app view folder is searched first, then these folders in registration order", .disabled("todo"))
    func theAppViewFolderIsSearchedFirstThenTheseFoldersInRegistratio() async throws {}
}

@Suite("kernel.share")
struct ShareContract {
    @Test("request data and shared request data win over it", .disabled("todo"))
    func requestDataAndSharedRequestDataWinOverIt() async throws {}
}

@Suite("kernel.errorRenderer")
struct ErrorRendererContract {
    @Test("renderers run in registration order", .disabled("todo"))
    func renderersRunInRegistrationOrder() async throws {}
}

@Suite("kernel.check")
struct CheckContract {
    @Test("each returned text becomes a boot issue with the check name", .disabled("todo"))
    func eachReturnedTextBecomesABootIssueWithTheCheckName() async throws {}
}

@Suite("kernel.boot")
struct BootContract {
    @Test("reads options.environment (or the process environment) with options.envFile, and builds Config", .disabled("todo"))
    func readsOptionsEnvironmentOrTheProcessEnvironmentWithOptionsEnv() async throws {}

    @Test("registers the framework services (Config, Env, WallClock, Encrypter, BcryptHasher, SessionStore, URLGenerator, Logger), then runs the package hooks, then the app hooks", .disabled("todo"))
    func registersTheFrameworkServicesConfigEnvWallclockEncrypterBcry() async throws {}

    @Test("sets the default groups: global (TrustProxies, TrustHosts, HandleCors, SpoofMethod, TrimStrings, ConvertEmptyStringsToNull, SecurityHeaders), web (EncryptCookies, StartSession, ValidateCSRFToken), api (empty)", .disabled("todo"))
    func setsTheDefaultGroupsGlobalTrustproxiesTrusthostsHandlecorsSp() async throws {}

    @Test("registers GET /up, which returns 200 \"OK\"", .disabled("todo"))
    func registersGetUpWhichReturns200Ok() async throws {}

    @Test("collects every Env, Config, registration, route, command, service and check problem, and throws them together in one BootError", .disabled("todo"))
    func collectsEveryEnvConfigRegistrationRouteCommandServiceAndChec() async throws {}
}

@Suite("kernel.config")
struct ConfigContract {
    @Test("returns the Config built at boot", .disabled("todo"))
    func returnsTheConfigBuiltAtBoot() async throws {}
}

@Suite("kernel.appServices")
struct AppServicesContract {
    @Test("contains the App itself and every registered service", .disabled("todo"))
    func containsTheAppItselfAndEveryRegisteredService() async throws {}
}

@Suite("kernel.appRoutes")
struct AppRoutesContract {
    @Test("returns web routes, then API routes, then /up", .disabled("todo"))
    func returnsWebRoutesThenApiRoutesThenUp() async throws {}
}

@Suite("kernel.handle")
struct HandleContract {
    @Test("runs the global group, then the route group and route middleware without the excluded types, then the handler", .disabled("todo"))
    func runsTheGlobalGroupThenTheRouteGroupAndRouteMiddlewareWithout() async throws {}

    @Test("renders views inside the session middleware, and turns errors into responses inside the route middleware and around the global group", .disabled("todo"))
    func rendersViewsInsideTheSessionMiddlewareAndTurnsErrorsIntoResp() async throws {}

    @Test("sets the route parameters (percent-decoded); a GET route also answers HEAD with an empty body", .disabled("todo"))
    func setsTheRouteParametersPercentDecodedAGetRouteAlsoAnswersHead() async throws {}

    @Test("returns 404 for no route (or the fallback handler) and for a where pattern that does not match, and 405 with Allow when only the method differs", .disabled("todo"))
    func returns404ForNoRouteOrTheFallbackHandlerAndForAWherePatternT() async throws {}

    @Test("never throws", .disabled("todo"))
    func neverThrows() async throws {}
}

@Suite("kernel.serve")
struct ServeContract {
    @Test("listens on config.server host and port with Hummingbird", .disabled("todo"))
    func listensOnConfigServerHostAndPortWithHummingbird() async throws {}

    @Test("rejects a body larger than config.server.maxBodySize with 413", .disabled("todo"))
    func rejectsABodyLargerThanConfigServerMaxbodysizeWith413() async throws {}

    @Test("calls request.finish() after the response is written", .disabled("todo"))
    func callsRequestFinishAfterTheResponseIsWritten() async throws {}

    @Test("stops gracefully on SIGINT and SIGTERM through ServiceLifecycle", .disabled("todo"))
    func stopsGracefullyOnSigintAndSigtermThroughServicelifecycle() async throws {}
}

@Suite("kernel.runCommand")
struct RunCommandContract {
    @Test("provides serve, route:list (method, URI, name, middleware; --json) and key:generate --show next to the registered commands", .disabled("todo"))
    func providesServeRouteListMethodUriNameMiddlewareJsonAndKeyGener() async throws {}

    @Test("returns the exit code of the command", .disabled("todo"))
    func returnsTheExitCodeOfTheCommand() async throws {}
}

@Suite("kernel.main")
struct MainContract {
    @Test("runs key:generate before boot, so it works without APP_KEY: it writes APP_KEY=base64:… into options.envFile (replaces the line or adds it)", .disabled("todo"))
    func runsKeyGenerateBeforeBootSoItWorksWithoutAppKeyItWritesAppKe() async throws {}

    @Test("prints each BootError issue and returns 1 when boot fails", .disabled("todo"))
    func printsEachBooterrorIssueAndReturns1WhenBootFails() async throws {}

    @Test("serves for no arguments or serve, and runs the command otherwise", .disabled("todo"))
    func servesForNoArgumentsOrServeAndRunsTheCommandOtherwise() async throws {}
}

@Suite("kernel.requestApp")
struct RequestAppContract {
    @Test("returns the App in request.services", .disabled("todo"))
    func returnsTheAppInRequestServices() async throws {}
}
