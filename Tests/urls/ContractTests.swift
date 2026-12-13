// Contract tests for urls. Turn each disabled ("todo") test into a real one before you implement.

import Testing
@testable import LaraswiftUrls

@Suite("urls.makeURLGenerator")
struct MakeURLGeneratorContract {
    @Test("signs with the first key and accepts signatures of every key", .disabled("todo"))
    func signsWithTheFirstKeyAndAcceptsSignaturesOfEveryKey() async throws {}
}

@Suite("urls.to")
struct ToContract {
    @Test("joins baseURL and path with one /", .disabled("todo"))
    func joinsBaseurlAndPathWithOne() async throws {}

    @Test("returns a path that is already absolute unchanged", .disabled("todo"))
    func returnsAPathThatIsAlreadyAbsoluteUnchanged() async throws {}
}

@Suite("urls.route")
struct RouteContract {
    @Test("fails with unknownRoute for an unknown name", .disabled("todo"))
    func failsWithUnknownrouteForAnUnknownName() async throws {}

    @Test("fails with missingParameter when the route has parameters", .disabled("todo"))
    func failsWithMissingparameterWhenTheRouteHasParameters() async throws {}
}

@Suite("urls.routeWithParameters")
struct RouteWithParametersContract {
    @Test("puts the percent-encoded values into the {param} parts", .disabled("todo"))
    func putsThePercentEncodedValuesIntoTheParamParts() async throws {}

    @Test("adds the other parameters as a query string sorted by key", .disabled("todo"))
    func addsTheOtherParametersAsAQueryStringSortedByKey() async throws {}

    @Test("fails with missingParameter when a path parameter is missing", .disabled("todo"))
    func failsWithMissingparameterWhenAPathParameterIsMissing() async throws {}
}

@Suite("urls.signedRoute")
struct SignedRouteContract {
    @Test("adds signature = HMAC-SHA256 of the URL with its query sorted by key, keyed by the APP_KEY text, as Laravel does", .disabled("todo"))
    func addsSignatureHmacSha256OfTheUrlWithItsQuerySortedByKeyKeyedB() async throws {}
}

@Suite("urls.temporarySignedRoute")
struct TemporarySignedRouteContract {
    @Test("adds expires as a Unix timestamp before it signs", .disabled("todo"))
    func addsExpiresAsAUnixTimestampBeforeItSigns() async throws {}
}

@Suite("urls.hasValidSignature")
struct HasValidSignatureContract {
    @Test("returns true for a URL that Laravel or signedRoute signed with one of the keys", .disabled("todo"))
    func returnsTrueForAUrlThatLaravelOrSignedrouteSignedWithOneOfThe() async throws {}

    @Test("returns false when the URL or a parameter changed", .disabled("todo"))
    func returnsFalseWhenTheUrlOrAParameterChanged() async throws {}

    @Test("returns false when expires is before clock.now()", .disabled("todo"))
    func returnsFalseWhenExpiresIsBeforeClockNow() async throws {}
}

@Suite("urls.requestURLs")
struct RequestURLsContract {
    @Test("returns the URLGenerator in request.services", .disabled("todo"))
    func returnsTheUrlgeneratorInRequestServices() async throws {}
}

@Suite("urls.makeValidateSignature")
struct MakeValidateSignatureContract {
    @Test("uses the URLGenerator in request.services", .disabled("todo"))
    func usesTheUrlgeneratorInRequestServices() async throws {}
}

@Suite("urls.validateSignature")
struct ValidateSignatureContract {
    @Test("calls next for a valid signature", .disabled("todo"))
    func callsNextForAValidSignature() async throws {}

    @Test("throws HTTPError 403 \"Invalid signature.\" otherwise", .disabled("todo"))
    func throwsHttperror403InvalidSignatureOtherwise() async throws {}
}
