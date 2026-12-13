// Contract tests for http. Turn each disabled ("todo") test into a real one before you implement.

import Foundation
import Testing
@testable import LaraswiftHttp

// MARK: - Test helpers

struct Mailer: Sendable, Equatable {
    var name: String
}

struct Logger: Sendable {}

struct UserInput: Decodable, Equatable {
    struct Address: Decodable, Equatable {
        var city: String
    }
    var name: String
    var age: Int
    var nickname: String?
    var tags: [String]
    var address: Address
}

struct FormInput: Decodable, Equatable {
    var count: Int
    var price: Double
    var active: Bool
    var agree: Bool
    var off: Bool
}

/// Collects text from onFinish callbacks.
final class Log: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [String] = []
    func add(_ entry: String) { lock.withLock { stored.append(entry) } }
    var entries: [String] { lock.withLock { stored } }
}

func makeRequest(
    method: HTTPRequest.Method = .get,
    uri: String = "/",
    headers: HTTPFields = [:],
    body: String = ""
) -> Request {
    Request(method: method, uri: uri, headers: headers, body: Array(body.utf8), services: Services())
}

@Suite("http.jsonStringLiteral")
struct JsonStringLiteralContract {
    @Test("builds the matching JSONValue case")
    func buildsTheMatchingJsonvalueCase() async throws {
        let value: JSONValue = "hello"
        #expect(value == .string("hello"))
    }
}

@Suite("http.jsonIntegerLiteral")
struct JsonIntegerLiteralContract {
    @Test("builds the matching JSONValue case")
    func buildsTheMatchingJsonvalueCase() async throws {
        let value: JSONValue = 42
        #expect(value == .int(42))
    }
}

@Suite("http.jsonFloatLiteral")
struct JsonFloatLiteralContract {
    @Test("builds the matching JSONValue case")
    func buildsTheMatchingJsonvalueCase() async throws {
        let value: JSONValue = 4.5
        #expect(value == .double(4.5))
    }
}

@Suite("http.jsonBooleanLiteral")
struct JsonBooleanLiteralContract {
    @Test("builds the matching JSONValue case")
    func buildsTheMatchingJsonvalueCase() async throws {
        let value: JSONValue = true
        #expect(value == .bool(true))
    }
}

@Suite("http.jsonArrayLiteral")
struct JsonArrayLiteralContract {
    @Test("builds the matching JSONValue case")
    func buildsTheMatchingJsonvalueCase() async throws {
        let value: JSONValue = [1, "a", nil]
        #expect(value == .array([.int(1), .string("a"), .null]))
    }
}

@Suite("http.jsonDictionaryLiteral")
struct JsonDictionaryLiteralContract {
    @Test("builds an object; a later duplicate key wins")
    func buildsAnObjectALaterDuplicateKeyWins() async throws {
        let value: JSONValue = ["a": 1, "b": 2, "a": 3]
        #expect(value == .object(["a": .int(3), "b": .int(2)]))
    }
}

@Suite("http.jsonNilLiteral")
struct JsonNilLiteralContract {
    @Test("builds null")
    func buildsNull() async throws {
        let value: JSONValue = nil
        #expect(value == .null)
    }
}

@Suite("http.jsonDecode")
struct JsonDecodeContract {
    @Test("decodes whole numbers as int and other numbers as double")
    func decodesWholeNumbersAsIntAndOtherNumbersAsDouble() async throws {
        let text = #"{"i": 3, "d": 2.5, "b": true, "n": null, "s": "x", "a": [1, false]}"#
        let value = try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))
        #expect(value == .object([
            "i": .int(3), "d": .double(2.5), "b": .bool(true), "n": .null, "s": .string("x"),
            "a": .array([.int(1), .bool(false)]),
        ]))
    }
}

@Suite("http.jsonEncode")
struct JsonEncodeContract {
    @Test("encodes each case as the plain JSON value, with no case names")
    func encodesEachCaseAsThePlainJsonValueWithNoCaseNames() async throws {
        let value: JSONValue = ["a": [1, 2.5, "x", true, nil]]
        let data = try JSONEncoder().encode(value)
        #expect(String(decoding: data, as: UTF8.self) == #"{"a":[1,2.5,"x",true,null]}"#)
    }
}

@Suite("http.jsonAt")
struct JsonAtContract {
    @Test("follows object keys and array indexes (\"items.0.name\")")
    func followsObjectKeysAndArrayIndexesItems0Name() async throws {
        let value: JSONValue = ["items": [["name": "pen"], ["name": "cup"]]]
        #expect(value.at("items.0.name") == .string("pen"))
        #expect(value.at("items.1") == ["name": "cup"])
    }

    @Test("returns nil when a part of the path is missing")
    func returnsNilWhenAPartOfThePathIsMissing() async throws {
        let value: JSONValue = ["items": [["name": "pen"]]]
        #expect(value.at("items.5.name") == nil)
        #expect(value.at("items.0.price") == nil)
        #expect(value.at("other") == nil)
        #expect(value.at("items.0.name.x") == nil)
    }
}

@Suite("http.jsonText")
struct JsonTextContract {
    @Test("returns the text of string, int, double and bool values, and nil for null, array and object")
    func returnsTheTextOfStringIntDoubleAndBoolValuesAndNilForNullArr() async throws {
        #expect(JSONValue.string("a").stringValue == "a")
        #expect(JSONValue.int(7).stringValue == "7")
        #expect(JSONValue.double(1.5).stringValue == "1.5")
        #expect(JSONValue.bool(true).stringValue == "true")
        #expect(JSONValue.null.stringValue == nil)
        #expect(JSONValue.array([]).stringValue == nil)
        #expect(JSONValue.object([:]).stringValue == nil)
    }
}

@Suite("http.makeServices")
struct MakeServicesContract {
    @Test("get returns nil for every type")
    func getReturnsNilForEveryType() async throws {
        let services = Services()
        #expect(services.get(Mailer.self) == nil)
        #expect(services.get(String.self) == nil)
    }
}

@Suite("http.servicesSet")
struct ServicesSetContract {
    @Test("replaces an earlier service of the same type")
    func replacesAnEarlierServiceOfTheSameType() async throws {
        var services = Services()
        services.set(Mailer(name: "first"))
        services.set(Mailer(name: "second"))
        #expect(services.get(Mailer.self)?.name == "second")
    }
}

@Suite("http.servicesGet")
struct ServicesGetContract {
    @Test("returns the service registered for exactly this type, or nil")
    func returnsTheServiceRegisteredForExactlyThisTypeOrNil() async throws {
        var services = Services()
        services.set(Mailer(name: "smtp"))
        #expect(services.get(Mailer.self)?.name == "smtp")
        #expect(services.get(Logger.self) == nil)
        #expect(services.get(Mailer?.self) == nil)
    }
}

@Suite("http.servicesRequire")
struct ServicesRequireContract {
    @Test("returns the service registered for this type")
    func returnsTheServiceRegisteredForThisType() async throws {
        var services = Services()
        services.set(Mailer(name: "smtp"))
        #expect(services.require(Mailer.self).name == "smtp")
    }

    @Test("stops the program with a message that names the type when it is missing (a programming error)")
    func stopsTheProgramWithAMessageThatNamesTheTypeWhenItIsMissingAP() async throws {
        #expect(missingServiceMessage(Mailer.self).contains("Mailer"))
        await #expect(processExitsWith: .failure) {
            _ = Services().require(Mailer.self)
        }
    }
}

@Suite("http.makeRequest")
struct MakeRequestContract {
    @Test("splits uri into path and query string, and takes host from the Host header and scheme \"http\"")
    func splitsUriIntoPathAndQueryStringAndTakesHostFromTheHostHeader() async throws {
        let request = makeRequest(uri: "/users/5?sort=name", headers: [HTTPField.Name("Host")!: "example.com:8080"])
        #expect(request.path == "/users/5")
        #expect(request.uri == "/users/5?sort=name")
        #expect(request.string("sort") == "name")
        #expect(request.host == "example.com:8080")
        #expect(request.scheme == "http")
    }

    @Test("parses the query string and an application/x-www-form-urlencoded body with PHP rules (a[b]=1, a[]=x) into strings")
    func parsesTheQueryStringAndAnApplicationXWwwFormUrlencodedBodyWi() async throws {
        let body = "user%5Bname%5D=Ann+Lee&tags[]=a&tags[]=b&n=42&empty"
        let request = makeRequest(
            method: .post, uri: "/save?page=2",
            headers: [.contentType: "Application/X-WWW-Form-Urlencoded; charset=UTF-8"],
            body: body
        )
        #expect(request.input == [
            "page": "2", "user": ["name": "Ann Lee"], "tags": ["a", "b"], "n": "42", "empty": "",
        ])
    }

    @Test("parses an application/json body; input is the query values with the body values on top")
    func parsesAnApplicationJsonBodyInputIsTheQueryValuesWithTheBodyV() async throws {
        let request = makeRequest(
            method: .post, uri: "/save?a=query&b=query",
            headers: [.contentType: "application/json; charset=utf-8"],
            body: #"{"b": 2, "c": {"d": [true]}}"#
        )
        #expect(request.input == ["a": "query", "b": 2, "c": ["d": [true]]])
    }

    @Test("parses the Cookie header into cookies")
    func parsesTheCookieHeaderIntoCookies() async throws {
        let request = makeRequest(headers: [.cookie: "a=1; b=hello%20world"])
        #expect(request.cookies == ["a": "1", "b": "hello world"])
    }

    @Test("leaves input as the query values when the body is not JSON or a form")
    func leavesInputAsTheQueryValuesWhenTheBodyIsNotJsonOrAForm() async throws {
        let request = makeRequest(
            method: .post, uri: "/x?a=1", headers: [.contentType: "text/plain"], body: "b=2"
        )
        #expect(request.input == ["a": "1"])
    }
}

@Suite("http.method")
struct MethodContract {
    @Test("returns the method given at init until it is set")
    func returnsTheMethodGivenAtInitUntilItIsSet() async throws {
        var request = makeRequest(method: .post)
        #expect(request.method == .post)
        request.method = .put
        #expect(request.method == .put)
    }
}

@Suite("http.scheme")
struct SchemeContract {
    @Test("returns \"http\" until it is set")
    func returnsHttpUntilItIsSet() async throws {
        var request = makeRequest()
        #expect(request.scheme == "http")
        request.scheme = "https"
        #expect(request.scheme == "https")
    }
}

@Suite("http.host")
struct HostContract {
    @Test("returns the Host header value until it is set")
    func returnsTheHostHeaderValueUntilItIsSet() async throws {
        var request = makeRequest(headers: [HTTPField.Name("Host")!: "a.test"])
        #expect(request.host == "a.test")
        request.host = "b.test"
        #expect(request.host == "b.test")
    }
}

@Suite("http.remoteAddress")
struct RemoteAddressContract {
    @Test("returns nil until it is set")
    func returnsNilUntilItIsSet() async throws {
        var request = makeRequest()
        #expect(request.remoteAddress == nil)
        request.remoteAddress = "10.0.0.1"
        #expect(request.remoteAddress == "10.0.0.1")
    }
}

@Suite("http.path")
struct PathContract {
    @Test("always starts with /")
    func alwaysStartsWith() async throws {
        #expect(makeRequest(uri: "").path == "/")
        #expect(makeRequest(uri: "?a=1").path == "/")
        #expect(makeRequest(uri: "users").path == "/users")
        #expect(makeRequest(uri: "/users#top").path == "/users")
    }
}

@Suite("http.uri")
struct UriContract {
    @Test("returns the uri given at init")
    func returnsTheUriGivenAtInit() async throws {
        #expect(makeRequest(uri: "/a/b?c=d").uri == "/a/b?c=d")
    }
}

@Suite("http.fullURL")
struct FullURLContract {
    @Test("returns scheme://host followed by uri")
    func returnsSchemeHostFollowedByUri() async throws {
        var request = makeRequest(uri: "/a?b=1", headers: [HTTPField.Name("Host")!: "example.com"])
        #expect(request.fullURL == "http://example.com/a?b=1")
        request.scheme = "https"
        #expect(request.fullURL == "https://example.com/a?b=1")
    }
}

@Suite("http.headers")
struct HeadersContract {
    @Test("returns the headers given at init until they are set")
    func returnsTheHeadersGivenAtInitUntilTheyAreSet() async throws {
        var request = makeRequest(headers: [.accept: "text/html"])
        #expect(request.headers == [.accept: "text/html"])
        request.headers = [.accept: "application/json"]
        #expect(request.headers == [.accept: "application/json"])
    }
}

@Suite("http.header")
struct HeaderContract {
    @Test("matches the name with any letter case")
    func matchesTheNameWithAnyLetterCase() async throws {
        let request = makeRequest(headers: [HTTPField.Name("X-Token")!: "abc"])
        #expect(request.header("x-token") == "abc")
        #expect(request.header("X-TOKEN") == "abc")
    }

    @Test("returns the first value when there are several, and nil when there is none")
    func returnsTheFirstValueWhenThereAreSeveralAndNilWhenThereIsNone() async throws {
        var headers = HTTPFields()
        headers.append(HTTPField(name: HTTPField.Name("X-A")!, value: "one"))
        headers.append(HTTPField(name: HTTPField.Name("X-A")!, value: "two"))
        let request = makeRequest(headers: headers)
        #expect(request.header("X-A") == "one")
        #expect(request.header("X-B") == nil)
    }
}

@Suite("http.body")
struct BodyContract {
    @Test("returns the body given at init")
    func returnsTheBodyGivenAtInit() async throws {
        let request = Request(method: .post, uri: "/", headers: [:], body: [1, 2, 3], services: Services())
        #expect(request.body == [1, 2, 3])
    }
}

@Suite("http.input")
struct InputContract {
    @Test("is always an object")
    func isAlwaysAnObject() async throws {
        var request = makeRequest(
            method: .post, headers: [.contentType: "application/json"], body: "[1, 2]"
        )
        #expect(request.input == .object([:]))
        #expect(makeRequest().input == .object([:]))
        request.input = ["a": 1]
        #expect(request.input == ["a": 1])
    }
}

@Suite("http.inputValue")
struct InputValueContract {
    @Test("returns the nested value for \"user.name\"")
    func returnsTheNestedValueForUserName() async throws {
        let request = makeRequest(uri: "/?user[name]=Ann")
        #expect(request.input("user.name") == "Ann")
    }

    @Test("returns nil for a missing key")
    func returnsNilForAMissingKey() async throws {
        let request = makeRequest(uri: "/?a=1")
        #expect(request.input("b") == nil)
        #expect(request.input("a.b") == nil)
    }
}

@Suite("http.inputString")
struct InputStringContract {
    @Test("returns the stringValue of the input value at key")
    func returnsTheStringvalueOfTheInputValueAtKey() async throws {
        let request = makeRequest(
            method: .post, headers: [.contentType: "application/json"], body: #"{"n": 5, "s": "x", "o": {}}"#
        )
        #expect(request.string("n") == "5")
        #expect(request.string("s") == "x")
        #expect(request.string("o") == nil)
        #expect(request.string("missing") == nil)
    }
}

@Suite("http.decode")
struct DecodeContract {
    @Test("decodes the input object into T")
    func decodesTheInputObjectIntoT() async throws {
        let request = makeRequest(
            method: .post, headers: [.contentType: "application/json"],
            body: #"{"name": "Ann", "age": 30, "tags": ["a"], "address": {"city": "Oslo"}}"#
        )
        let user = try request.decode(UserInput.self)
        #expect(user == UserInput(name: "Ann", age: 30, nickname: nil, tags: ["a"], address: .init(city: "Oslo")))
    }

    @Test("decodes form strings into Int, Double and Bool fields (\"42\", \"4.5\", \"1\", \"on\")")
    func decodesFormStringsIntoIntDoubleAndBoolFields42451On() async throws {
        let request = makeRequest(
            method: .post, headers: [.contentType: "application/x-www-form-urlencoded"],
            body: "count=42&price=4.5&active=1&agree=on&off=false"
        )
        let form = try request.decode(FormInput.self)
        #expect(form == FormInput(count: 42, price: 4.5, active: true, agree: true, off: false))
    }

    @Test("fails with HTTPError 400 when the input does not match T")
    func failsWithHttperror400WhenTheInputDoesNotMatchT() async throws {
        let missing = makeRequest(uri: "/?count=1")
        #expect(throws: HTTPError.self) { try missing.decode(FormInput.self) }
        let wrong = makeRequest(uri: "/?count=abc&price=1&active=1&agree=1&off=0")
        do {
            _ = try wrong.decode(FormInput.self)
            Issue.record("decode did not fail")
        } catch {
            #expect(error.status == .badRequest)
            #expect(error.message.contains("count"))
        }
    }
}

@Suite("http.parameters")
struct ParametersContract {
    @Test("is empty until the router sets it")
    func isEmptyUntilTheRouterSetsIt() async throws {
        var request = makeRequest()
        #expect(request.parameters.isEmpty)
        request.parameters = ["id": "5"]
        #expect(request.parameters == ["id": "5"])
    }
}

@Suite("http.parameter")
struct ParameterContract {
    @Test("returns the decoded value of {name} in the matched route, or nil")
    func returnsTheDecodedValueOfNameInTheMatchedRouteOrNil() async throws {
        var request = makeRequest()
        request.parameters = ["name": "Ann Lee"]
        #expect(request.parameter("name") == "Ann Lee")
        #expect(request.parameter("id") == nil)
    }
}

@Suite("http.cookies")
struct CookiesContract {
    @Test("returns the parsed Cookie header until set")
    func returnsTheParsedCookieHeaderUntilSet() async throws {
        var request = makeRequest(headers: [.cookie: "a=1"])
        #expect(request.cookies == ["a": "1"])
        request.cookies = ["b": "2"]
        #expect(request.cookies == ["b": "2"])
    }
}

@Suite("http.cookie")
struct CookieContract {
    @Test("returns nil for a missing cookie")
    func returnsNilForAMissingCookie() async throws {
        let request = makeRequest(headers: [.cookie: "a=1"])
        #expect(request.cookie("a") == "1")
        #expect(request.cookie("b") == nil)
    }
}

@Suite("http.expectsJSON")
struct ExpectsJSONContract {
    @Test("is true when the first Accept type contains /json or +json")
    func isTrueWhenTheFirstAcceptTypeContainsJsonOrJson() async throws {
        #expect(makeRequest(headers: [.accept: "application/json, text/html"]).expectsJSON)
        #expect(makeRequest(headers: [.accept: "application/vnd.api+json"]).expectsJSON)
        #expect(!makeRequest(headers: [.accept: "text/html, application/json"]).expectsJSON)
    }

    @Test("is true when X-Requested-With is XMLHttpRequest, X-PJAX is not set and Accept is missing or */*")
    func isTrueWhenXRequestedWithIsXmlhttprequestXPjaxIsNotSetAndAcce() async throws {
        let ajax = HTTPField.Name("X-Requested-With")!
        #expect(makeRequest(headers: [ajax: "XMLHttpRequest"]).expectsJSON)
        #expect(makeRequest(headers: [ajax: "XMLHttpRequest", .accept: "*/*"]).expectsJSON)
        #expect(!makeRequest(headers: [ajax: "XMLHttpRequest", .accept: "text/html"]).expectsJSON)
        #expect(!makeRequest(headers: [ajax: "XMLHttpRequest", HTTPField.Name("X-PJAX")!: "true"]).expectsJSON)
    }

    @Test("is false otherwise")
    func isFalseOtherwise() async throws {
        #expect(!makeRequest().expectsJSON)
        #expect(!makeRequest(headers: [.accept: "text/html"]).expectsJSON)
        #expect(!makeRequest(headers: [.accept: "*/*"]).expectsJSON)
    }
}

@Suite("http.services")
struct ServicesContract {
    @Test("returns the services given at init")
    func returnsTheServicesGivenAtInit() async throws {
        var services = Services()
        services.set(Mailer(name: "smtp"))
        let request = Request(method: .get, uri: "/", headers: [:], body: [], services: services)
        #expect(request.services.get(Mailer.self)?.name == "smtp")
    }
}

@Suite("http.attribute")
struct AttributeContract {
    @Test("returns the last value set for T, or nil")
    func returnsTheLastValueSetForTOrNil() async throws {
        var request = makeRequest()
        #expect(request.attribute(Mailer.self) == nil)
        request.setAttribute(Mailer(name: "a"))
        #expect(request.attribute(Mailer.self)?.name == "a")
        #expect(request.attribute(Logger.self) == nil)
    }
}

@Suite("http.setAttribute")
struct SetAttributeContract {
    @Test("replaces an earlier value of the same type")
    func replacesAnEarlierValueOfTheSameType() async throws {
        var request = makeRequest()
        request.setAttribute(Mailer(name: "a"))
        request.setAttribute(Mailer(name: "b"))
        #expect(request.attribute(Mailer.self)?.name == "b")
    }
}

@Suite("http.onFinish")
struct OnFinishContract {
    @Test("callbacks registered on any copy of the request run, in order of registration, when finish() is called")
    func callbacksRegisteredOnAnyCopyOfTheRequestRunInOrderOfRegistra() async throws {
        let log = Log()
        let request = makeRequest()
        var copy = request
        copy.setAttribute(Mailer(name: "x"))
        request.onFinish { log.add("first") }
        copy.onFinish { log.add("second") }
        request.onFinish { log.add("third") }
        #expect(log.entries.isEmpty)
        await request.finish()
        #expect(log.entries == ["first", "second", "third"])
    }
}

@Suite("http.finish")
struct FinishContract {
    @Test("runs each callback once; a second call does nothing")
    func runsEachCallbackOnceASecondCallDoesNothing() async throws {
        let log = Log()
        let request = makeRequest()
        request.onFinish { log.add("once") }
        await request.finish()
        await request.finish()
        #expect(log.entries == ["once"])
    }
}

@Suite("http.makeResponse")
struct MakeResponseContract {
    @Test("has no cookies, flash data or attributes")
    func hasNoCookiesFlashDataOrAttributes() async throws {
        let response = Response(status: .ok, headers: [:], body: [])
        #expect(response.cookies.isEmpty)
        #expect(response.flash.isEmpty)
        #expect(response.attribute(Mailer.self) == nil)
    }
}

@Suite("http.status")
struct StatusContract {
    @Test("returns the status given at init or by withStatus")
    func returnsTheStatusGivenAtInitOrByWithstatus() async throws {
        let response = Response(status: .accepted, headers: [:], body: [])
        #expect(response.status == .accepted)
        #expect(response.withStatus(.notFound).status == .notFound)
    }
}

@Suite("http.responseHeaders")
struct ResponseHeadersContract {
    @Test("returns the headers given at init and by withHeader")
    func returnsTheHeadersGivenAtInitAndByWithheader() async throws {
        let response = Response(status: .ok, headers: [.cacheControl: "no-cache"], body: [])
        #expect(response.headers[.cacheControl] == "no-cache")
        let changed = response.withHeader("X-Id", "7")
        #expect(changed.headers[HTTPField.Name("X-Id")!] == "7")
        #expect(changed.headers[.cacheControl] == "no-cache")
    }
}

@Suite("http.responseBody")
struct ResponseBodyContract {
    @Test("returns the body given at init or by withBody")
    func returnsTheBodyGivenAtInitOrByWithbody() async throws {
        let response = Response(status: .ok, headers: [:], body: [1, 2])
        #expect(response.body == [1, 2])
        #expect(response.withBody([3], contentType: "application/octet-stream").body == [3])
    }
}

@Suite("http.text")
struct TextContract {
    @Test("has status 200 and Content-Type text/plain; charset=utf-8")
    func hasStatus200AndContentTypeTextPlainCharsetUtf8() async throws {
        let response = Response.text("hi")
        #expect(response.status == .ok)
        #expect(response.headers[.contentType] == "text/plain; charset=utf-8")
        #expect(response.body == Array("hi".utf8))
    }
}

@Suite("http.html")
struct HtmlContract {
    @Test("has status 200 and Content-Type text/html; charset=utf-8")
    func hasStatus200AndContentTypeTextHtmlCharsetUtf8() async throws {
        let response = Response.html("<p>hi</p>")
        #expect(response.status == .ok)
        #expect(response.headers[.contentType] == "text/html; charset=utf-8")
        #expect(response.body == Array("<p>hi</p>".utf8))
    }
}

@Suite("http.json")
struct JsonContract {
    @Test("has status 200 and Content-Type application/json")
    func hasStatus200AndContentTypeApplicationJson() async throws {
        let response = try Response.json(["a": 1])
        #expect(response.status == .ok)
        #expect(response.headers[.contentType] == "application/json")
        #expect(String(decoding: response.body, as: UTF8.self) == #"{"a":1}"#)
    }

    @Test("encodes dates as ISO 8601")
    func encodesDatesAsIso8601() async throws {
        let response = try Response.json(["at": Date(timeIntervalSince1970: 0)])
        #expect(String(decoding: response.body, as: UTF8.self) == #"{"at":"1970-01-01T00:00:00Z"}"#)
    }
}

@Suite("http.created")
struct CreatedContract {
    @Test("is json(value) with status 201")
    func isJsonValueWithStatus201() async throws {
        let response = try Response.created(["id": 5])
        let plain = try Response.json(["id": 5])
        #expect(response.status == .created)
        #expect(response.body == plain.body)
        #expect(response.headers == plain.headers)
    }
}

@Suite("http.noContent")
struct NoContentContract {
    @Test("has status 204 and an empty body")
    func hasStatus204AndAnEmptyBody() async throws {
        let response = Response.noContent()
        #expect(response.status == .noContent)
        #expect(response.body.isEmpty)
    }
}

@Suite("http.redirect")
struct RedirectContract {
    @Test("has status 302 and the Location header")
    func hasStatus302AndTheLocationHeader() async throws {
        let response = Response.redirect(to: "/login")
        #expect(response.status == .found)
        #expect(response.headers[.location] == "/login")
    }
}

@Suite("http.back")
struct BackContract {
    @Test("redirects to the Referer header, or to / when it is missing")
    func redirectsToTheRefererHeaderOrToWhenItIsMissing() async throws {
        let withReferer = makeRequest(headers: [HTTPField.Name("Referer")!: "/form"])
        #expect(Response.back(from: withReferer).headers[.location] == "/form")
        #expect(Response.back(from: withReferer).status == .found)
        #expect(Response.back(from: makeRequest()).headers[.location] == "/")
    }
}

@Suite("http.withStatus")
struct WithStatusContract {
    @Test("keeps all other parts")
    func keepsAllOtherParts() async throws {
        let response = Response.text("hi")
            .withCookie(Cookie(name: "a", value: "1"))
            .with("notice", "saved")
            .withAttribute(Mailer(name: "m"))
        let changed = response.withStatus(.accepted)
        #expect(changed.status == .accepted)
        #expect(changed.headers == response.headers)
        #expect(changed.body == response.body)
        #expect(changed.cookies == response.cookies)
        #expect(changed.flash == response.flash)
        #expect(changed.attribute(Mailer.self)?.name == "m")
    }
}

@Suite("http.withHeader")
struct WithHeaderContract {
    @Test("replaces the existing values of that header")
    func replacesTheExistingValuesOfThatHeader() async throws {
        var headers = HTTPFields()
        headers.append(HTTPField(name: .cacheControl, value: "a"))
        headers.append(HTTPField(name: .cacheControl, value: "b"))
        let response = Response(status: .ok, headers: headers, body: []).withHeader("cache-control", "c")
        #expect(response.headers[values: .cacheControl] == ["c"])
    }
}

@Suite("http.withBody")
struct WithBodyContract {
    @Test("sets the body and Content-Type")
    func setsTheBodyAndContentType() async throws {
        let response = Response.text("hi").withBody([9], contentType: "image/png")
        #expect(response.body == [9])
        #expect(response.headers[values: .contentType] == ["image/png"])
    }
}

@Suite("http.withCookie")
struct WithCookieContract {
    @Test("replaces a queued cookie with the same name")
    func replacesAQueuedCookieWithTheSameName() async throws {
        let response = Response.noContent()
            .withCookie(Cookie(name: "a", value: "1"))
            .withCookie(Cookie(name: "a", value: "2"))
        #expect(response.cookies == [Cookie(name: "a", value: "2")])
    }
}

@Suite("http.with")
struct WithContract {
    @Test("adds key to flash; the web middleware puts it in the session")
    func addsKeyToFlashTheWebMiddlewarePutsItInTheSession() async throws {
        let response = Response.redirect(to: "/").with("notice", "Saved").with("count", 2)
        #expect(response.flash == ["notice": "Saved", "count": 2])
    }
}

@Suite("http.responseCookies")
struct ResponseCookiesContract {
    @Test("returns them in the order they were queued")
    func returnsThemInTheOrderTheyWereQueued() async throws {
        let response = Response.noContent()
            .withCookie(Cookie(name: "b", value: "1"))
            .withCookie(Cookie(name: "a", value: "2"))
            .withCookie(Cookie(name: "c", value: "3"))
        #expect(response.cookies.map(\.name) == ["b", "a", "c"])
    }
}

@Suite("http.flash")
struct FlashContract {
    @Test("is empty unless with(_:_:) was used")
    func isEmptyUnlessWithWasUsed() async throws {
        #expect(Response.text("x").flash.isEmpty)
        #expect(Response.text("x").with("a", 1).flash == ["a": 1])
    }
}

@Suite("http.withAttribute")
struct WithAttributeContract {
    @Test("replaces an earlier value of the same type")
    func replacesAnEarlierValueOfTheSameType() async throws {
        let response = Response.noContent()
            .withAttribute(Mailer(name: "a"))
            .withAttribute(Mailer(name: "b"))
        #expect(response.attribute(Mailer.self)?.name == "b")
    }
}

@Suite("http.responseAttribute")
struct ResponseAttributeContract {
    @Test("returns nil when none is attached")
    func returnsNilWhenNoneIsAttached() async throws {
        let response = Response.noContent().withAttribute(Mailer(name: "a"))
        #expect(response.attribute(Logger.self) == nil)
        #expect(Response.noContent().attribute(Mailer.self) == nil)
    }
}

@Suite("http.withoutAttribute")
struct WithoutAttributeContract {
    @Test("attribute(T.self) is nil on the copy")
    func attributeTSelfIsNilOnTheCopy() async throws {
        let response = Response.noContent().withAttribute(Mailer(name: "a")).withAttribute(Logger())
        let copy = response.withoutAttribute(Mailer.self)
        #expect(copy.attribute(Mailer.self) == nil)
        #expect(copy.attribute(Logger.self) != nil)
        #expect(response.attribute(Mailer.self) != nil)
    }
}

@Suite("http.cookieHeader")
struct CookieHeaderContract {
    @Test("writes name=value with Path, Domain, Expires, Max-Age, Secure, HttpOnly and SameSite when set")
    func writesNameValueWithPathDomainExpiresMaxAgeSecureHttponlyAndS() async throws {
        let full = Cookie(
            name: "id", value: "abc", expires: Date(timeIntervalSince1970: 784_111_777), maxAge: 3600,
            path: "/app", domain: "example.com", secure: true, httpOnly: true, sameSite: .strict
        )
        #expect(full.headerValue == "id=abc; Path=/app; Domain=example.com; Expires=Sun, 06 Nov 1994 08:49:37 GMT; Max-Age=3600; Secure; HttpOnly; SameSite=Strict")
        let plain = Cookie(name: "id", value: "abc", httpOnly: false, sameSite: nil)
        #expect(plain.headerValue == "id=abc; Path=/")
    }

    @Test("percent-encodes the value")
    func percentEncodesTheValue() async throws {
        let cookie = Cookie(name: "msg", value: "a b;c,\"%é", httpOnly: false, sameSite: nil)
        #expect(cookie.headerValue == "msg=a%20b%3Bc%2C%22%25%C3%A9; Path=/")
        let parsed = makeRequest(headers: [.cookie: "msg=a%20b%3Bc%2C%22%25%C3%A9"])
        #expect(parsed.cookie("msg") == "a b;c,\"%é")
    }
}

@Suite("http.forgetCookie")
struct ForgetCookieContract {
    @Test("has an empty value and an expiry date in the past")
    func hasAnEmptyValueAndAnExpiryDateInThePast() async throws {
        let cookie = Cookie.forget("session")
        #expect(cookie.name == "session")
        #expect(cookie.value == "")
        let expires = try #require(cookie.expires)
        #expect(expires < Date())
        #expect(cookie.headerValue.contains("Expires=Thu, 01 Jan 1970 00:00:00 GMT"))
    }
}

@Suite("http.abort")
struct AbortContract {
    @Test("throws HTTPError with the status and an empty message")
    func throwsHttperrorWithTheStatusAndAnEmptyMessage() async throws {
        #expect(throws: HTTPError(status: .notFound)) { try abort(.notFound) }
        #expect(HTTPError(status: .notFound).message == "")
    }
}

@Suite("http.abortWithMessage")
struct AbortWithMessageContract {
    @Test("throws HTTPError with the status and message")
    func throwsHttperrorWithTheStatusAndMessage() async throws {
        #expect(throws: HTTPError(status: .forbidden, message: "No access")) { try abort(.forbidden, "No access") }
    }
}
