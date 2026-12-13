// Contract tests for urls.

import Foundation
import Testing
import LaraswiftClock
import LaraswiftEncryption
import LaraswiftHttp
import LaraswiftRouting
@testable import LaraswiftUrls

// MARK: - Fixtures

/// Two APP_KEY values. The expected signatures below come from PHP-equivalent
/// hash_hmac('sha256', $url, $appKeyText), made outside this code.
private let keyA = "base64:AQIDBAUGBwgJCgsMDQ4PEBESExQVFhcYGRobHB0eHyA="
private let keyB = "base64:ISIjJCUmJygpKissLS4vMDEyMzQ1Njc4OTo7PD0+P0A="
private let plainSignatureA = "2e776958753ba3569a6cabbfe6f581bf68b5a0683e29fb2825cec5710ddab8b6"
private let plainSignatureB = "c269b4b1bb06f8a191fca23b892a27107f105ea85aad63bc4300c4fc25eb280d"
private let expiringSignatureA = "8e356b2979ee691e06c9705a890864128ea95ca4074e92cb534761af5d8fbd58"

private let ok: Handler = { _ in Response.text("ok") }

private func routes() -> [Route] {
    let router = Router(group: "web", prefix: "")
    router.get("/", ok).name("home")
    router.get("/unsubscribe/{user}", ok).name("unsubscribe")
    router.get("/users/{user}/posts/{post}", ok).name("posts.show")
    router.get("/first", ok).name("dup")
    router.get("/second", ok).name("dup")
    return router.routes
}

private func generator(
    keys: [String] = [keyA],
    base: String = "http://example.com",
    clock: TestClock = TestClock(Date(timeIntervalSince1970: 1_900_000_000))
) throws -> URLGenerator {
    URLGenerator(routes: routes(), baseURL: base, keys: try keys.map { try EncryptionKey.parse($0) }, clock: clock)
}

/// A request for an absolute URL on example.com, with the generator in services.
private func request(_ url: String, _ urls: URLGenerator) throws -> Request {
    let prefix = "http://example.com"
    try #require(url.hasPrefix(prefix))
    var services = Services()
    services.set(urls)
    var request = Request(method: .get, uri: String(url.dropFirst(prefix.count)), headers: [:], body: [], services: services)
    request.host = "example.com"
    request.scheme = "http"
    return request
}

private func query(_ url: String) -> [String: String] {
    var items: [String: String] = [:]
    for item in (URLComponents(string: url)?.queryItems ?? []) {
        items[item.name] = item.value
    }
    return items
}

// MARK: - URLGenerator

@Suite("urls.makeURLGenerator")
struct MakeURLGeneratorContract {
    @Test("signs with the first key and accepts signatures of every key")
    func signsWithTheFirstKeyAndAcceptsSignaturesOfEveryKey() async throws {
        let urls = try generator(keys: [keyB, keyA])
        let signed = try urls.signedRoute("unsubscribe", ["user": "7"])
        #expect(signed == "http://example.com/unsubscribe/7?signature=\(plainSignatureB)")
        // A URL signed with the previous key is still valid.
        let old = "http://example.com/unsubscribe/7?signature=\(plainSignatureA)"
        #expect(urls.hasValidSignature(try request(old, urls)))
        #expect(urls.hasValidSignature(try request(signed, urls)))
        // A key that the generator does not know is not accepted.
        let onlyA = try generator(keys: [keyA])
        #expect(!onlyA.hasValidSignature(try request(signed, onlyA)))
    }
}

@Suite("urls.to")
struct ToContract {
    @Test("joins baseURL and path with one /")
    func joinsBaseurlAndPathWithOne() async throws {
        let urls = try generator(base: "https://example.com/")
        #expect(urls.to("/about") == "https://example.com/about")
        #expect(urls.to("about") == "https://example.com/about")
        #expect(urls.to("//about/team") == "//about/team") // scheme-relative URL
        #expect(urls.to("/") == "https://example.com")
        let plain = try generator(base: "https://example.com")
        #expect(plain.to("about") == "https://example.com/about")
    }

    @Test("returns a path that is already absolute unchanged")
    func returnsAPathThatIsAlreadyAbsoluteUnchanged() async throws {
        let urls = try generator()
        #expect(urls.to("https://other.test/x?y=1") == "https://other.test/x?y=1")
        #expect(urls.to("http://example.com/a") == "http://example.com/a")
        #expect(urls.to("//cdn.test/app.css") == "//cdn.test/app.css")
    }
}

@Suite("urls.route")
struct RouteContract {
    @Test("fails with unknownRoute for an unknown name")
    func failsWithUnknownrouteForAnUnknownName() async throws {
        let urls = try generator()
        #expect(throws: RouteURLError.unknownRoute(name: "nope")) { try urls.route("nope") }
        #expect(try urls.route("home") == "http://example.com")
        // The first route with a name wins.
        #expect(try urls.route("dup") == "http://example.com/first")
    }

    @Test("fails with missingParameter when the route has parameters")
    func failsWithMissingparameterWhenTheRouteHasParameters() async throws {
        let urls = try generator()
        #expect(throws: RouteURLError.missingParameter(route: "unsubscribe", parameter: "user")) {
            try urls.route("unsubscribe")
        }
    }
}

@Suite("urls.routeWithParameters")
struct RouteWithParametersContract {
    @Test("puts the percent-encoded values into the {param} parts")
    func putsThePercentEncodedValuesIntoTheParamParts() async throws {
        let urls = try generator()
        #expect(try urls.route("posts.show", ["user": "a b/c", "post": "é~-._!"]) == "http://example.com/users/a%20b%2Fc/posts/%C3%A9~-._%21")
    }

    @Test("adds the other parameters as a query string sorted by key")
    func addsTheOtherParametersAsAQueryStringSortedByKey() async throws {
        let urls = try generator()
        let url = try urls.route("unsubscribe", ["user": "7", "z": "last", "a": "x&y=z", "m": ""])
        #expect(url == "http://example.com/unsubscribe/7?a=x%26y%3Dz&m=&z=last")
        #expect(try urls.route("home", ["page": "2"]) == "http://example.com?page=2")
    }

    @Test("fails with missingParameter when a path parameter is missing")
    func failsWithMissingparameterWhenAPathParameterIsMissing() async throws {
        let urls = try generator()
        #expect(throws: RouteURLError.missingParameter(route: "posts.show", parameter: "post")) {
            try urls.route("posts.show", ["user": "1", "other": "2"])
        }
    }
}

@Suite("urls.signedRoute")
struct SignedRouteContract {
    @Test("adds signature = HMAC-SHA256 of the URL with its query sorted by key, keyed by the APP_KEY text, as Laravel does")
    func addsSignatureHmacSha256OfTheUrlWithItsQuerySortedByKeyKeyedB() async throws {
        let urls = try generator()
        #expect(try urls.signedRoute("unsubscribe", ["user": "7"]) == "http://example.com/unsubscribe/7?signature=\(plainSignatureA)")
        let withQuery = try urls.signedRoute("unsubscribe", ["user": "7", "list": "news", "expires": "2000000000"])
        #expect(withQuery == "http://example.com/unsubscribe/7?expires=2000000000&list=news&signature=\(expiringSignatureA)")
        #expect(throws: RouteURLError.unknownRoute(name: "nope")) { try urls.signedRoute("nope", [:]) }
    }
}

@Suite("urls.temporarySignedRoute")
struct TemporarySignedRouteContract {
    @Test("adds expires as a Unix timestamp before it signs")
    func addsExpiresAsAUnixTimestampBeforeItSigns() async throws {
        let urls = try generator()
        let url = try urls.temporarySignedRoute("unsubscribe", expiresAt: Date(timeIntervalSince1970: 2_000_000_000.7), ["user": "7", "list": "news"])
        #expect(url == "http://example.com/unsubscribe/7?expires=2000000000&list=news&signature=\(expiringSignatureA)")
        #expect(query(url)["expires"] == "2000000000")
    }
}

@Suite("urls.hasValidSignature")
struct HasValidSignatureContract {
    @Test("returns true for a URL that Laravel or signedRoute signed with one of the keys")
    func returnsTrueForAUrlThatLaravelOrSignedrouteSignedWithOneOfThe() async throws {
        let urls = try generator(keys: [keyA, keyB])
        // Made outside this code, as Laravel does it.
        let laravel = "http://example.com/unsubscribe/7?expires=2000000000&list=news&signature=\(expiringSignatureA)"
        #expect(urls.hasValidSignature(try request(laravel, urls)))
        // The signature can come at any place in the query, and the query in any order.
        let reordered = "http://example.com/unsubscribe/7?signature=\(expiringSignatureA)&list=news&expires=2000000000"
        #expect(urls.hasValidSignature(try request(reordered, urls)))
        let ours = try urls.signedRoute("posts.show", ["user": "a b", "post": "9", "q": "x/y"])
        #expect(urls.hasValidSignature(try request(ours, urls)))
    }

    @Test("returns false when the URL or a parameter changed")
    func returnsFalseWhenTheUrlOrAParameterChanged() async throws {
        let urls = try generator()
        let signed = try urls.signedRoute("unsubscribe", ["user": "7", "list": "news"])
        #expect(urls.hasValidSignature(try request(signed, urls)))
        let changedPath = signed.replacingOccurrences(of: "/7?", with: "/8?")
        #expect(!urls.hasValidSignature(try request(changedPath, urls)))
        let changedValue = signed.replacingOccurrences(of: "list=news", with: "list=all")
        #expect(!urls.hasValidSignature(try request(changedValue, urls)))
        let added = signed + "&admin=1"
        #expect(!urls.hasValidSignature(try request(added, urls)))
        let unsigned = "http://example.com/unsubscribe/7?list=news"
        #expect(!urls.hasValidSignature(try request(unsigned, urls)))
        let badSignature = "http://example.com/unsubscribe/7?signature=\(String(repeating: "0", count: 64))"
        #expect(!urls.hasValidSignature(try request(badSignature, urls)))
    }

    @Test("returns false when expires is before clock.now()")
    func returnsFalseWhenExpiresIsBeforeClockNow() async throws {
        let clock = TestClock(Date(timeIntervalSince1970: 1_000))
        let urls = try generator(clock: clock)
        let url = try urls.temporarySignedRoute("unsubscribe", expiresAt: Date(timeIntervalSince1970: 1_060), ["user": "7"])
        #expect(urls.hasValidSignature(try request(url, urls)))
        clock.travel(to: Date(timeIntervalSince1970: 1_060))
        #expect(urls.hasValidSignature(try request(url, urls)))
        clock.advance(by: 1)
        #expect(!urls.hasValidSignature(try request(url, urls)))
    }
}

// MARK: - Request and middleware

@Suite("urls.requestURLs")
struct RequestURLsContract {
    @Test("returns the URLGenerator in request.services")
    func returnsTheUrlgeneratorInRequestServices() async throws {
        let urls = try generator(base: "http://example.com")
        let request = try request("http://example.com/", urls)
        #expect(request.urls.to("x") == "http://example.com/x")
        #expect(try request.urls.route("unsubscribe", ["user": "3"]) == "http://example.com/unsubscribe/3")
    }
}

@Suite("urls.makeValidateSignature")
struct MakeValidateSignatureContract {
    @Test("uses the URLGenerator in request.services")
    func usesTheUrlgeneratorInRequestServices() async throws {
        let signer = try generator(keys: [keyB])
        let url = try signer.signedRoute("unsubscribe", ["user": "7"])
        let middleware = ValidateSignature()
        // Services hold a generator that knows keyB: valid.
        let response = try await middleware.handle(try request(url, signer)) { _ in Response.text("ok") }
        #expect(response.status == .ok)
        // Services hold a generator that knows only keyA: rejected.
        let other = try generator(keys: [keyA])
        await #expect(throws: HTTPError(status: .forbidden, message: "Invalid signature.")) {
            _ = try await middleware.handle(try request(url, other)) { _ in Response.text("ok") }
        }
    }
}

@Suite("urls.validateSignature")
struct ValidateSignatureContract {
    @Test("calls next for a valid signature")
    func callsNextForAValidSignature() async throws {
        let urls = try generator()
        let url = try urls.temporarySignedRoute("unsubscribe", expiresAt: Date(timeIntervalSince1970: 2_000_000_000), ["user": "7"])
        let response = try await ValidateSignature().handle(try request(url, urls)) { request in
            Response.text("next:\(request.path)")
        }
        #expect(String(decoding: response.body, as: UTF8.self) == "next:/unsubscribe/7")
    }

    @Test("throws HTTPError 403 \"Invalid signature.\" otherwise")
    func throwsHttperror403InvalidSignatureOtherwise() async throws {
        let urls = try generator()
        let expired = try urls.temporarySignedRoute("unsubscribe", expiresAt: Date(timeIntervalSince1970: 1_000), ["user": "7"])
        for url in [expired, "http://example.com/unsubscribe/7", "http://example.com/unsubscribe/7?signature=abc"] {
            await #expect(throws: HTTPError(status: .forbidden, message: "Invalid signature.")) {
                _ = try await ValidateSignature().handle(try request(url, urls)) { _ in
                    Issue.record("next must not run")
                    return Response.text("ok")
                }
            }
        }
    }
}
