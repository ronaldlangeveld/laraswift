// Contract tests for laraswift. Turn each disabled ("todo") test into a real one before you implement.

import Testing
@testable import Laraswift

@Suite("laraswift.run")
struct RunContract {
    @Test("uses LeafViewEngine when options.viewEngine is nil", .disabled("todo"))
    func usesLeafviewengineWhenOptionsViewengineIsNil() async throws {}

    @Test("calls App.main with the command line arguments and exits with its code", .disabled("todo"))
    func callsAppMainWithTheCommandLineArgumentsAndExitsWithItsCode() async throws {}
}

@Suite("laraswift.leafEngine")
struct LeafEngineContract {
    @Test("makes a LeafViewEngine with the directories, cache and helpers", .disabled("todo"))
    func makesALeafviewengineWithTheDirectoriesCacheAndHelpers() async throws {}
}
