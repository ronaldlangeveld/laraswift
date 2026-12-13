// Contract tests for error-handling. Turn each disabled ("todo") test into a real one before you implement.

import Testing
@testable import LaraswiftErrorHandling

@Suite("error-handling.makeHandleErrors")
struct MakeHandleErrorsContract {
    @Test("tries renderers in order before the built-in rules", .disabled("todo"))
    func triesRenderersInOrderBeforeTheBuiltInRules() async throws {}
}

@Suite("error-handling.handleErrors")
struct HandleErrorsContract {
    @Test("returns the response of next unchanged when next does not throw", .disabled("todo"))
    func returnsTheResponseOfNextUnchangedWhenNextDoesNotThrow() async throws {}

    @Test("returns render(error, request) when next throws", .disabled("todo"))
    func returnsRenderErrorRequestWhenNextThrows() async throws {}
}

@Suite("error-handling.renderError")
struct RenderErrorContract {
    @Test("returns the first non-nil result of the custom renderers", .disabled("todo"))
    func returnsTheFirstNonNilResultOfTheCustomRenderers() async throws {}

    @Test("for ValidationError and a request that expects JSON, returns 422 with {\"message\": first message (and N more errors), \"errors\": {field: [messages]}}", .disabled("todo"))
    func forValidationerrorAndARequestThatExpectsJsonReturns422WithMe() async throws {}

    @Test("for ValidationError on other requests, flashes the errors to the default bag and the input without password fields, and redirects back", .disabled("todo"))
    func forValidationerrorOnOtherRequestsFlashesTheErrorsToTheDefaul() async throws {}

    @Test("for HTTPError, uses its status, headers and message (the reason phrase when empty): JSON {\"message\": …} or the view errors.<status>, then errors.4xx or errors.5xx, then a built-in HTML page", .disabled("todo"))
    func forHttperrorUsesItsStatusHeadersAndMessageTheReasonPhraseWhe() async throws {}

    @Test("for other errors, returns status 500 and shows the error description only when debug is true (\"Server Error\" otherwise)", .disabled("todo"))
    func forOtherErrorsReturnsStatus500AndShowsTheErrorDescriptionOnl() async throws {}
}

@Suite("error-handling.reportError")
struct ReportErrorContract {
    @Test("logs errors that are not HTTPError or ValidationError, and HTTPError with a 5xx status, at level error with the method and path", .disabled("todo"))
    func logsErrorsThatAreNotHttperrorOrValidationerrorAndHttperrorWi() async throws {}

    @Test("does not log ValidationError and 4xx HTTPError", .disabled("todo"))
    func doesNotLogValidationerrorAnd4xxHttperror() async throws {}
}

@Suite("error-handling invariants")
struct Invariants {
    @Test("render never throws: an error in an error view gives the built-in HTML page.", .disabled("todo"))
    func renderNeverThrowsAnErrorInAnErrorViewGivesTheBuiltInHtmlPage() async throws {}
}
