import LaraswiftConfig
import LaraswiftHttp
import LaraswiftSession
import LaraswiftValidation
import LaraswiftViews
import Logging

/// Turns errors into responses and reports them.
public struct HandleErrors: Middleware, Sendable {
    let debug: Bool
    let logger: Logger
    let views: (any ViewEngine)?
    let renderers: [ErrorRenderer]

    /// The error handler.
    public init(debug: Bool, logger: Logger, views: (any ViewEngine)?, renderers: [ErrorRenderer]) {
        self.debug = debug
        self.logger = logger
        self.views = views
        self.renderers = renderers
    }

    /// Calls next and turns a thrown error into a response.
    public func handle(_ request: Request, next: Next) async throws -> Response {
        do {
            return try await next(request)
        } catch {
            report(error, request: request)
            return await render(error, request: request)
        }
    }

    /// Turns one error into a response.
    public func render(_ error: any Error, request: Request) async -> Response {
        for renderer in renderers {
            if let response = await renderer(error, request) {
                return response
            }
        }
        if let validation = error as? ValidationError {
            return renderValidation(validation, request: request)
        }
        if let http = error as? HTTPError {
            let message = http.message.isEmpty ? http.status.reasonPhrase : http.message
            return await renderHTTP(status: http.status, message: message, headers: http.headers, extra: [:], request: request)
        }
        let status = HTTPResponse.Status(code: 500)
        if debug {
            return await renderHTTP(
                status: status,
                message: String(describing: error),
                headers: [:],
                extra: ["exception": .string(String(reflecting: type(of: error)))],
                request: request
            )
        }
        return await renderHTTP(status: status, message: "Server Error", headers: [:], extra: [:], request: request)
    }

    /// Logs an error.
    public func report(_ error: any Error, request: Request) {
        if error is ValidationError { return }
        if let http = error as? HTTPError, http.status.code < 500 { return }
        logger.error(
            "\(String(describing: error))",
            metadata: [
                "method": "\(request.method.rawValue)",
                "path": "\(request.path)",
                "error.type": "\(String(reflecting: type(of: error)))",
            ]
        )
    }
}

// MARK: - Validation

/// Input keys that are never flashed back to the form.
private let hiddenInputKeys: Set<String> = ["password", "password_confirmation", "current_password"]

extension HandleErrors {
    func renderValidation(_ error: ValidationError, request: Request) -> Response {
        if !request.expectsJSON, let session = request.attribute(Session.self) {
            session.flashErrors(error.errors, bag: "default")
            var input = request.input
            if case .object(var fields) = input {
                for key in hiddenInputKeys { fields.removeValue(forKey: key) }
                input = .object(fields)
            }
            session.flashInput(input)
            return Response.back(from: request)
        }
        var errors: [String: JSONValue] = [:]
        for (field, messages) in error.errors {
            errors[field] = .array(messages.map { .string($0) })
        }
        let body: JSONValue = .object([
            "message": .string(validationSummary(error.errors)),
            "errors": .object(errors),
        ])
        return jsonResponse(body, status: HTTPResponse.Status(code: 422))
    }
}

/// The first message (by field name), plus "(and N more error[s])" as Laravel does.
func validationSummary(_ errors: [String: [String]]) -> String {
    let first = errors.keys.sorted().lazy.compactMap { errors[$0]?.first }.first ?? "The given data was invalid."
    let total = errors.values.reduce(0) { $0 + $1.count }
    let more = total - 1
    guard more > 0 else { return first }
    return "\(first) (and \(more) more \(more == 1 ? "error" : "errors"))"
}

// MARK: - HTTP errors

extension HandleErrors {
    func renderHTTP(
        status: HTTPResponse.Status,
        message: String,
        headers: HTTPFields,
        extra: [String: JSONValue],
        request: Request
    ) async -> Response {
        let response: Response
        if request.expectsJSON {
            var body: [String: JSONValue] = ["message": .string(message)]
            body.merge(extra) { current, _ in current }
            response = jsonResponse(.object(body), status: status)
        } else {
            let html = await renderErrorView(status: status, message: message, request: request)
                ?? builtInPage(status: status, message: message)
            response = Response(status: status, headers: [:], body: Array(html.utf8))
                .withHeader("Content-Type", "text/html; charset=utf-8")
        }
        guard !headers.isEmpty else { return response }
        var merged = response.headers
        for field in headers {
            merged[field.name] = nil
        }
        merged.append(contentsOf: headers)
        return Response(status: response.status, headers: merged, body: response.body)
    }

    /// Tries errors.<code>, then errors.4xx or errors.5xx. Returns nil when no view renders.
    func renderErrorView(status: HTTPResponse.Status, message: String, request: Request) async -> String? {
        guard let views else { return nil }
        let context = makeViewContext(
            for: request,
            data: ["status": .int(status.code), "message": .string(message)]
        )
        let names = ["errors.\(status.code)", "errors.\(status.code / 100)xx"]
        for name in names {
            do {
                return try await views.render(name, context: context)
            } catch is ViewNotFoundError {
                continue
            } catch {
                return nil
            }
        }
        return nil
    }
}

/// A small HTML page for errors without a view.
func builtInPage(status: HTTPResponse.Status, message: String) -> String {
    let text = escapeHTML(message)
    return """
    <!DOCTYPE html>
    <html lang="en">
    <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>\(status.code) \(text)</title>
    <style>body{font-family:system-ui,sans-serif;color:#333;display:flex;align-items:center;justify-content:center;height:100vh;margin:0}main{text-align:center}h1{font-size:3rem;margin:0}</style>
    </head>
    <body><main><h1>\(status.code)</h1><p>\(text)</p></main></body>
    </html>
    """
}

func escapeHTML(_ text: String) -> String {
    var out = ""
    out.reserveCapacity(text.count)
    for character in text {
        switch character {
        case "&": out += "&amp;"
        case "<": out += "&lt;"
        case ">": out += "&gt;"
        case "\"": out += "&quot;"
        case "'": out += "&#39;"
        default: out.append(character)
        }
    }
    return out
}

/// A JSON response that never throws (JSONValue always encodes).
func jsonResponse(_ value: JSONValue, status: HTTPResponse.Status) -> Response {
    if let response = try? Response.json(value) {
        return response.withStatus(status)
    }
    return Response(status: status, headers: [:], body: Array(#"{"message":"Server Error"}"#.utf8))
        .withHeader("Content-Type", "application/json")
}
