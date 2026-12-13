/// The parsed arguments and options of one command call.
public struct CommandInput: Sendable {
    let definition: CommandSignature
    let arguments: [String: String]
    let options: [String: String]
    let flags: Set<String>

    /// Parses arguments against a signature.
    public static func parse(signature: String, arguments: [String]) throws(CommandError) -> CommandInput {
        try CommandSignature.parse(signature).parseInput(arguments)
    }

    /// An argument value.
    public func argument(_ name: String) -> String? {
        if let value = arguments[name] { return value }
        return definition.arguments.first { $0.name == name }?.defaultValue
    }

    /// An option value.
    public func option(_ name: String) -> String? {
        if let value = options[name] { return value }
        return definition.options.first { $0.name == name }?.defaultValue
    }

    /// A flag.
    public func flag(_ name: String) -> Bool {
        flags.contains(name)
    }
}

/// Writes command output, with ANSI colors when enabled.
public struct CommandOutput: Sendable {
    let ansi: Bool
    let write: @Sendable (String) -> Void
    let writeError: @Sendable (String) -> Void

    /// Output to two sinks.
    public init(ansi: Bool, write: @escaping @Sendable (String) -> Void, writeError: @escaping @Sendable (String) -> Void) {
        self.ansi = ansi
        self.write = write
        self.writeError = writeError
    }

    /// A plain line.
    public func line(_ text: String) {
        write(text + "\n")
    }

    /// A success line.
    public func info(_ text: String) {
        write(colored(text, code: "32") + "\n")
    }

    /// An error line.
    public func error(_ text: String) {
        writeError(colored(text, code: "31") + "\n")
    }

    /// A text table.
    public func table(headers: [String], rows: [[String]]) {
        let columnCount = ([headers.count] + rows.map(\.count)).max() ?? 0
        guard columnCount > 0 else { return }
        var widths = [Int](repeating: 0, count: columnCount)
        for row in [headers] + rows {
            for (index, cell) in row.enumerated() {
                widths[index] = max(widths[index], cell.count)
            }
        }
        let border = "+" + widths.map { String(repeating: "-", count: $0 + 2) }.joined(separator: "+") + "+"
        func render(_ row: [String]) -> String {
            let cells = (0..<columnCount).map { index -> String in
                let cell = index < row.count ? row[index] : ""
                return " " + cell + String(repeating: " ", count: widths[index] - cell.count) + " "
            }
            return "|" + cells.joined(separator: "|") + "|"
        }
        line(border)
        if !headers.isEmpty {
            line(render(headers))
            line(border)
        }
        if !rows.isEmpty {
            for row in rows { line(render(row)) }
            line(border)
        }
    }

    private func colored(_ text: String, code: String) -> String {
        ansi ? "\u{1B}[\(code)m\(text)\u{1B}[0m" : text
    }
}

/// Finds and runs the registered commands.
public struct Console: Sendable {
    let name: String
    let entries: [(name: String, command: any Command)]

    /// A console with commands.
    public init(name: String, commands: [any Command]) {
        self.name = name
        self.entries = commands.map { (CommandSignature.commandName(of: $0.signature), $0) }
    }

    /// Runs one command line.
    public func run(_ arguments: [String], output: CommandOutput) async -> Int32 {
        guard let commandName = arguments.first, commandName != "list" else {
            printList(output)
            return 0
        }
        guard let command = entries.first(where: { $0.name == commandName })?.command else {
            output.error(CommandError.unknownCommand(commandName).message)
            return 1
        }
        let rest = Array(arguments.dropFirst())
        do {
            let signature = try CommandSignature.parse(command.signature)
            if rest.prefix(while: { $0 != "--" }).contains("--help") {
                printHelp(command, signature: signature, output: output)
                return 0
            }
            let input = try signature.parseInput(rest)
            return try await command.run(input, output)
        } catch let error as CommandError {
            output.error(error.message)
            return 1
        } catch {
            output.error(String(describing: error))
            return 1
        }
    }

    /// Finds command definition errors for the startup check.
    public func problems() -> [String] {
        var problems: [String] = []
        var seen: Set<String> = []
        var reported: Set<String> = []
        for entry in entries {
            if seen.contains(entry.name), !reported.contains(entry.name) {
                problems.append("Duplicate command name \"\(entry.name)\".")
                reported.insert(entry.name)
            }
            seen.insert(entry.name)
            do {
                _ = try CommandSignature.parse(entry.command.signature)
            } catch {
                problems.append(error.message)
            }
        }
        return problems
    }

    private func printList(_ output: CommandOutput) {
        output.line(name)
        output.line("")
        output.line("Available commands:")
        let sorted = entries.sorted { $0.name < $1.name }
        let width = sorted.map(\.name.count).max() ?? 0
        for entry in sorted {
            let padding = String(repeating: " ", count: width - entry.name.count)
            output.line("  \(entry.name)\(padding)  \(entry.command.description)")
        }
    }

    private func printHelp(_ command: any Command, signature: CommandSignature, output: CommandOutput) {
        output.line("Description:")
        output.line("  \(command.description)")
        output.line("")
        output.line("Usage:")
        output.line("  \(command.signature)")
        let argumentLines = signature.arguments.map { ($0.name, $0.description) }
        let optionLines = signature.options.map { option in
            ("--" + option.name + (option.takesValue ? "=" : ""), option.description)
        }
        for (title, items) in [("Arguments:", argumentLines), ("Options:", optionLines)] where !items.isEmpty {
            output.line("")
            output.line(title)
            let width = items.map(\.0.count).max() ?? 0
            for (label, text) in items {
                let padding = String(repeating: " ", count: width - label.count)
                output.line(text.isEmpty ? "  \(label)" : "  \(label)\(padding)  \(text)")
            }
        }
    }
}

extension CommandError {
    /// The text that the console prints for this error.
    var message: String {
        switch self {
        case .unknownCommand(let name): "Command \"\(name)\" is not defined."
        case .missingArgument(let name) where name.hasPrefix("--"): "The \"\(name)\" option requires a value."
        case .missingArgument(let name): "Not enough arguments (missing: \"\(name)\")."
        case .unknownOption(let name): "The \"--\(name)\" option does not exist."
        case .invalidSignature(let reason): "Invalid command signature: \(reason)"
        }
    }
}
