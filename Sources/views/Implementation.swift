import Foundation
import LaraswiftHttp
import LaraswiftSession

/// Builds the context of a view for a request.
public func makeViewContext(for request: Request, data: [String: JSONValue]) -> ViewContext {
    var context = ViewContext(data: request.sharedViewData.merging(data) { _, view in view })
    // Use the optional attribute: request.session stops the program when there is no session.
    if let session = request.attribute(Session.self) {
        context.csrfToken = session.token
        context.errors = session.errors(bag: "default")
        context.old = session.get("_old_input") ?? .null
        context.session = session.all
    }
    return context
}

/// The built-in helpers.
public func standardViewHelpers() -> [String: ViewHelper] {
    [
        "csrfField": { _, context in
            .html(hiddenInput(name: "_token", value: context.csrfToken ?? ""))
        },
        "csrfToken": { _, context in
            .value(context.csrfToken.map(JSONValue.string) ?? .null)
        },
        "method": { arguments, _ in
            let method = try textArgument(arguments, at: 0, helper: "method")
            return .html(hiddenInput(name: "_method", value: method))
        },
        "old": { arguments, context in
            let key = try textArgument(arguments, at: 0, helper: "old")
            let fallback = arguments.count > 1 ? arguments[1] : .null
            return .value(context.old.at(key) ?? fallback)
        },
        "error": { arguments, context in
            let field = try textArgument(arguments, at: 0, helper: "error")
            return .value(context.errors[field]?.first.map(JSONValue.string) ?? .null)
        },
        "errors": { arguments, context in
            let field = try textArgument(arguments, at: 0, helper: "errors")
            return .value(.array((context.errors[field] ?? []).map(JSONValue.string)))
        },
        "session": { arguments, context in
            let key = try textArgument(arguments, at: 0, helper: "session")
            return .value(context.session[key] ?? JSONValue.object(context.session).at(key) ?? .null)
        },
    ]
}

extension Response {

    /// A response that renders a view with data.
    public static func view<T: Encodable>(_ name: String, _ data: T) throws -> Response {
        let encoded = try JSONEncoder().encode(data)
        let value = try JSONDecoder().decode(JSONValue.self, from: encoded)
        guard case .object(let object) = value else {
            throw ViewDataError(name: name)
        }
        return Response(status: .ok, headers: [:], body: [])
            .withAttribute(ViewPayload(name: name, data: object))
    }

    /// A response that renders a view without data.
    public static func view(_ name: String) -> Response {
        Response(status: .ok, headers: [:], body: [])
            .withAttribute(ViewPayload(name: name, data: [:]))
    }

    /// The view to render.
    public var viewPayload: ViewPayload? {
        attribute(ViewPayload.self)
    }
}

extension Request {

    /// Shares a value with all views of this request.
    public mutating func share(_ key: String, _ value: JSONValue) {
        var shared = attribute(SharedViewData.self) ?? SharedViewData()
        shared.values[key] = value
        setAttribute(shared)
    }

    /// The values shared for this request.
    public var sharedViewData: [String: JSONValue] {
        attribute(SharedViewData.self)?.values ?? [:]
    }
}

/// Middleware that renders the view payload of a response.
public struct ViewRenderer: Middleware, Sendable {
    private let engine: any ViewEngine
    private let shared: [String: JSONValue]

    /// A renderer with app-wide shared data.
    public init(engine: any ViewEngine, shared: [String: JSONValue]) {
        self.engine = engine
        self.shared = shared
    }

    /// Renders the view of the response from next.
    public func handle(_ request: Request, next: Next) async throws -> Response {
        let response = try await next(request)
        guard let payload = response.viewPayload else { return response }
        var context = makeViewContext(for: request, data: payload.data)
        context.data = shared.merging(context.data) { _, request in request }
        let html = try await engine.render(payload.name, context: context)
        return response.withBody(Array(html.utf8), contentType: "text/html; charset=utf-8")
    }
}

// MARK: - Private helpers

/// The values that Request.share stored, kept as a request attribute.
struct SharedViewData: Sendable {
    var values: [String: JSONValue] = [:]
}

/// The data of Response.view does not encode to a JSON object.
struct ViewDataError: Error, CustomStringConvertible {
    var name: String
    var description: String { "The data of view \"\(name)\" must encode to a JSON object." }
}

/// A helper got a missing or wrong argument.
struct ViewHelperArgumentError: Error, CustomStringConvertible {
    var helper: String
    var index: Int
    var description: String { "The view helper \(helper)() needs a text argument at position \(index + 1)." }
}

private func textArgument(_ arguments: [JSONValue], at index: Int, helper: String) throws -> String {
    guard index < arguments.count, let text = arguments[index].stringValue else {
        throw ViewHelperArgumentError(helper: helper, index: index)
    }
    return text
}

private func hiddenInput(name: String, value: String) -> String {
    "<input type=\"hidden\" name=\"\(name)\" value=\"\(escapeHTML(value))\">"
}

/// Escapes text for HTML content and attribute values.
func escapeHTML(_ text: String) -> String {
    var result = ""
    result.reserveCapacity(text.utf8.count)
    for character in text {
        switch character {
        case "&": result += "&amp;"
        case "<": result += "&lt;"
        case ">": result += "&gt;"
        case "\"": result += "&quot;"
        case "'": result += "&#39;"
        default: result.append(character)
        }
    }
    return result
}
