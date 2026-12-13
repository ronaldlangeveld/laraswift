// Contract tests for views.

import Foundation
import LaraswiftHttp
import LaraswiftSession
import Testing
@testable import LaraswiftViews

private func makeRequest() -> Request {
    Request(method: .get, uri: "/", headers: [:], body: [], services: Services())
}

/// Ends the request and starts the next one with the stored record.
private func nextRequest(_ session: Session) -> Session {
    Session(record: session.record(expiresAt: Date().addingTimeInterval(3600)))
}

/// Renders the view name and the sorted context data as JSON.
private struct EchoEngine: ViewEngine {
    func render(_ name: String, context: ViewContext) async throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let json = String(decoding: try encoder.encode(context.data), as: UTF8.self)
        return "\(name):\(json)"
    }
}

private struct MissingEngine: ViewEngine {
    func render(_ name: String, context: ViewContext) async throws -> String {
        throw ViewNotFoundError(name: name)
    }
}

private struct User: Encodable {
    var name: String
    var age: Int
}

private func text(_ response: Response) -> String {
    String(decoding: response.body, as: UTF8.self)
}

private func call(_ name: String, _ arguments: [JSONValue], _ context: ViewContext) throws -> ViewOutput {
    let helper = try #require(standardViewHelpers()[name])
    return try helper(arguments, context)
}

@Suite("views.view")
struct ViewContract {
    @Test("attaches ViewPayload(name, data as an object) and has status 200")
    func attachesViewpayloadNameDataAsAnObjectAndHasStatus200() async throws {
        let response = try Response.view("users.show", User(name: "Taylor", age: 30))
        #expect(response.status == .ok)
        #expect(response.viewPayload == ViewPayload(name: "users.show", data: ["name": "Taylor", "age": 30]))
    }

    @Test("throws when data does not encode to a JSON object")
    func throwsWhenDataDoesNotEncodeToAJsonObject() async throws {
        #expect(throws: (any Error).self) { try Response.view("home", [1, 2, 3]) }
        #expect(throws: (any Error).self) { try Response.view("home", "text") }
    }
}

@Suite("views.viewNamed")
struct ViewNamedContract {
    @Test("attaches ViewPayload(name, [:])")
    func attachesViewpayloadName() async throws {
        let response = Response.view("welcome")
        #expect(response.viewPayload == ViewPayload(name: "welcome", data: [:]))
        #expect(response.status == .ok)
    }
}

@Suite("views.viewPayload")
struct ViewPayloadContract {
    @Test("returns nil for a response without a view")
    func returnsNilForAResponseWithoutAView() async throws {
        #expect(Response.text("hi").viewPayload == nil)
    }
}

@Suite("views.share")
struct ShareContract {
    @Test("sharedViewData contains key after the call")
    func sharedviewdataContainsKeyAfterTheCall() async throws {
        var request = makeRequest()
        request.share("user", ["name": "Taylor"])
        request.share("count", 2)
        #expect(request.sharedViewData == ["user": ["name": "Taylor"], "count": 2])
    }
}

@Suite("views.sharedViewData")
struct SharedViewDataContract {
    @Test("is empty until share is called")
    func isEmptyUntilShareIsCalled() async throws {
        #expect(makeRequest().sharedViewData.isEmpty)
    }
}

@Suite("views.makeViewContext")
struct MakeViewContextContract {
    @Test("merges the shared data of the request under data (data wins)")
    func mergesTheSharedDataOfTheRequestUnderDataDataWins() async throws {
        var request = makeRequest()
        request.share("title", "Shared")
        request.share("app", "Laraswift")
        let context = makeViewContext(for: request, data: ["title": "Mine"])
        #expect(context.data == ["title": "Mine", "app": "Laraswift"])
    }

    @Test("sets csrfToken, the default error bag, the old input and the session data when the request has a session")
    func setsCsrftokenTheDefaultErrorBagTheOldInputAndTheSessionData() async throws {
        let previous = Session(record: nil)
        previous.flashInput(["email": "a@b.c"])
        previous.flashErrors(["email": ["Required"]], bag: "default")
        previous.flashErrors(["name": ["Other"]], bag: "login")
        previous.flash("status", "Saved")
        let session = nextRequest(previous)
        var request = makeRequest()
        request.setAttribute(session)

        let context = makeViewContext(for: request, data: [:])
        #expect(context.csrfToken == session.token)
        #expect(context.errors == ["email": ["Required"]])
        #expect(context.old == ["email": "a@b.c"])
        #expect(context.session == ["status": "Saved"])
    }

    @Test("leaves those parts empty when the request has no session")
    func leavesThosePartsEmptyWhenTheRequestHasNoSession() async throws {
        let context = makeViewContext(for: makeRequest(), data: ["a": 1])
        #expect(context == ViewContext(data: ["a": 1]))
    }
}

@Suite("views.makeRenderer")
struct MakeRendererContract {
    @Test("uses shared under the request data")
    func usesSharedUnderTheRequestData() async throws {
        let renderer = ViewRenderer(engine: EchoEngine(), shared: ["app": "App", "title": "App", "x": "App"])
        var request = makeRequest()
        request.share("title", "Request")
        request.share("x", "Request")
        let response = try await renderer.handle(request) { _ in
            Response.view("page").withAttribute(ViewPayload(name: "page", data: ["x": "View"]))
        }
        #expect(text(response) == #"page:{"app":"App","title":"Request","x":"View"}"#)
    }
}

@Suite("views.render")
struct RenderContract {
    @Test("replaces the body of a response with a view payload by the rendered HTML with Content-Type text/html; charset=utf-8, keeps status, headers and cookies, and keeps the payload attached for tests")
    func replacesTheBodyOfAResponseWithAViewPayloadByTheRenderedHtmlW() async throws {
        let renderer = ViewRenderer(engine: EchoEngine(), shared: [:])
        let cookie = Cookie(name: "c", value: "v")
        let response = try await renderer.handle(makeRequest()) { _ in
            try Response.view("home", ["a": 1])
                .withStatus(.created)
                .withHeader("X-Test", "yes")
                .withCookie(cookie)
        }
        #expect(text(response) == #"home:{"a":1}"#)
        #expect(response.headers[.contentType] == "text/html; charset=utf-8")
        #expect(response.status == .created)
        #expect(response.headers[HTTPField.Name("X-Test")!] == "yes")
        #expect(response.cookies == [cookie])
        #expect(response.viewPayload == ViewPayload(name: "home", data: ["a": 1]))
    }

    @Test("returns other responses unchanged")
    func returnsOtherResponsesUnchanged() async throws {
        let renderer = ViewRenderer(engine: EchoEngine(), shared: [:])
        let response = try await renderer.handle(makeRequest()) { _ in Response.text("plain") }
        #expect(text(response) == "plain")
        #expect(response.headers[.contentType] == Response.text("plain").headers[.contentType])
    }

    @Test("passes ViewNotFoundError from the engine to the caller")
    func passesViewnotfounderrorFromTheEngineToTheCaller() async throws {
        let renderer = ViewRenderer(engine: MissingEngine(), shared: [:])
        await #expect(throws: ViewNotFoundError(name: "missing")) {
            _ = try await renderer.handle(makeRequest()) { _ in Response.view("missing") }
        }
    }
}

@Suite("views.standardViewHelpers")
struct StandardViewHelpersContract {
    @Test("csrfField() returns html <input type=\"hidden\" name=\"_token\" value=\"…\"> and csrfToken() returns the token")
    func csrffieldReturnsHtmlInputTypeHiddenNameTokenValueAndCsrftoke() async throws {
        let context = ViewContext(csrfToken: "abc\"<")
        #expect(try call("csrfField", [], context) == .html(#"<input type="hidden" name="_token" value="abc&quot;&lt;">"#))
        #expect(try call("csrfToken", [], context) == .value("abc\"<"))
    }

    @Test("method(\"PUT\") returns html <input type=\"hidden\" name=\"_method\" value=\"PUT\">")
    func methodPutReturnsHtmlInputTypeHiddenNameMethodValuePut() async throws {
        #expect(try call("method", ["PUT"], ViewContext()) == .html(#"<input type="hidden" name="_method" value="PUT">"#))
        #expect(throws: (any Error).self) { try call("method", [], ViewContext()) }
    }

    @Test("old(\"name\") and old(\"name\", default) return the old input value or the default")
    func oldNameAndOldNameDefaultReturnTheOldInputValueOrTheDefault() async throws {
        let context = ViewContext(old: ["name": "Taylor", "address": ["city": "Oslo"]])
        #expect(try call("old", ["name"], context) == .value("Taylor"))
        #expect(try call("old", ["address.city"], context) == .value("Oslo"))
        #expect(try call("old", ["email"], context) == .value(.null))
        #expect(try call("old", ["email", "x@y.z"], context) == .value("x@y.z"))
        #expect(try call("old", ["name", "x"], ViewContext()) == .value("x"))
    }

    @Test("error(\"email\") returns the first error message or null, and errors(\"email\") returns all messages of the field")
    func errorEmailReturnsTheFirstErrorMessageOrNullAndErrorsEmailRet() async throws {
        let context = ViewContext(errors: ["email": ["Required", "Invalid"]])
        #expect(try call("error", ["email"], context) == .value("Required"))
        #expect(try call("error", ["name"], context) == .value(.null))
        #expect(try call("errors", ["email"], context) == .value(["Required", "Invalid"]))
        #expect(try call("errors", ["name"], context) == .value([]))
    }

    @Test("session(\"status\") returns the session value or null")
    func sessionStatusReturnsTheSessionValueOrNull() async throws {
        let context = ViewContext(session: ["status": "Saved", "user": ["name": "Taylor"]])
        #expect(try call("session", ["status"], context) == .value("Saved"))
        #expect(try call("session", ["user.name"], context) == .value("Taylor"))
        #expect(try call("session", ["missing"], context) == .value(.null))
    }
}
