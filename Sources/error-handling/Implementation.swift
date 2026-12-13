import LaraswiftConfig
import LaraswiftHttp
import LaraswiftSession
import LaraswiftValidation
import LaraswiftViews
import Logging

/// Turns errors into responses and reports them.
public struct HandleErrors: Middleware, Sendable {
    // stored properties

    /// The error handler.
    public init(debug: Bool, logger: Logger, views: (any ViewEngine)?, renderers: [ErrorRenderer]) {
        fatalError("NOT_IMPLEMENTED: error-handling.makeHandleErrors")
    }

    /// Calls next and turns a thrown error into a response.
    public func handle(_ request: Request, next: Next) async throws -> Response {
        fatalError("NOT_IMPLEMENTED: error-handling.handleErrors")
    }

    /// Turns one error into a response.
    public func render(_ error: any Error, request: Request) async -> Response {
        fatalError("NOT_IMPLEMENTED: error-handling.renderError")
    }

    /// Logs an error.
    public func report(_ error: any Error, request: Request) {
        fatalError("NOT_IMPLEMENTED: error-handling.reportError")
    }
}
