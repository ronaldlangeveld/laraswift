import LaraswiftClock
import LaraswiftHttp
import LaraswiftKernel
import LaraswiftSession
import LaraswiftViews

/// An app for one test, with an in-process client that keeps cookies.
public final class TestApp: Sendable {
    // stored properties

    /// Boots an app for a test.
    public static func boot(_ options: Options, environment: [String: String], override: @escaping @Sendable (Registrar) throws -> Void) async throws(BootError) -> TestApp {
        fatalError("NOT_IMPLEMENTED: test-harness.bootTestApp")
    }

    /// The booted app.
    public var app: App {
        fatalError("NOT_IMPLEMENTED: test-harness.testApp")
    }

    /// The clock of the app.
    public var clock: TestClock {
        fatalError("NOT_IMPLEMENTED: test-harness.testClock")
    }

    /// Sends a request.
    public func send(_ method: HTTPRequest.Method, _ uri: String, headers: HTTPFields, body: [UInt8]) async -> TestResponse {
        fatalError("NOT_IMPLEMENTED: test-harness.send")
    }

    /// Sends a GET request.
    public func get(_ uri: String) async -> TestResponse {
        fatalError("NOT_IMPLEMENTED: test-harness.testGet")
    }

    /// Sends a GET request that expects JSON.
    public func getJSON(_ uri: String) async -> TestResponse {
        fatalError("NOT_IMPLEMENTED: test-harness.getJSON")
    }

    /// Sends a form POST.
    public func post(_ uri: String, form: [String: String]) async -> TestResponse {
        fatalError("NOT_IMPLEMENTED: test-harness.postForm")
    }

    /// Sends a JSON request.
    public func json(_ method: HTTPRequest.Method, _ uri: String, _ body: JSONValue) async -> TestResponse {
        fatalError("NOT_IMPLEMENTED: test-harness.sendJSON")
    }

    /// Follows a redirect.
    public func followRedirect(_ response: TestResponse) async -> TestResponse {
        fatalError("NOT_IMPLEMENTED: test-harness.follow")
    }
}

/// A response with chainable asserts.
public struct TestResponse: Sendable {
    // stored properties

    /// The response.
    public var response: Response {
        fatalError("NOT_IMPLEMENTED: test-harness.testResponse")
    }

    /// The body as UTF-8 text.
    public var text: String {
        fatalError("NOT_IMPLEMENTED: test-harness.responseText")
    }

    /// Asserts the status.
    public func assertStatus(_ status: HTTPResponse.Status) throws(TestFailure) -> TestResponse {
        fatalError("NOT_IMPLEMENTED: test-harness.assertStatus")
    }

    /// Asserts a redirect.
    public func assertRedirect(to location: String) throws(TestFailure) -> TestResponse {
        fatalError("NOT_IMPLEMENTED: test-harness.assertRedirect")
    }

    /// Asserts that the body contains text.
    public func assertSee(_ text: String) throws(TestFailure) -> TestResponse {
        fatalError("NOT_IMPLEMENTED: test-harness.assertSee")
    }

    /// Asserts that the body does not contain text.
    public func assertDontSee(_ text: String) throws(TestFailure) -> TestResponse {
        fatalError("NOT_IMPLEMENTED: test-harness.assertDontSee")
    }

    /// Asserts a JSON value by a dot path.
    public func assertJSON(_ path: String, _ value: JSONValue) throws(TestFailure) -> TestResponse {
        fatalError("NOT_IMPLEMENTED: test-harness.assertJSON")
    }

    /// Asserts validation errors in a 422 JSON body or in the flashed session errors.
    public func assertValidationErrors(_ fields: [String]) throws(TestFailure) -> TestResponse {
        fatalError("NOT_IMPLEMENTED: test-harness.assertValidationErrors")
    }

    /// Asserts the rendered view.
    public func assertViewIs(_ name: String) throws(TestFailure) -> TestResponse {
        fatalError("NOT_IMPLEMENTED: test-harness.assertViewIs")
    }

    /// Asserts a view data value.
    public func assertViewHas(_ key: String, _ value: JSONValue) throws(TestFailure) -> TestResponse {
        fatalError("NOT_IMPLEMENTED: test-harness.assertViewHas")
    }

    /// Asserts a header.
    public func assertHeader(_ name: String, _ value: String) throws(TestFailure) -> TestResponse {
        fatalError("NOT_IMPLEMENTED: test-harness.assertHeader")
    }

    /// Asserts a session value after the request.
    public func assertSessionHas(_ key: String, _ value: JSONValue) throws(TestFailure) -> TestResponse {
        fatalError("NOT_IMPLEMENTED: test-harness.assertSessionHas")
    }
}
