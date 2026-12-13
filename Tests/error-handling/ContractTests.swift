// Contract tests for error-handling.

import Foundation
import LaraswiftHttp
import LaraswiftSession
import LaraswiftValidation
import LaraswiftViews
import Logging
import Testing
@testable import LaraswiftErrorHandling

// MARK: - Test helpers

/// One recorded log entry.
struct LogEntry: Sendable {
    let level: Logger.Level
    let message: String
    let metadata: Logger.Metadata
}

/// Keeps the log entries of a test. Test-only type with a lock.
final class LogRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [LogEntry] = []

    func append(_ entry: LogEntry) {
        lock.lock()
        defer { lock.unlock() }
        stored.append(entry)
    }

    var entries: [LogEntry] {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }

    var logger: Logger {
        Logger(label: "test") { _ in RecordingLogHandler(recorder: self) }
    }
}

struct RecordingLogHandler: LogHandler {
    let recorder: LogRecorder
    var metadata: Logger.Metadata = [:]
    var logLevel: Logger.Level = .trace

    subscript(metadataKey key: String) -> Logger.Metadata.Value? {
        get { metadata[key] }
        set { metadata[key] = newValue }
    }

    func log(event: LogEvent) {
        recorder.append(LogEntry(level: event.level, message: event.message.description, metadata: event.metadata ?? [:]))
    }
}

/// A view engine with fixed views. A name that maps to nil throws a render error.
struct StubViews: ViewEngine {
    struct BrokenView: Error {}
    let views: [String: String?]
    let rendered = NameRecorder()

    func render(_ name: String, context: ViewContext) async throws -> String {
        rendered.append(name)
        guard let entry = views[name] else { throw ViewNotFoundError(name: name) }
        guard let template = entry else { throw BrokenView() }
        let status = context.data["status"]?.stringValue ?? ""
        let message = context.data["message"]?.stringValue ?? ""
        return "\(template)|\(status)|\(message)"
    }
}

final class NameRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [String] = []
    func append(_ name: String) {
        lock.lock()
        defer { lock.unlock() }
        stored.append(name)
    }
    var names: [String] {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }
}

struct Boom: Error, CustomStringConvertible {
    var description: String { "boom <secret>" }
}

func makeRequest(
    method: HTTPRequest.Method = .get,
    uri: String = "/users",
    json: Bool = false,
    headers extra: HTTPFields = [:],
    body: String = ""
) -> Request {
    var headers: HTTPFields = extra
    if json { headers[.accept] = "application/json" }
    return Request(method: method, uri: uri, headers: headers, body: Array(body.utf8), services: Services())
}

func makeHandler(
    debug: Bool = false,
    logger: Logger = Logger(label: "test") { _ in SwiftLogNoOpLogHandler() },
    views: (any ViewEngine)? = nil,
    renderers: [ErrorRenderer] = []
) -> HandleErrors {
    HandleErrors(debug: debug, logger: logger, views: views, renderers: renderers)
}

func bodyText(_ response: Response) -> String {
    String(decoding: response.body, as: UTF8.self)
}

func bodyJSON(_ response: Response) throws -> JSONValue {
    try JSONDecoder().decode(JSONValue.self, from: Data(response.body))
}

// MARK: - Contract

@Suite("error-handling.makeHandleErrors")
struct MakeHandleErrorsContract {
    @Test("tries renderers in order before the built-in rules")
    func triesRenderersInOrderBeforeTheBuiltInRules() async throws {
        let calls = NameRecorder()
        let first: ErrorRenderer = { _, _ in calls.append("first"); return nil }
        let second: ErrorRenderer = { error, _ in
            calls.append("second")
            return error is HTTPError ? Response.text("custom").withStatus(.accepted) : nil
        }
        let handler = makeHandler(renderers: [first, second])

        let custom = await handler.render(HTTPError(status: .notFound), request: makeRequest(json: true))
        #expect(calls.names == ["first", "second"])
        #expect(custom.status == .accepted)
        #expect(bodyText(custom) == "custom")

        // No renderer handles a ValidationError: the built-in rule applies.
        let builtIn = await handler.render(ValidationError(errors: ["name": ["Required."]]), request: makeRequest(json: true))
        #expect(builtIn.status.code == 422)
    }
}

@Suite("error-handling.handleErrors")
struct HandleErrorsContract {
    @Test("returns the response of next unchanged when next does not throw")
    func returnsTheResponseOfNextUnchangedWhenNextDoesNotThrow() async throws {
        let recorder = LogRecorder()
        let handler = makeHandler(logger: recorder.logger)
        let original = Response.text("hello").withStatus(.created).withHeader("X-Test", "1")
        let response = try await handler.handle(makeRequest()) { _ in original }
        #expect(response.status == .created)
        #expect(response.headers == original.headers)
        #expect(response.body == original.body)
        #expect(recorder.entries.isEmpty)
    }

    @Test("returns render(error, request) when next throws")
    func returnsRenderErrorRequestWhenNextThrows() async throws {
        let recorder = LogRecorder()
        let handler = makeHandler(logger: recorder.logger)
        let request = makeRequest(json: true)
        let response = try await handler.handle(request) { _ in throw Boom() }
        let expected = await handler.render(Boom(), request: request)
        #expect(response.status == .internalServerError)
        #expect(response.status == expected.status)
        #expect(response.body == expected.body)
        // handle reports the error before it renders it.
        #expect(recorder.entries.count == 1)
    }
}

@Suite("error-handling.renderError")
struct RenderErrorContract {
    @Test("returns the first non-nil result of the custom renderers")
    func returnsTheFirstNonNilResultOfTheCustomRenderers() async throws {
        let calls = NameRecorder()
        let handler = makeHandler(renderers: [
            { _, _ in calls.append("a"); return nil },
            { _, _ in calls.append("b"); return Response.text("b") },
            { _, _ in calls.append("c"); return Response.text("c") },
        ])
        let response = await handler.render(Boom(), request: makeRequest())
        #expect(bodyText(response) == "b")
        #expect(calls.names == ["a", "b"])
    }

    @Test("for ValidationError and a request that expects JSON, returns 422 with {\"message\": first message (and N more errors), \"errors\": {field: [messages]}}")
    func forValidationerrorAndARequestThatExpectsJsonReturns422WithMe() async throws {
        let handler = makeHandler()
        let request = makeRequest(method: .post, json: true)

        let many = ValidationError(errors: [
            "email": ["The email field is required."],
            "name": ["The name field is required.", "The name must be text."],
        ])
        let response = await handler.render(many, request: request)
        #expect(response.status.code == 422)
        let json = try bodyJSON(response)
        #expect(json.at("message")?.stringValue == "The email field is required. (and 2 more errors)")
        #expect(json.at("errors") == [
            "email": ["The email field is required."],
            "name": ["The name field is required.", "The name must be text."],
        ])

        let two = ValidationError(errors: ["name": ["A.", "B."]])
        let twoJSON = try bodyJSON(await handler.render(two, request: request))
        #expect(twoJSON.at("message")?.stringValue == "A. (and 1 more error)")

        let one = ValidationError(errors: ["name": ["A."]])
        let oneJSON = try bodyJSON(await handler.render(one, request: request))
        #expect(oneJSON.at("message")?.stringValue == "A.")

        // Without a session, a non-JSON request also gets the 422 JSON response.
        let fallback = await handler.render(one, request: makeRequest(method: .post))
        #expect(fallback.status.code == 422)
    }

    @Test("for ValidationError on other requests, flashes the errors to the default bag and the input without password fields, and redirects back")
    func forValidationerrorOnOtherRequestsFlashesTheErrorsToTheDefaul() async throws {
        let handler = makeHandler()
        var request = makeRequest(
            method: .post,
            headers: [.contentType: "application/json", HTTPField.Name("Referer")!: "http://localhost/register"],
            body: #"{"name":"Ann","password":"secret","password_confirmation":"secret","current_password":"old"}"#
        )
        let session = Session(record: nil)
        request.setAttribute(session)
        let errors = ["email": ["The email field is required."]]

        let response = await handler.render(ValidationError(errors: errors), request: request)
        let expected = Response.back(from: request)
        #expect(response.status == expected.status)
        #expect(response.headers[.location] == expected.headers[.location])
        #expect(session.errors(bag: "default") == errors)
        #expect(session.old("name") == "Ann")
        #expect(session.old("password") == nil)
        #expect(session.old("password_confirmation") == nil)
        #expect(session.old("current_password") == nil)
    }

    @Test("for HTTPError, uses its status, headers and message (the reason phrase when empty): JSON {\"message\": …} or the view errors.<status>, then errors.4xx or errors.5xx, then a built-in HTML page")
    func forHttperrorUsesItsStatusHeadersAndMessageTheReasonPhraseWhe() async throws {
        let handler = makeHandler()
        let headers: HTTPFields = [.retryAfter: "60"]

        // JSON with the message and the error headers.
        let json = await handler.render(HTTPError(status: .tooManyRequests, message: "Slow down", headers: headers), request: makeRequest(json: true))
        #expect(json.status == .tooManyRequests)
        #expect(json.headers[.retryAfter] == "60")
        #expect(try bodyJSON(json) == ["message": "Slow down"])

        // The reason phrase when the message is empty.
        let empty = await handler.render(HTTPError(status: .notFound), request: makeRequest(json: true))
        #expect(try bodyJSON(empty) == ["message": "Not Found"])

        // The view errors.<status> first.
        let exact = StubViews(views: ["errors.404": "page404", "errors.4xx": "page4xx"])
        let exactResponse = await makeHandler(views: exact).render(HTTPError(status: .notFound, headers: headers), request: makeRequest())
        #expect(exactResponse.status == .notFound)
        #expect(bodyText(exactResponse) == "page404|404|Not Found")
        #expect(exactResponse.headers[.contentType] == "text/html; charset=utf-8")
        #expect(exactResponse.headers[.retryAfter] == "60")

        // Then errors.4xx or errors.5xx.
        let range = StubViews(views: ["errors.4xx": "page4xx", "errors.5xx": "page5xx"])
        let rangeHandler = makeHandler(views: range)
        let four = await rangeHandler.render(HTTPError(status: .forbidden, message: "No"), request: makeRequest())
        #expect(bodyText(four) == "page4xx|403|No")
        let five = await rangeHandler.render(HTTPError(status: .serviceUnavailable), request: makeRequest())
        #expect(bodyText(five) == "page5xx|503|Service Unavailable")
        #expect(range.rendered.names == ["errors.403", "errors.4xx", "errors.503", "errors.5xx"])

        // Then the built-in page (also without an engine), with the message escaped.
        for engine in [StubViews(views: [:]) as (any ViewEngine)?, nil] {
            let page = await makeHandler(views: engine).render(HTTPError(status: .notFound, message: "<b>gone</b>"), request: makeRequest())
            #expect(page.status == .notFound)
            #expect(page.headers[.contentType] == "text/html; charset=utf-8")
            let text = bodyText(page)
            #expect(text.contains("404"))
            #expect(text.contains("&lt;b&gt;gone&lt;/b&gt;"))
            #expect(!text.contains("<b>gone</b>"))
        }
    }

    @Test("for other errors, returns status 500 and shows the error description only when debug is true (\"Server Error\" otherwise)")
    func forOtherErrorsReturnsStatus500AndShowsTheErrorDescriptionOnl() async throws {
        let hidden = await makeHandler(debug: false).render(Boom(), request: makeRequest(json: true))
        #expect(hidden.status == .internalServerError)
        #expect(try bodyJSON(hidden) == ["message": "Server Error"])

        let shown = await makeHandler(debug: true).render(Boom(), request: makeRequest(json: true))
        #expect(shown.status == .internalServerError)
        let json = try bodyJSON(shown)
        #expect(json.at("message")?.stringValue == "boom <secret>")
        #expect(json.at("exception")?.stringValue?.contains("Boom") == true)

        let hiddenHTML = await makeHandler(debug: false).render(Boom(), request: makeRequest())
        #expect(hiddenHTML.status == .internalServerError)
        #expect(bodyText(hiddenHTML).contains("Server Error"))
        #expect(!bodyText(hiddenHTML).contains("boom"))

        let shownHTML = await makeHandler(debug: true).render(Boom(), request: makeRequest())
        #expect(bodyText(shownHTML).contains("boom &lt;secret&gt;"))
    }
}

@Suite("error-handling.reportError")
struct ReportErrorContract {
    @Test("logs errors that are not HTTPError or ValidationError, and HTTPError with a 5xx status, at level error with the method and path")
    func logsErrorsThatAreNotHttperrorOrValidationerrorAndHttperrorWi() async throws {
        let recorder = LogRecorder()
        let handler = makeHandler(logger: recorder.logger)
        handler.report(Boom(), request: makeRequest(method: .post, uri: "/orders?x=1"))
        handler.report(HTTPError(status: .badGateway), request: makeRequest(uri: "/proxy"))

        let entries = recorder.entries
        #expect(entries.count == 2)
        #expect(entries.allSatisfy { $0.level == .error })
        #expect(entries[0].message == "boom <secret>")
        #expect(entries[0].metadata["method"] == "POST")
        #expect(entries[0].metadata["path"] == "/orders")
        #expect(entries[0].metadata["error.type"].map { "\($0)".contains("Boom") } == true)
        #expect(entries[1].metadata["method"] == "GET")
        #expect(entries[1].metadata["path"] == "/proxy")
    }

    @Test("does not log ValidationError and 4xx HTTPError")
    func doesNotLogValidationerrorAnd4xxHttperror() async throws {
        let recorder = LogRecorder()
        let handler = makeHandler(logger: recorder.logger)
        handler.report(ValidationError(errors: ["a": ["b"]]), request: makeRequest())
        handler.report(HTTPError(status: .notFound), request: makeRequest())
        handler.report(HTTPError(status: .unauthorized), request: makeRequest())
        #expect(recorder.entries.isEmpty)
    }
}

@Suite("error-handling invariants")
struct Invariants {
    @Test("render never throws: an error in an error view gives the built-in HTML page.")
    func renderNeverThrowsAnErrorInAnErrorViewGivesTheBuiltInHtmlPage() async throws {
        // errors.500 exists but fails to render.
        let views = StubViews(views: ["errors.500": nil, "errors.5xx": "never"])
        let response = await makeHandler(views: views).render(Boom(), request: makeRequest())
        #expect(response.status == .internalServerError)
        #expect(response.headers[.contentType] == "text/html; charset=utf-8")
        let text = bodyText(response)
        #expect(text.contains("<!DOCTYPE html>"))
        #expect(text.contains("Server Error"))
        #expect(!text.contains("never"))
    }
}
