// Contract tests for views. Turn each disabled ("todo") test into a real one before you implement.

import Testing
@testable import LaraswiftViews

@Suite("views.view")
struct ViewContract {
    @Test("attaches ViewPayload(name, data as an object) and has status 200", .disabled("todo"))
    func attachesViewpayloadNameDataAsAnObjectAndHasStatus200() async throws {}

    @Test("throws when data does not encode to a JSON object", .disabled("todo"))
    func throwsWhenDataDoesNotEncodeToAJsonObject() async throws {}
}

@Suite("views.viewNamed")
struct ViewNamedContract {
    @Test("attaches ViewPayload(name, [:])", .disabled("todo"))
    func attachesViewpayloadName() async throws {}
}

@Suite("views.viewPayload")
struct ViewPayloadContract {
    @Test("returns nil for a response without a view", .disabled("todo"))
    func returnsNilForAResponseWithoutAView() async throws {}
}

@Suite("views.share")
struct ShareContract {
    @Test("sharedViewData contains key after the call", .disabled("todo"))
    func sharedviewdataContainsKeyAfterTheCall() async throws {}
}

@Suite("views.sharedViewData")
struct SharedViewDataContract {
    @Test("is empty until share is called", .disabled("todo"))
    func isEmptyUntilShareIsCalled() async throws {}
}

@Suite("views.makeViewContext")
struct MakeViewContextContract {
    @Test("merges the shared data of the request under data (data wins)", .disabled("todo"))
    func mergesTheSharedDataOfTheRequestUnderDataDataWins() async throws {}

    @Test("sets csrfToken, the default error bag, the old input and the session data when the request has a session", .disabled("todo"))
    func setsCsrftokenTheDefaultErrorBagTheOldInputAndTheSessionDataW() async throws {}

    @Test("leaves those parts empty when the request has no session", .disabled("todo"))
    func leavesThosePartsEmptyWhenTheRequestHasNoSession() async throws {}
}

@Suite("views.makeRenderer")
struct MakeRendererContract {
    @Test("uses shared under the request data", .disabled("todo"))
    func usesSharedUnderTheRequestData() async throws {}
}

@Suite("views.render")
struct RenderContract {
    @Test("replaces the body of a response with a view payload by the rendered HTML with Content-Type text/html; charset=utf-8, keeps status, headers and cookies, and keeps the payload attached for tests", .disabled("todo"))
    func replacesTheBodyOfAResponseWithAViewPayloadByTheRenderedHtmlW() async throws {}

    @Test("returns other responses unchanged", .disabled("todo"))
    func returnsOtherResponsesUnchanged() async throws {}

    @Test("passes ViewNotFoundError from the engine to the caller", .disabled("todo"))
    func passesViewnotfounderrorFromTheEngineToTheCaller() async throws {}
}

@Suite("views.standardViewHelpers")
struct StandardViewHelpersContract {
    @Test("csrfField() returns html <input type=\"hidden\" name=\"_token\" value=\"…\"> and csrfToken() returns the token", .disabled("todo"))
    func csrffieldReturnsHtmlInputTypeHiddenNameTokenValueAndCsrftoke() async throws {}

    @Test("method(\"PUT\") returns html <input type=\"hidden\" name=\"_method\" value=\"PUT\">", .disabled("todo"))
    func methodPutReturnsHtmlInputTypeHiddenNameMethodValuePut() async throws {}

    @Test("old(\"name\") and old(\"name\", default) return the old input value or the default", .disabled("todo"))
    func oldNameAndOldNameDefaultReturnTheOldInputValueOrTheDefault() async throws {}

    @Test("error(\"email\") returns the first error message or null, and errors(\"email\") returns all messages of the field", .disabled("todo"))
    func errorEmailReturnsTheFirstErrorMessageOrNullAndErrorsEmailRet() async throws {}

    @Test("session(\"status\") returns the session value or null", .disabled("todo"))
    func sessionStatusReturnsTheSessionValueOrNull() async throws {}
}
