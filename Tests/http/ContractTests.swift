// Contract tests for http. Turn each disabled ("todo") test into a real one before you implement.

import Testing
@testable import LaraswiftHttp

@Suite("http.jsonStringLiteral")
struct JsonStringLiteralContract {
    @Test("builds the matching JSONValue case", .disabled("todo"))
    func buildsTheMatchingJsonvalueCase() async throws {}
}

@Suite("http.jsonIntegerLiteral")
struct JsonIntegerLiteralContract {
    @Test("builds the matching JSONValue case", .disabled("todo"))
    func buildsTheMatchingJsonvalueCase() async throws {}
}

@Suite("http.jsonFloatLiteral")
struct JsonFloatLiteralContract {
    @Test("builds the matching JSONValue case", .disabled("todo"))
    func buildsTheMatchingJsonvalueCase() async throws {}
}

@Suite("http.jsonBooleanLiteral")
struct JsonBooleanLiteralContract {
    @Test("builds the matching JSONValue case", .disabled("todo"))
    func buildsTheMatchingJsonvalueCase() async throws {}
}

@Suite("http.jsonArrayLiteral")
struct JsonArrayLiteralContract {
    @Test("builds the matching JSONValue case", .disabled("todo"))
    func buildsTheMatchingJsonvalueCase() async throws {}
}

@Suite("http.jsonDictionaryLiteral")
struct JsonDictionaryLiteralContract {
    @Test("builds an object; a later duplicate key wins", .disabled("todo"))
    func buildsAnObjectALaterDuplicateKeyWins() async throws {}
}

@Suite("http.jsonNilLiteral")
struct JsonNilLiteralContract {
    @Test("builds null", .disabled("todo"))
    func buildsNull() async throws {}
}

@Suite("http.jsonDecode")
struct JsonDecodeContract {
    @Test("decodes whole numbers as int and other numbers as double", .disabled("todo"))
    func decodesWholeNumbersAsIntAndOtherNumbersAsDouble() async throws {}
}

@Suite("http.jsonEncode")
struct JsonEncodeContract {
    @Test("encodes each case as the plain JSON value, with no case names", .disabled("todo"))
    func encodesEachCaseAsThePlainJsonValueWithNoCaseNames() async throws {}
}

@Suite("http.jsonAt")
struct JsonAtContract {
    @Test("follows object keys and array indexes (\"items.0.name\")", .disabled("todo"))
    func followsObjectKeysAndArrayIndexesItems0Name() async throws {}

    @Test("returns nil when a part of the path is missing", .disabled("todo"))
    func returnsNilWhenAPartOfThePathIsMissing() async throws {}
}

@Suite("http.jsonText")
struct JsonTextContract {
    @Test("returns the text of string, int, double and bool values, and nil for null, array and object", .disabled("todo"))
    func returnsTheTextOfStringIntDoubleAndBoolValuesAndNilForNullArr() async throws {}
}

@Suite("http.makeServices")
struct MakeServicesContract {
    @Test("get returns nil for every type", .disabled("todo"))
    func getReturnsNilForEveryType() async throws {}
}

@Suite("http.servicesSet")
struct ServicesSetContract {
    @Test("replaces an earlier service of the same type", .disabled("todo"))
    func replacesAnEarlierServiceOfTheSameType() async throws {}
}

@Suite("http.servicesGet")
struct ServicesGetContract {
    @Test("returns the service registered for exactly this type, or nil", .disabled("todo"))
    func returnsTheServiceRegisteredForExactlyThisTypeOrNil() async throws {}
}

@Suite("http.servicesRequire")
struct ServicesRequireContract {
    @Test("returns the service registered for this type", .disabled("todo"))
    func returnsTheServiceRegisteredForThisType() async throws {}

    @Test("stops the program with a message that names the type when it is missing (a programming error)", .disabled("todo"))
    func stopsTheProgramWithAMessageThatNamesTheTypeWhenItIsMissingAP() async throws {}
}

@Suite("http.makeRequest")
struct MakeRequestContract {
    @Test("splits uri into path and query string, and takes host from the Host header and scheme \"http\"", .disabled("todo"))
    func splitsUriIntoPathAndQueryStringAndTakesHostFromTheHostHeader() async throws {}

    @Test("parses the query string and an application/x-www-form-urlencoded body with PHP rules (a[b]=1, a[]=x) into strings", .disabled("todo"))
    func parsesTheQueryStringAndAnApplicationXWwwFormUrlencodedBodyWi() async throws {}

    @Test("parses an application/json body; input is the query values with the body values on top", .disabled("todo"))
    func parsesAnApplicationJsonBodyInputIsTheQueryValuesWithTheBodyV() async throws {}

    @Test("parses the Cookie header into cookies", .disabled("todo"))
    func parsesTheCookieHeaderIntoCookies() async throws {}

    @Test("leaves input as the query values when the body is not JSON or a form", .disabled("todo"))
    func leavesInputAsTheQueryValuesWhenTheBodyIsNotJsonOrAForm() async throws {}
}

@Suite("http.method")
struct MethodContract {
    @Test("returns the method given at init until it is set", .disabled("todo"))
    func returnsTheMethodGivenAtInitUntilItIsSet() async throws {}
}

@Suite("http.scheme")
struct SchemeContract {
    @Test("returns \"http\" until it is set", .disabled("todo"))
    func returnsHttpUntilItIsSet() async throws {}
}

@Suite("http.host")
struct HostContract {
    @Test("returns the Host header value until it is set", .disabled("todo"))
    func returnsTheHostHeaderValueUntilItIsSet() async throws {}
}

@Suite("http.remoteAddress")
struct RemoteAddressContract {
    @Test("returns nil until it is set", .disabled("todo"))
    func returnsNilUntilItIsSet() async throws {}
}

@Suite("http.path")
struct PathContract {
    @Test("always starts with /", .disabled("todo"))
    func alwaysStartsWith() async throws {}
}

@Suite("http.uri")
struct UriContract {
    @Test("returns the uri given at init", .disabled("todo"))
    func returnsTheUriGivenAtInit() async throws {}
}

@Suite("http.fullURL")
struct FullURLContract {
    @Test("returns scheme://host followed by uri", .disabled("todo"))
    func returnsSchemeHostFollowedByUri() async throws {}
}

@Suite("http.headers")
struct HeadersContract {
    @Test("returns the headers given at init until they are set", .disabled("todo"))
    func returnsTheHeadersGivenAtInitUntilTheyAreSet() async throws {}
}

@Suite("http.header")
struct HeaderContract {
    @Test("matches the name with any letter case", .disabled("todo"))
    func matchesTheNameWithAnyLetterCase() async throws {}

    @Test("returns the first value when there are several, and nil when there is none", .disabled("todo"))
    func returnsTheFirstValueWhenThereAreSeveralAndNilWhenThereIsNone() async throws {}
}

@Suite("http.body")
struct BodyContract {
    @Test("returns the body given at init", .disabled("todo"))
    func returnsTheBodyGivenAtInit() async throws {}
}

@Suite("http.input")
struct InputContract {
    @Test("is always an object", .disabled("todo"))
    func isAlwaysAnObject() async throws {}
}

@Suite("http.inputValue")
struct InputValueContract {
    @Test("returns the nested value for \"user.name\"", .disabled("todo"))
    func returnsTheNestedValueForUserName() async throws {}

    @Test("returns nil for a missing key", .disabled("todo"))
    func returnsNilForAMissingKey() async throws {}
}

@Suite("http.inputString")
struct InputStringContract {
    @Test("returns the stringValue of the input value at key", .disabled("todo"))
    func returnsTheStringvalueOfTheInputValueAtKey() async throws {}
}

@Suite("http.decode")
struct DecodeContract {
    @Test("decodes the input object into T", .disabled("todo"))
    func decodesTheInputObjectIntoT() async throws {}

    @Test("decodes form strings into Int, Double and Bool fields (\"42\", \"4.5\", \"1\", \"on\")", .disabled("todo"))
    func decodesFormStringsIntoIntDoubleAndBoolFields42451On() async throws {}

    @Test("fails with HTTPError 400 when the input does not match T", .disabled("todo"))
    func failsWithHttperror400WhenTheInputDoesNotMatchT() async throws {}
}

@Suite("http.parameters")
struct ParametersContract {
    @Test("is empty until the router sets it", .disabled("todo"))
    func isEmptyUntilTheRouterSetsIt() async throws {}
}

@Suite("http.parameter")
struct ParameterContract {
    @Test("returns the decoded value of {name} in the matched route, or nil", .disabled("todo"))
    func returnsTheDecodedValueOfNameInTheMatchedRouteOrNil() async throws {}
}

@Suite("http.cookies")
struct CookiesContract {
    @Test("returns the parsed Cookie header until set", .disabled("todo"))
    func returnsTheParsedCookieHeaderUntilSet() async throws {}
}

@Suite("http.cookie")
struct CookieContract {
    @Test("returns nil for a missing cookie", .disabled("todo"))
    func returnsNilForAMissingCookie() async throws {}
}

@Suite("http.expectsJSON")
struct ExpectsJSONContract {
    @Test("is true when the first Accept type contains /json or +json", .disabled("todo"))
    func isTrueWhenTheFirstAcceptTypeContainsJsonOrJson() async throws {}

    @Test("is true when X-Requested-With is XMLHttpRequest, X-PJAX is not set and Accept is missing or */*", .disabled("todo"))
    func isTrueWhenXRequestedWithIsXmlhttprequestXPjaxIsNotSetAndAcce() async throws {}

    @Test("is false otherwise", .disabled("todo"))
    func isFalseOtherwise() async throws {}
}

@Suite("http.services")
struct ServicesContract {
    @Test("returns the services given at init", .disabled("todo"))
    func returnsTheServicesGivenAtInit() async throws {}
}

@Suite("http.attribute")
struct AttributeContract {
    @Test("returns the last value set for T, or nil", .disabled("todo"))
    func returnsTheLastValueSetForTOrNil() async throws {}
}

@Suite("http.setAttribute")
struct SetAttributeContract {
    @Test("replaces an earlier value of the same type", .disabled("todo"))
    func replacesAnEarlierValueOfTheSameType() async throws {}
}

@Suite("http.onFinish")
struct OnFinishContract {
    @Test("callbacks registered on any copy of the request run, in order of registration, when finish() is called", .disabled("todo"))
    func callbacksRegisteredOnAnyCopyOfTheRequestRunInOrderOfRegistra() async throws {}
}

@Suite("http.finish")
struct FinishContract {
    @Test("runs each callback once; a second call does nothing", .disabled("todo"))
    func runsEachCallbackOnceASecondCallDoesNothing() async throws {}
}

@Suite("http.makeResponse")
struct MakeResponseContract {
    @Test("has no cookies, flash data or attributes", .disabled("todo"))
    func hasNoCookiesFlashDataOrAttributes() async throws {}
}

@Suite("http.status")
struct StatusContract {
    @Test("returns the status given at init or by withStatus", .disabled("todo"))
    func returnsTheStatusGivenAtInitOrByWithstatus() async throws {}
}

@Suite("http.responseHeaders")
struct ResponseHeadersContract {
    @Test("returns the headers given at init and by withHeader", .disabled("todo"))
    func returnsTheHeadersGivenAtInitAndByWithheader() async throws {}
}

@Suite("http.responseBody")
struct ResponseBodyContract {
    @Test("returns the body given at init or by withBody", .disabled("todo"))
    func returnsTheBodyGivenAtInitOrByWithbody() async throws {}
}

@Suite("http.text")
struct TextContract {
    @Test("has status 200 and Content-Type text/plain; charset=utf-8", .disabled("todo"))
    func hasStatus200AndContentTypeTextPlainCharsetUtf8() async throws {}
}

@Suite("http.html")
struct HtmlContract {
    @Test("has status 200 and Content-Type text/html; charset=utf-8", .disabled("todo"))
    func hasStatus200AndContentTypeTextHtmlCharsetUtf8() async throws {}
}

@Suite("http.json")
struct JsonContract {
    @Test("has status 200 and Content-Type application/json", .disabled("todo"))
    func hasStatus200AndContentTypeApplicationJson() async throws {}

    @Test("encodes dates as ISO 8601", .disabled("todo"))
    func encodesDatesAsIso8601() async throws {}
}

@Suite("http.created")
struct CreatedContract {
    @Test("is json(value) with status 201", .disabled("todo"))
    func isJsonValueWithStatus201() async throws {}
}

@Suite("http.noContent")
struct NoContentContract {
    @Test("has status 204 and an empty body", .disabled("todo"))
    func hasStatus204AndAnEmptyBody() async throws {}
}

@Suite("http.redirect")
struct RedirectContract {
    @Test("has status 302 and the Location header", .disabled("todo"))
    func hasStatus302AndTheLocationHeader() async throws {}
}

@Suite("http.back")
struct BackContract {
    @Test("redirects to the Referer header, or to / when it is missing", .disabled("todo"))
    func redirectsToTheRefererHeaderOrToWhenItIsMissing() async throws {}
}

@Suite("http.withStatus")
struct WithStatusContract {
    @Test("keeps all other parts", .disabled("todo"))
    func keepsAllOtherParts() async throws {}
}

@Suite("http.withHeader")
struct WithHeaderContract {
    @Test("replaces the existing values of that header", .disabled("todo"))
    func replacesTheExistingValuesOfThatHeader() async throws {}
}

@Suite("http.withBody")
struct WithBodyContract {
    @Test("sets the body and Content-Type", .disabled("todo"))
    func setsTheBodyAndContentType() async throws {}
}

@Suite("http.withCookie")
struct WithCookieContract {
    @Test("replaces a queued cookie with the same name", .disabled("todo"))
    func replacesAQueuedCookieWithTheSameName() async throws {}
}

@Suite("http.with")
struct WithContract {
    @Test("adds key to flash; the web middleware puts it in the session", .disabled("todo"))
    func addsKeyToFlashTheWebMiddlewarePutsItInTheSession() async throws {}
}

@Suite("http.responseCookies")
struct ResponseCookiesContract {
    @Test("returns them in the order they were queued", .disabled("todo"))
    func returnsThemInTheOrderTheyWereQueued() async throws {}
}

@Suite("http.flash")
struct FlashContract {
    @Test("is empty unless with(_:_:) was used", .disabled("todo"))
    func isEmptyUnlessWithWasUsed() async throws {}
}

@Suite("http.withAttribute")
struct WithAttributeContract {
    @Test("replaces an earlier value of the same type", .disabled("todo"))
    func replacesAnEarlierValueOfTheSameType() async throws {}
}

@Suite("http.responseAttribute")
struct ResponseAttributeContract {
    @Test("returns nil when none is attached", .disabled("todo"))
    func returnsNilWhenNoneIsAttached() async throws {}
}

@Suite("http.withoutAttribute")
struct WithoutAttributeContract {
    @Test("attribute(T.self) is nil on the copy", .disabled("todo"))
    func attributeTSelfIsNilOnTheCopy() async throws {}
}

@Suite("http.cookieHeader")
struct CookieHeaderContract {
    @Test("writes name=value with Path, Domain, Expires, Max-Age, Secure, HttpOnly and SameSite when set", .disabled("todo"))
    func writesNameValueWithPathDomainExpiresMaxAgeSecureHttponlyAndS() async throws {}

    @Test("percent-encodes the value", .disabled("todo"))
    func percentEncodesTheValue() async throws {}
}

@Suite("http.forgetCookie")
struct ForgetCookieContract {
    @Test("has an empty value and an expiry date in the past", .disabled("todo"))
    func hasAnEmptyValueAndAnExpiryDateInThePast() async throws {}
}

@Suite("http.abort")
struct AbortContract {
    @Test("throws HTTPError with the status and an empty message", .disabled("todo"))
    func throwsHttperrorWithTheStatusAndAnEmptyMessage() async throws {}
}

@Suite("http.abortWithMessage")
struct AbortWithMessageContract {
    @Test("throws HTTPError with the status and message", .disabled("todo"))
    func throwsHttperrorWithTheStatusAndMessage() async throws {}
}
