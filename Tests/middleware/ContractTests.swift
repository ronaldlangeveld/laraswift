// Contract tests for middleware.

import LaraswiftConfig
import LaraswiftHttp
import Foundation
import Testing
@testable import LaraswiftMiddleware

// MARK: - Helpers

/// Records the request that reaches `next`.
final class Recorder: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Request?

    var request: Request? { lock.withLock { stored } }
    var called: Bool { request != nil }

    func next(_ response: Response = .text("ok")) -> Next {
        { [self] request in
            lock.withLock { stored = request }
            return response
        }
    }
}

func makeRequest(
    _ method: HTTPRequest.Method = .get,
    _ uri: String = "/",
    headers: [String: String] = [:],
    body: String = "",
    remoteAddress: String? = nil
) -> Request {
    var fields = HTTPFields()
    for (name, value) in headers.sorted(by: { $0.key < $1.key }) {
        fields.append(HTTPField(name: HTTPField.Name(name)!, value: value))
    }
    var request = Request(method: method, uri: uri, headers: fields, body: Array(body.utf8), services: Services())
    request.remoteAddress = remoteAddress
    return request
}

func header(_ response: Response, _ name: String) -> String? {
    response.headers[HTTPField.Name(name)!]
}

func jsonRequest(_ json: String) -> Request {
    makeRequest(.post, "/", headers: ["Content-Type": "application/json"], body: json)
}

// MARK: - SecurityHeaders

@Suite("middleware.makeSecurityHeaders")
struct MakeSecurityHeadersContract {
    @Test("has no settings")
    func hasNoSettings() async throws {
        let recorder = Recorder()
        let response = try await SecurityHeaders().handle(makeRequest(), next: recorder.next())
        #expect(recorder.called)
        #expect(header(response, "X-Frame-Options") == "SAMEORIGIN")
    }
}

@Suite("middleware.securityHeaders")
struct SecurityHeadersContract {
    @Test("adds X-Content-Type-Options: nosniff, X-Frame-Options: SAMEORIGIN and Referrer-Policy: strict-origin-when-cross-origin")
    func addsXContentTypeOptionsNosniffXFrameOptionsSameoriginAndRefe() async throws {
        let response = try await SecurityHeaders().handle(makeRequest(), next: Recorder().next())
        #expect(header(response, "X-Content-Type-Options") == "nosniff")
        #expect(header(response, "X-Frame-Options") == "SAMEORIGIN")
        #expect(header(response, "Referrer-Policy") == "strict-origin-when-cross-origin")
        #expect(String(decoding: response.body, as: UTF8.self) == "ok")
    }

    @Test("keeps a header that the handler already set")
    func keepsAHeaderThatTheHandlerAlreadySet() async throws {
        let handlerResponse = Response.text("ok").withHeader("X-Frame-Options", "DENY")
        let response = try await SecurityHeaders().handle(makeRequest(), next: Recorder().next(handlerResponse))
        #expect(header(response, "X-Frame-Options") == "DENY")
        #expect(header(response, "X-Content-Type-Options") == "nosniff")
    }
}

// MARK: - TrustProxies

@Suite("middleware.makeTrustProxies")
struct MakeTrustProxiesContract {
    @Test("trusts no proxy with an empty list")
    func trustsNoProxyWithAnEmptyList() async throws {
        let recorder = Recorder()
        let request = makeRequest(headers: [
            "Host": "app.test",
            "X-Forwarded-Proto": "https",
            "X-Forwarded-Host": "example.com",
            "X-Forwarded-For": "203.0.113.7",
        ], remoteAddress: "10.0.0.1")
        _ = try await TrustProxies(proxies: []).handle(request, next: recorder.next())
        let seen = try #require(recorder.request)
        #expect(seen.remoteAddress == "10.0.0.1")
        #expect(seen.scheme == request.scheme)
        #expect(seen.host == request.host)
    }
}

@Suite("middleware.trustProxies")
struct TrustProxiesContract {
    func forwarded(from address: String, port: String? = nil) -> Request {
        var headers = [
            "Host": "app.test",
            "X-Forwarded-Proto": "https",
            "X-Forwarded-Host": "example.com",
            "X-Forwarded-For": "203.0.113.7, 10.0.0.2",
        ]
        headers["X-Forwarded-Port"] = port
        return makeRequest(headers: headers, remoteAddress: address)
    }

    @Test(
        "sets scheme, host and remoteAddress from X-Forwarded-Proto, X-Forwarded-Host and the first X-Forwarded-For address when remoteAddress is trusted",
        arguments: [
            (["10.0.0.1"], "10.0.0.1"),
            (["10.0.0.0/8"], "10.20.30.40"),
            (["192.168.1.0/24", "172.16.0.0/12"], "172.20.1.1"),
            (["*"], "198.51.100.1"),
            (["::1"], "::1"),
            (["2001:db8::/32"], "2001:db8:1::5"),
            (["fd00::/8"], "[fd12:3456::1]"),
        ]
    )
    func setsSchemeHostAndRemoteaddressFromXForwardedProtoXForwardedH(proxies: [String], address: String) async throws {
        let recorder = Recorder()
        _ = try await TrustProxies(proxies: proxies).handle(forwarded(from: address), next: recorder.next())
        let seen = try #require(recorder.request)
        #expect(seen.scheme == "https")
        #expect(seen.host == "example.com")
        #expect(seen.remoteAddress == "203.0.113.7")
    }

    @Test("adds a X-Forwarded-Port that is not the default port to the host")
    func addsNonDefaultPort() async throws {
        let recorder = Recorder()
        let proxies = TrustProxies(proxies: ["10.0.0.1"])
        _ = try await proxies.handle(forwarded(from: "10.0.0.1", port: "8443"), next: recorder.next())
        #expect(recorder.request?.host == "example.com:8443")
        _ = try await proxies.handle(forwarded(from: "10.0.0.1", port: "443"), next: recorder.next())
        #expect(recorder.request?.host == "example.com")
    }

    @Test(
        "ignores the X-Forwarded-* headers from other addresses",
        arguments: [
            (["10.0.0.1"], "10.0.0.2"),
            (["10.0.0.0/24"], "10.0.1.1"),
            (["2001:db8::/32"], "2001:db9::1"),
            (["10.0.0.0/8"], "::1"),
            (["not-an-ip"], "10.0.0.1"),
        ]
    )
    func ignoresTheXForwardedHeadersFromOtherAddresses(proxies: [String], address: String) async throws {
        let recorder = Recorder()
        let request = forwarded(from: address)
        _ = try await TrustProxies(proxies: proxies).handle(request, next: recorder.next())
        let seen = try #require(recorder.request)
        #expect(seen.remoteAddress == address)
        #expect(seen.scheme == request.scheme)
        #expect(seen.host == request.host)
    }
}

// MARK: - TrustHosts

@Suite("middleware.makeTrustHosts")
struct MakeTrustHostsContract {
    @Test("allows all hosts with an empty list")
    func allowsAllHostsWithAnEmptyList() async throws {
        let recorder = Recorder()
        _ = try await TrustHosts(hosts: []).handle(makeRequest(headers: ["Host": "anything.test:1234"]), next: recorder.next())
        #expect(recorder.called)
    }
}

@Suite("middleware.trustHosts")
struct TrustHostsContract {
    // "*.example.com" matches example.com itself and every subdomain, as Laravel's
    // allSubdomainsOfApplicationUrl() pattern does.
    @Test(
        "calls next when the host without its port matches",
        arguments: ["example.com", "EXAMPLE.com:8080", "api.example.com", "a.b.example.com:443", "localhost:8000"]
    )
    func callsNextWhenTheHostWithoutItsPortMatches(host: String) async throws {
        let recorder = Recorder()
        let middleware = TrustHosts(hosts: ["*.example.com", "localhost"])
        _ = try await middleware.handle(makeRequest(headers: ["Host": host]), next: recorder.next())
        #expect(recorder.called)
    }

    @Test(
        "throws HTTPError 400 \"Invalid host.\" otherwise",
        arguments: ["evil.com", "example.com.evil.com", "notexample.com", "localhost.evil:8000"]
    )
    func throwsHttperror400InvalidHostOtherwise(host: String) async throws {
        let recorder = Recorder()
        let middleware = TrustHosts(hosts: ["*.example.com", "localhost"])
        await #expect(throws: HTTPError(status: .badRequest, message: "Invalid host.")) {
            _ = try await middleware.handle(makeRequest(headers: ["Host": host]), next: recorder.next())
        }
        #expect(!recorder.called)
    }
}

// MARK: - HandleCors

@Suite("middleware.makeHandleCors")
struct MakeHandleCorsContract {
    @Test("applies only to paths that match config.paths (\"api/*\")")
    func appliesOnlyToPathsThatMatchConfigPathsApi() async throws {
        let cors = HandleCors(config: CorsConfig())
        let origin = ["Origin": "https://app.test"]
        let api = try await cors.handle(makeRequest(.get, "/api/users/1?x=1", headers: origin), next: Recorder().next())
        #expect(header(api, "Access-Control-Allow-Origin") == "*")
        let web = try await cors.handle(makeRequest(.get, "/users", headers: origin), next: Recorder().next())
        #expect(header(web, "Access-Control-Allow-Origin") == nil)
        let apiRoot = try await cors.handle(makeRequest(.get, "/apix", headers: origin), next: Recorder().next())
        #expect(header(apiRoot, "Access-Control-Allow-Origin") == nil)
    }
}

@Suite("middleware.handleCors")
struct HandleCorsContract {
    func preflight(_ extra: [String: String] = [:]) -> Request {
        var headers = ["Origin": "https://app.test", "Access-Control-Request-Method": "PUT"]
        headers.merge(extra) { $1 }
        return makeRequest(.options, "/api/posts", headers: headers)
    }

    @Test("answers an OPTIONS request with Origin and Access-Control-Request-Method on a matching path with 204 and the allow headers, without calling next")
    func answersAnOptionsRequestWithOriginAndAccessControlRequestMeth() async throws {
        let recorder = Recorder()
        let wildcard = HandleCors(config: CorsConfig())
        let response = try await wildcard.handle(
            preflight(["Access-Control-Request-Headers": "X-Token, Content-Type"]), next: recorder.next())
        #expect(!recorder.called)
        #expect(response.status == .noContent)
        #expect(header(response, "Access-Control-Allow-Origin") == "*")
        #expect(header(response, "Access-Control-Allow-Methods") == "PUT")
        #expect(header(response, "Access-Control-Allow-Headers") == "X-Token, Content-Type")
        #expect(header(response, "Access-Control-Max-Age") == nil)
        #expect(header(response, "Access-Control-Allow-Credentials") == nil)

        let strict = HandleCors(config: CorsConfig(
            allowedOrigins: ["https://app.test"],
            allowedMethods: ["get", "post"],
            allowedHeaders: ["Content-Type"],
            maxAge: 600,
            supportsCredentials: true
        ))
        let listed = try await strict.handle(preflight(), next: recorder.next())
        #expect(!recorder.called)
        #expect(listed.status == .noContent)
        #expect(header(listed, "Access-Control-Allow-Origin") == "https://app.test")
        #expect(header(listed, "Vary") == "Origin")
        #expect(header(listed, "Access-Control-Allow-Credentials") == "true")
        #expect(header(listed, "Access-Control-Allow-Methods") == "GET, POST")
        #expect(header(listed, "Access-Control-Allow-Headers") == "Content-Type")
        #expect(header(listed, "Access-Control-Max-Age") == "600")

        let denied = try await strict.handle(preflight(["Origin": "https://evil.test"]), next: recorder.next())
        #expect(!recorder.called)
        #expect(denied.status == .noContent)
        #expect(header(denied, "Access-Control-Allow-Origin") == nil)
    }

    @Test("adds Access-Control-Allow-Origin (and Allow-Credentials when supportsCredentials) to responses for an allowed Origin")
    func addsAccessControlAllowOriginAndAllowCredentialsWhenSupportsc() async throws {
        let request = makeRequest(.post, "/api/posts", headers: ["Origin": "https://app.test"])

        let open = try await HandleCors(config: CorsConfig(exposedHeaders: ["X-Total"]))
            .handle(request, next: Recorder().next())
        #expect(header(open, "Access-Control-Allow-Origin") == "*")
        #expect(header(open, "Access-Control-Allow-Credentials") == nil)
        #expect(header(open, "Access-Control-Expose-Headers") == "X-Total")
        #expect(String(decoding: open.body, as: UTF8.self) == "ok")

        let recorder = Recorder()
        let credentials = try await HandleCors(config: CorsConfig(supportsCredentials: true))
            .handle(request, next: recorder.next(Response.text("ok").withHeader("Vary", "Accept")))
        #expect(recorder.called)
        #expect(header(credentials, "Access-Control-Allow-Origin") == "https://app.test")
        #expect(header(credentials, "Access-Control-Allow-Credentials") == "true")
        #expect(header(credentials, "Vary") == "Accept, Origin")

        let denied = try await HandleCors(config: CorsConfig(allowedOrigins: ["https://other.test"]))
            .handle(request, next: Recorder().next())
        #expect(header(denied, "Access-Control-Allow-Origin") == nil)
    }

    @Test("leaves requests to other paths and requests without Origin unchanged")
    func leavesRequestsToOtherPathsAndRequestsWithoutOriginUnchanged() async throws {
        let cors = HandleCors(config: CorsConfig())
        let original = Response.text("ok").withHeader("X-Test", "1")

        let recorder = Recorder()
        let noOrigin = try await cors.handle(makeRequest(.get, "/api/posts"), next: recorder.next(original))
        #expect(recorder.called)
        #expect(noOrigin.headers == original.headers)

        let otherPath = Recorder()
        let preflightElsewhere = makeRequest(.options, "/web", headers: [
            "Origin": "https://app.test", "Access-Control-Request-Method": "PUT",
        ])
        let response = try await cors.handle(preflightElsewhere, next: otherPath.next(original))
        #expect(otherPath.called)
        #expect(response.headers == original.headers)
        #expect(response.status == original.status)
    }
}

// MARK: - SpoofMethod

@Suite("middleware.makeSpoofMethod")
struct MakeSpoofMethodContract {
    @Test("has no settings")
    func hasNoSettings() async throws {
        let recorder = Recorder()
        _ = try await SpoofMethod().handle(makeRequest(.get), next: recorder.next())
        #expect(recorder.request?.method == .get)
    }
}

@Suite("middleware.spoofMethod")
struct SpoofMethodContract {
    func form(_ body: String, method: HTTPRequest.Method = .post, headers: [String: String] = [:]) -> Request {
        var headers = headers
        headers["Content-Type"] = "application/x-www-form-urlencoded"
        return makeRequest(method, "/posts/1", headers: headers, body: body)
    }

    func methodSeen(_ request: Request) async throws -> HTTPRequest.Method? {
        let recorder = Recorder()
        _ = try await SpoofMethod().handle(request, next: recorder.next())
        return recorder.request?.method
    }

    @Test("changes a POST to the PUT, PATCH or DELETE in the _method input or the X-HTTP-Method-Override header")
    func changesAPostToThePutPatchOrDeleteInTheMethodInputOrTheXHttpM() async throws {
        #expect(try await methodSeen(form("_method=PUT&title=x")) == .put)
        #expect(try await methodSeen(form("_method=patch")) == .patch)
        #expect(try await methodSeen(form("_method=Delete")) == .delete)
        #expect(try await methodSeen(jsonRequest(#"{"_method":"PUT"}"#)) == .put)
        #expect(try await methodSeen(makeRequest(.post, "/posts/1?_method=DELETE")) == .delete)
        #expect(try await methodSeen(form("", headers: ["X-HTTP-Method-Override": "PATCH"])) == .patch)
        #expect(try await methodSeen(form("", headers: ["X-HTTP-Method-Override": "delete"])) == .delete)
    }

    @Test("ignores other values and requests that are not POST")
    func ignoresOtherValuesAndRequestsThatAreNotPost() async throws {
        #expect(try await methodSeen(form("_method=GET")) == .post)
        #expect(try await methodSeen(form("_method=OPTIONS")) == .post)
        #expect(try await methodSeen(form("_method=")) == .post)
        #expect(try await methodSeen(form("")) == .post)
        #expect(try await methodSeen(jsonRequest(#"{"_method":["PUT"]}"#)) == .post)
        #expect(try await methodSeen(form("", headers: ["X-HTTP-Method-Override": "CONNECT"])) == .post)
        #expect(try await methodSeen(form("_method=DELETE", method: .put)) == .put)
        #expect(try await methodSeen(makeRequest(.get, "/posts/1?_method=DELETE")) == .get)
    }
}

// MARK: - TrimStrings

@Suite("middleware.makeTrimStrings")
struct MakeTrimStringsContract {
    @Test("the kernel passes password, password_confirmation and current_password, as Laravel does")
    func theKernelPassesPasswordPasswordConfirmationAndCurrentPasswor() async throws {
        let recorder = Recorder()
        let middleware = TrimStrings(except: ["password", "password_confirmation", "current_password"])
        let request = jsonRequest(#"""
            {"name":"  Ann  ","password":" secret ","password_confirmation":" secret ","current_password":"  old "}
            """#)
        _ = try await middleware.handle(request, next: recorder.next())
        let input = try #require(recorder.request?.input)
        #expect(input == [
            "name": "Ann",
            "password": " secret ",
            "password_confirmation": " secret ",
            "current_password": "  old ",
        ])
    }
}

@Suite("middleware.trimStrings")
struct TrimStringsContract {
    @Test("trims white space at both ends of each string value, also in nested arrays and objects")
    func trimsWhiteSpaceAtBothEndsOfEachStringValueAlsoInNestedArrays() async throws {
        let recorder = Recorder()
        let request = jsonRequest(#"""
            {"name":" Ann \n","tags":[" a ","\tb",3],"user":{"city":"  Oslo  ","age":30,"ok":true,"none":null},"blank":"   "}
            """#)
        _ = try await TrimStrings(except: []).handle(request, next: recorder.next())
        #expect(recorder.request?.input == [
            "name": "Ann",
            "tags": ["a", "b", 3],
            "user": ["city": "Oslo", "age": 30, "ok": true, "none": nil],
            "blank": "",
        ])
    }

    @Test("does not change the fields in except")
    func doesNotChangeTheFieldsInExcept() async throws {
        let recorder = Recorder()
        let request = jsonRequest(#"""
            {"password":" p ","user":{"password":" q ","name":" Bo "},"other":{"password":" r "}}
            """#)
        _ = try await TrimStrings(except: ["password", "user.password"]).handle(request, next: recorder.next())
        // A top-level name protects only the top-level field; a dot path protects a nested field.
        #expect(recorder.request?.input == [
            "password": " p ",
            "user": ["password": " q ", "name": "Bo"],
            "other": ["password": "r"],
        ])
    }
}

// MARK: - ConvertEmptyStringsToNull

@Suite("middleware.makeConvertEmptyStringsToNull")
struct MakeConvertEmptyStringsToNullContract {
    @Test("has no settings")
    func hasNoSettings() async throws {
        let recorder = Recorder()
        _ = try await ConvertEmptyStringsToNull().handle(jsonRequest(#"{"a":""}"#), next: recorder.next())
        #expect(recorder.request?.input == ["a": nil])
    }
}

@Suite("middleware.convertEmptyStrings")
struct ConvertEmptyStringsContract {
    @Test("changes each empty string value in the input to null, also in nested arrays and objects")
    func changesEachEmptyStringValueInTheInputToNullAlsoInNestedArray() async throws {
        let recorder = Recorder()
        let request = jsonRequest(#"""
            {"name":"","keep":" ","list":["","x"],"user":{"city":"","zip":"123","n":0,"b":false}}
            """#)
        _ = try await ConvertEmptyStringsToNull().handle(request, next: recorder.next())
        #expect(recorder.request?.input == [
            "name": nil,
            "keep": " ",
            "list": [nil, "x"],
            "user": ["city": nil, "zip": "123", "n": 0, "b": false],
        ])
    }
}
