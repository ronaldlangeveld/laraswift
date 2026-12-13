// Contract tests for test-harness. Turn each disabled ("todo") test into a real one before you implement.

import Testing
@testable import LaraswiftTestHarness

@Suite("test-harness.bootTestApp")
struct BootTestAppContract {
    @Test("uses APP_ENV=testing, APP_DEBUG=true, a new APP_KEY, SESSION_DRIVER=memory and no .env file, with environment on top", .disabled("todo"))
    func usesAppEnvTestingAppDebugTrueANewAppKeySessionDriverMemoryAn() async throws {}

    @Test("registers a TestClock as the WallClock", .disabled("todo"))
    func registersATestclockAsTheWallclock() async throws {}

    @Test("runs override after the app hooks, so it can replace services with fakes and change middleware", .disabled("todo"))
    func runsOverrideAfterTheAppHooksSoItCanReplaceServicesWithFakesA() async throws {}
}

@Suite("test-harness.testApp")
struct TestAppContract {
    @Test("is the app that handles the client requests", .disabled("todo"))
    func isTheAppThatHandlesTheClientRequests() async throws {}
}

@Suite("test-harness.testClock")
struct TestClockContract {
    @Test("changing it changes clock.now() in the app", .disabled("todo"))
    func changingItChangesClockNowInTheApp() async throws {}
}

@Suite("test-harness.send")
struct SendContract {
    @Test("sends the cookies of earlier responses and keeps the cookies of this response", .disabled("todo"))
    func sendsTheCookiesOfEarlierResponsesAndKeepsTheCookiesOfThisRes() async throws {}

    @Test("sends Sec-Fetch-Site: same-origin and the URL of the previous request as Referer unless headers set them", .disabled("todo"))
    func sendsSecFetchSiteSameOriginAndTheUrlOfThePreviousRequestAsRe() async throws {}
}

@Suite("test-harness.testGet")
struct TestGetContract {
    @Test("accepts text/html", .disabled("todo"))
    func acceptsTextHtml() async throws {}
}

@Suite("test-harness.getJSON")
struct GetJSONContract {
    @Test("sends Accept: application/json", .disabled("todo"))
    func sendsAcceptApplicationJson() async throws {}
}

@Suite("test-harness.postForm")
struct PostFormContract {
    @Test("encodes form as application/x-www-form-urlencoded", .disabled("todo"))
    func encodesFormAsApplicationXWwwFormUrlencoded() async throws {}
}

@Suite("test-harness.sendJSON")
struct SendJSONContract {
    @Test("sends Content-Type and Accept application/json", .disabled("todo"))
    func sendsContentTypeAndAcceptApplicationJson() async throws {}
}

@Suite("test-harness.follow")
struct FollowContract {
    @Test("sends a GET to the Location of response, or returns response when it is not a redirect", .disabled("todo"))
    func sendsAGetToTheLocationOfResponseOrReturnsResponseWhenItIsNot() async throws {}
}

@Suite("test-harness.testResponse")
struct TestResponseContract {
    @Test("is the response after view rendering", .disabled("todo"))
    func isTheResponseAfterViewRendering() async throws {}
}

@Suite("test-harness.responseText")
struct ResponseTextContract {
    @Test("decodes the body bytes", .disabled("todo"))
    func decodesTheBodyBytes() async throws {}
}

@Suite("test-harness.assertStatus")
struct AssertStatusContract {
    @Test("throws TestFailure with the expected and actual status and the start of the body when they differ", .disabled("todo"))
    func throwsTestfailureWithTheExpectedAndActualStatusAndTheStartOf() async throws {}
}

@Suite("test-harness.assertRedirect")
struct AssertRedirectContract {
    @Test("passes for a 3xx status with a Location that equals location or ends with it", .disabled("todo"))
    func passesForA3xxStatusWithALocationThatEqualsLocationOrEndsWith() async throws {}
}

@Suite("test-harness.assertSee")
struct AssertSeeContract {
    @Test("HTML-escapes text before the search, as Laravel does", .disabled("todo"))
    func htmlEscapesTextBeforeTheSearchAsLaravelDoes() async throws {}
}

@Suite("test-harness.assertDontSee")
struct AssertDontSeeContract {
    @Test("HTML-escapes text before the search", .disabled("todo"))
    func htmlEscapesTextBeforeTheSearch() async throws {}
}

@Suite("test-harness.assertJSON")
struct AssertJSONContract {
    @Test("fails when the body is not JSON or the value differs", .disabled("todo"))
    func failsWhenTheBodyIsNotJsonOrTheValueDiffers() async throws {}
}

@Suite("test-harness.assertValidationErrors")
struct AssertValidationErrorsContract {
    @Test("fails when a field has no error", .disabled("todo"))
    func failsWhenAFieldHasNoError() async throws {}
}

@Suite("test-harness.assertViewIs")
struct AssertViewIsContract {
    @Test("fails when the response has no view payload with name", .disabled("todo"))
    func failsWhenTheResponseHasNoViewPayloadWithName() async throws {}
}

@Suite("test-harness.assertViewHas")
struct AssertViewHasContract {
    @Test("compares the value at the dot path key in the view data", .disabled("todo"))
    func comparesTheValueAtTheDotPathKeyInTheViewData() async throws {}
}

@Suite("test-harness.assertHeader")
struct AssertHeaderContract {
    @Test("fails when the header is missing or different", .disabled("todo"))
    func failsWhenTheHeaderIsMissingOrDifferent() async throws {}
}

@Suite("test-harness.assertSessionHas")
struct AssertSessionHasContract {
    @Test("reads the session that the request saved, also flash data", .disabled("todo"))
    func readsTheSessionThatTheRequestSavedAlsoFlashData() async throws {}
}
