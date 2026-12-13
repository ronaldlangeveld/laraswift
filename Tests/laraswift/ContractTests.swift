// Contract tests for laraswift.

import Foundation
import Testing
@testable import Laraswift

/// A thread-safe box that a command fills in.
private final class Box: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String] = []

    func append(_ value: String) {
        lock.lock(); defer { lock.unlock() }
        values.append(value)
    }

    var all: [String] {
        lock.lock(); defer { lock.unlock() }
        return values
    }
}

/// Makes a temporary folder with one template.
private func templateFolder(_ name: String, _ text: String) throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("laraswift-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try text.write(to: folder.appendingPathComponent("\(name).leaf"), atomically: true, encoding: .utf8)
    return folder
}

/// A command that records its arguments and renders the page route through the app.
private struct ProbeCommand: Command {
    let app: App
    let box: Box
    var signature: String { "probe {word} {--code=}" }
    var description: String { "Records the input." }

    func run(_ input: CommandInput, _ output: CommandOutput) async throws -> Int32 {
        box.append("word=\(input.argument("word") ?? "")")
        let request = Request(method: .get, uri: "/page", headers: [HTTPField.Name("Host")!: "localhost", .accept: "text/html"], body: [], services: app.services)
        let response = await app.handle(request)
        box.append("page=\(String(decoding: response.body, as: UTF8.self))")
        return Int32(input.option("code") ?? "0") ?? 0
    }
}

/// A small app with one view route and the probe command.
private struct ProbeApp: Package {
    let name = "probe"
    let folder: String
    let box: Box

    func register(_ registrar: Registrar) throws {
        registrar.viewDirectory(folder)
        registrar.routes { router in
            _ = router.get("/page") { _ in try Response.view("hello", ["name": "Leaf"]) }
        }
        let box = self.box
        registrar.command { app in ProbeCommand(app: app, box: box) }
    }
}

private func probeOptions(_ folder: URL, _ box: Box, viewEngine: ViewEngineFactory? = nil) -> Options {
    Options(
        app: ProbeApp(folder: folder.path, box: box),
        environment: ["APP_KEY": EncryptionKey.generate().text, "APP_ENV": "testing"],
        envFile: folder.appendingPathComponent("missing.env").path,
        viewEngine: viewEngine
    )
}

/// A view engine that is not Leaf.
private struct PlainEngine: ViewEngine {
    func render(_ name: String, context: ViewContext) async throws -> String { "plain:\(name)" }
}

@Suite("laraswift.run")
struct RunContract {
    // `run` exits the process, so these tests use runMain: run calls it and passes its code to exit.

    @Test("uses LeafViewEngine when options.viewEngine is nil")
    func usesLeafviewengineWhenOptionsViewengineIsNil() async throws {
        let folder = try templateFolder("hello", "Hello #(name)!")
        let box = Box()

        let defaulted = withDefaultViewEngine(probeOptions(folder, box))
        let factory = try #require(defaulted.viewEngine)
        let engine = factory([folder.path], false, [:])
        #expect(engine is LeafViewEngine)

        let kept = withDefaultViewEngine(probeOptions(folder, box, viewEngine: { _, _, _ in PlainEngine() }))
        let keptFactory = try #require(kept.viewEngine)
        #expect(keptFactory([], false, [:]) is PlainEngine)

        // End to end: runMain renders the view with Leaf.
        let code = await runMain(probeOptions(folder, box), commandLine: ["example", "probe", "x"])
        #expect(code == 0)
        #expect(box.all.contains("page=Hello Leaf!"))
    }

    @Test("calls App.main with the command line arguments and exits with its code")
    func callsAppMainWithTheCommandLineArgumentsAndExitsWithItsCode() async throws {
        let folder = try templateFolder("hello", "Hello")
        let box = Box()
        let code = await runMain(probeOptions(folder, box), commandLine: ["/path/to/example", "probe", "first", "--code=7"])
        #expect(code == 7)
        #expect(box.all.first == "word=first")

        let unknown = await runMain(probeOptions(folder, box), commandLine: ["/path/to/example", "no:such-command"])
        #expect(unknown != 0)
    }
}

@Suite("laraswift.leafEngine")
struct LeafEngineContract {
    @Test("makes a LeafViewEngine with the directories, cache and helpers")
    func makesALeafviewengineWithTheDirectoriesCacheAndHelpers() async throws {
        let folder = try templateFolder("greet", "Hi #shout(name)")
        let helpers: [String: ViewHelper] = [
            "shout": { arguments, _ in .value(.string((arguments.first?.stringValue ?? "").uppercased())) },
        ]
        let engine = leafViewEngine()([folder.path], true, helpers)
        #expect(engine is LeafViewEngine)
        let html = try await engine.render("greet", context: ViewContext(data: ["name": "ada"]))
        #expect(html == "Hi ADA")
    }
}
