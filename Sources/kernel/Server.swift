// The Hummingbird adapter. Only this file imports Hummingbird, because its Request,
// Response and Router clash with the Laraswift types.

import Hummingbird
import LaraswiftHttp
import Logging

/// The request context of the server: Hummingbird's core storage and the client address.
struct KernelRequestContext: RequestContext {
    var coreContext: CoreRequestContextStorage
    var clientAddress: String?

    init(source: ApplicationRequestContextSource) {
        self.coreContext = .init(source: source)
        self.clientAddress = source.channel.remoteAddress?.ipAddress
    }
}

/// Sends every Hummingbird request to App.handle.
struct KernelResponder: HTTPResponder {
    typealias Context = KernelRequestContext

    let app: App

    func respond(to request: Hummingbird.Request, context: KernelRequestContext) async throws -> Hummingbird.Response {
        var headers = request.headers
        let hostName = HTTPField.Name("Host")!
        if headers[hostName] == nil, let authority = request.head.authority {
            headers[hostName] = authority
        }
        let uri = request.head.path ?? "/"
        var tooLarge = false
        var body: [UInt8] = []
        do {
            let buffer = try await request.body.collect(upTo: app.config.server.maxBodySize)
            body = Array(buffer.readableBytesView)
        } catch {
            tooLarge = true
        }
        var appRequest = LaraswiftHttp.Request(method: request.method, uri: uri, headers: headers, body: body, services: app.services)
        appRequest.remoteAddress = context.clientAddress
        let response: LaraswiftHttp.Response
        if tooLarge {
            response = await app.renderError(HTTPError(status: .contentTooLarge), request: appRequest)
        } else {
            response = await app.handle(appRequest)
        }
        return Self.convert(response, finishing: appRequest)
    }

    /// Converts a Laraswift response. The body writer calls request.finish() after the body is written.
    static func convert(_ response: LaraswiftHttp.Response, finishing request: LaraswiftHttp.Request) -> Hummingbird.Response {
        var headers = response.headers
        for cookie in response.cookies {
            headers.append(HTTPField(name: .setCookie, value: cookie.headerValue))
        }
        let buffer = ByteBuffer(bytes: response.body)
        let body = ResponseBody(contentLength: buffer.readableBytes) { writer in
            try await writer.write(buffer)
            try await writer.finish(nil)
            await request.finish()
        }
        return Hummingbird.Response(status: response.status, headers: headers, body: body)
    }
}

extension App {
    /// The Hummingbird application that serves this app.
    func makeServer(onRunning: (@Sendable (Int) async -> Void)?) -> Application<KernelResponder> {
        let host = config.server.host
        let logger = logger
        return Application(
            responder: KernelResponder(app: self),
            configuration: .init(address: .hostname(host, port: config.server.port), serverName: nil),
            onServerRunning: { channel in
                let port = channel.localAddress?.port ?? 0
                print("Server running on [http://\(host):\(port)].")
                await onRunning?(port)
            },
            logger: logger
        )
    }

    /// Runs the server until SIGTERM, SIGINT or task cancellation.
    func runServer(onRunning: (@Sendable (Int) async -> Void)?) async throws {
        try await makeServer(onRunning: onRunning).runService(gracefulShutdownSignals: [.sigterm, .sigint])
    }
}
