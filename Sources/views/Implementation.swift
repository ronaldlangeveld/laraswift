import LaraswiftHttp
import LaraswiftSession

/// Builds the context of a view for a request.
public func makeViewContext(for request: Request, data: [String: JSONValue]) -> ViewContext {
    fatalError("NOT_IMPLEMENTED: views.makeViewContext")
}

/// The built-in helpers.
public func standardViewHelpers() -> [String: ViewHelper] {
    fatalError("NOT_IMPLEMENTED: views.standardViewHelpers")
}

extension Response {

    /// A response that renders a view with data.
    public static func view<T: Encodable>(_ name: String, _ data: T) throws -> Response {
        fatalError("NOT_IMPLEMENTED: views.view")
    }

    /// A response that renders a view without data.
    public static func view(_ name: String) -> Response {
        fatalError("NOT_IMPLEMENTED: views.viewNamed")
    }

    /// The view to render.
    public var viewPayload: ViewPayload? {
        fatalError("NOT_IMPLEMENTED: views.viewPayload")
    }
}

extension Request {

    /// Shares a value with all views of this request.
    public mutating func share(_ key: String, _ value: JSONValue) {
        fatalError("NOT_IMPLEMENTED: views.share")
    }

    /// The values shared for this request.
    public var sharedViewData: [String: JSONValue] {
        fatalError("NOT_IMPLEMENTED: views.sharedViewData")
    }
}

/// Middleware that renders the view payload of a response.
public struct ViewRenderer: Middleware, Sendable {
    // stored properties

    /// A renderer with app-wide shared data.
    public init(engine: any ViewEngine, shared: [String: JSONValue]) {
        fatalError("NOT_IMPLEMENTED: views.makeRenderer")
    }

    /// Renders the view of the response from next.
    public func handle(_ request: Request, next: Next) async throws -> Response {
        fatalError("NOT_IMPLEMENTED: views.render")
    }
}
