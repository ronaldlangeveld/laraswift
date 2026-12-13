import Foundation
import LaraswiftConsole
import LaraswiftEncryption
import LaraswiftHttp
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// The serve command: runs the HTTP server.
struct ServeCommand: Command {
    let app: App
    var signature: String { "serve" }
    var description: String { "Serve the application" }

    func run(_ input: CommandInput, _ output: CommandOutput) async throws -> Int32 {
        try await app.serve()
        return 0
    }
}

/// The route:list command: shows the route table.
struct RouteListCommand: Command {
    let app: App
    var signature: String { "route:list {--json}" }
    var description: String { "List all registered routes" }

    func run(_ input: CommandInput, _ output: CommandOutput) async throws -> Int32 {
        let rows = app.routes.map { route in
            (
                method: route.method == .get ? "GET|HEAD" : route.method.rawValue,
                uri: route.path,
                name: route.name ?? "",
                middleware: app.middleware(for: route).map { String(describing: type(of: $0)) }
            )
        }
        if input.flag("json") {
            let values: [JSONValue] = rows.map { row in
                .object([
                    "method": .string(row.method),
                    "uri": .string(row.uri),
                    "name": row.name.isEmpty ? .null : .string(row.name),
                    "middleware": .array(row.middleware.map { .string($0) }),
                ])
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            let data = try encoder.encode(JSONValue.array(values))
            output.line(String(decoding: data, as: UTF8.self))
        } else {
            output.table(
                headers: ["Method", "URI", "Name", "Middleware"],
                rows: rows.map { [$0.method, $0.uri, $0.name, $0.middleware.joined(separator: ", ")] }
            )
        }
        return 0
    }
}

/// The key:generate command: makes a new APP_KEY.
struct KeyGenerateCommand: Command {
    let envFile: String
    var signature: String { "key:generate {--show}" }
    var description: String { "Set the application key" }

    func run(_ input: CommandInput, _ output: CommandOutput) async throws -> Int32 {
        let key = EncryptionKey.generate()
        if input.flag("show") {
            output.line(key.text)
            return 0
        }
        try writeKey(key, to: envFile)
        output.info("Application key set successfully.")
        return 0
    }
}

/// Writes APP_KEY into an env file: replaces the line, or adds it. Creates the file when it is missing.
func writeKey(_ key: EncryptionKey, to path: String) throws {
    let line = "APP_KEY=\(key.text)"
    var contents = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
    var lines = contents.components(separatedBy: "\n")
    if let index = lines.firstIndex(where: isKeyLine) {
        lines[index] = line
        contents = lines.joined(separator: "\n")
    } else {
        if !contents.isEmpty, !contents.hasSuffix("\n") {
            contents += "\n"
        }
        contents += line + "\n"
    }
    try contents.write(toFile: path, atomically: true, encoding: .utf8)
}

private func isKeyLine(_ line: String) -> Bool {
    var text = line.trimmingCharacters(in: .whitespaces)
    if text.hasPrefix("export ") {
        text = String(text.dropFirst("export ".count)).trimmingCharacters(in: .whitespaces)
    }
    guard text.hasPrefix("APP_KEY") else { return false }
    return text.dropFirst("APP_KEY".count).trimmingCharacters(in: .whitespaces).hasPrefix("=")
}

func writeStandardOutput(_ text: String) {
    FileHandle.standardOutput.write(Data(text.utf8))
}

func writeStandardError(_ text: String) {
    FileHandle.standardError.write(Data(text.utf8))
}

/// Command output to stdout and stderr, with colors when stdout is a terminal.
func standardCommandOutput() -> CommandOutput {
    CommandOutput(ansi: isatty(1) == 1, write: writeStandardOutput, writeError: writeStandardError)
}
