// Contract tests for middleware. Turn each disabled ("todo") test into a real one before you implement.

import Testing
@testable import LaraswiftMiddleware

@Suite("middleware.makeSecurityHeaders")
struct MakeSecurityHeadersContract {
    @Test("has no settings", .disabled("todo"))
    func hasNoSettings() async throws {}
}

@Suite("middleware.securityHeaders")
struct SecurityHeadersContract {
    @Test("adds X-Content-Type-Options: nosniff, X-Frame-Options: SAMEORIGIN and Referrer-Policy: strict-origin-when-cross-origin", .disabled("todo"))
    func addsXContentTypeOptionsNosniffXFrameOptionsSameoriginAndRefe() async throws {}

    @Test("keeps a header that the handler already set", .disabled("todo"))
    func keepsAHeaderThatTheHandlerAlreadySet() async throws {}
}

@Suite("middleware.makeTrustProxies")
struct MakeTrustProxiesContract {
    @Test("trusts no proxy with an empty list", .disabled("todo"))
    func trustsNoProxyWithAnEmptyList() async throws {}
}

@Suite("middleware.trustProxies")
struct TrustProxiesContract {
    @Test("sets scheme, host and remoteAddress from X-Forwarded-Proto, X-Forwarded-Host and the first X-Forwarded-For address when remoteAddress is trusted", .disabled("todo"))
    func setsSchemeHostAndRemoteaddressFromXForwardedProtoXForwardedH() async throws {}

    @Test("ignores the X-Forwarded-* headers from other addresses", .disabled("todo"))
    func ignoresTheXForwardedHeadersFromOtherAddresses() async throws {}
}

@Suite("middleware.makeTrustHosts")
struct MakeTrustHostsContract {
    @Test("allows all hosts with an empty list", .disabled("todo"))
    func allowsAllHostsWithAnEmptyList() async throws {}
}

@Suite("middleware.trustHosts")
struct TrustHostsContract {
    @Test("calls next when the host without its port matches", .disabled("todo"))
    func callsNextWhenTheHostWithoutItsPortMatches() async throws {}

    @Test("throws HTTPError 400 \"Invalid host.\" otherwise", .disabled("todo"))
    func throwsHttperror400InvalidHostOtherwise() async throws {}
}

@Suite("middleware.makeHandleCors")
struct MakeHandleCorsContract {
    @Test("applies only to paths that match config.paths (\"api/*\")", .disabled("todo"))
    func appliesOnlyToPathsThatMatchConfigPathsApi() async throws {}
}

@Suite("middleware.handleCors")
struct HandleCorsContract {
    @Test("answers an OPTIONS request with Origin and Access-Control-Request-Method on a matching path with 204 and the allow headers, without calling next", .disabled("todo"))
    func answersAnOptionsRequestWithOriginAndAccessControlRequestMeth() async throws {}

    @Test("adds Access-Control-Allow-Origin (and Allow-Credentials when supportsCredentials) to responses for an allowed Origin", .disabled("todo"))
    func addsAccessControlAllowOriginAndAllowCredentialsWhenSupportsc() async throws {}

    @Test("leaves requests to other paths and requests without Origin unchanged", .disabled("todo"))
    func leavesRequestsToOtherPathsAndRequestsWithoutOriginUnchanged() async throws {}
}

@Suite("middleware.makeSpoofMethod")
struct MakeSpoofMethodContract {
    @Test("has no settings", .disabled("todo"))
    func hasNoSettings() async throws {}
}

@Suite("middleware.spoofMethod")
struct SpoofMethodContract {
    @Test("changes a POST to the PUT, PATCH or DELETE in the _method input or the X-HTTP-Method-Override header", .disabled("todo"))
    func changesAPostToThePutPatchOrDeleteInTheMethodInputOrTheXHttpM() async throws {}

    @Test("ignores other values and requests that are not POST", .disabled("todo"))
    func ignoresOtherValuesAndRequestsThatAreNotPost() async throws {}
}

@Suite("middleware.makeTrimStrings")
struct MakeTrimStringsContract {
    @Test("the kernel passes password, password_confirmation and current_password, as Laravel does", .disabled("todo"))
    func theKernelPassesPasswordPasswordConfirmationAndCurrentPasswor() async throws {}
}

@Suite("middleware.trimStrings")
struct TrimStringsContract {
    @Test("trims white space at both ends of each string value, also in nested arrays and objects", .disabled("todo"))
    func trimsWhiteSpaceAtBothEndsOfEachStringValueAlsoInNestedArrays() async throws {}

    @Test("does not change the fields in except", .disabled("todo"))
    func doesNotChangeTheFieldsInExcept() async throws {}
}

@Suite("middleware.makeConvertEmptyStringsToNull")
struct MakeConvertEmptyStringsToNullContract {
    @Test("has no settings", .disabled("todo"))
    func hasNoSettings() async throws {}
}

@Suite("middleware.convertEmptyStrings")
struct ConvertEmptyStringsContract {
    @Test("changes each empty string value in the input to null, also in nested arrays and objects", .disabled("todo"))
    func changesEachEmptyStringValueInTheInputToNullAlsoInNestedArray() async throws {}
}
