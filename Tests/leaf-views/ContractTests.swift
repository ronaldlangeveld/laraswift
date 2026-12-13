// Contract tests for leaf-views. Turn each disabled ("todo") test into a real one before you implement.

import Testing
@testable import LaraswiftLeafViews

@Suite("leaf-views.makeLeafEngine")
struct MakeLeafEngineContract {
    @Test("registers each helper as a Leaf tag with the same name", .disabled("todo"))
    func registersEachHelperAsALeafTagWithTheSameName() async throws {}

    @Test("looks for a view in each directory in order and uses the first match", .disabled("todo"))
    func looksForAViewInEachDirectoryInOrderAndUsesTheFirstMatch() async throws {}
}

@Suite("leaf-views.leafRender")
struct LeafRenderContract {
    @Test("maps \"users.index\" to <directory>/users/index.leaf", .disabled("todo"))
    func mapsUsersIndexToDirectoryUsersIndexLeaf() async throws {}

    @Test("escapes #(value) output, and does not escape the html output of a helper", .disabled("todo"))
    func escapesValueOutputAndDoesNotEscapeTheHtmlOutputOfAHelper() async throws {}

    @Test("supports layouts and partials with #extend, #export and #import", .disabled("todo"))
    func supportsLayoutsAndPartialsWithExtendExportAndImport() async throws {}

    @Test("reads the file again on each render when cache is false", .disabled("todo"))
    func readsTheFileAgainOnEachRenderWhenCacheIsFalse() async throws {}

    @Test("fails with ViewNotFoundError for a missing template", .disabled("todo"))
    func failsWithViewnotfounderrorForAMissingTemplate() async throws {}
}
