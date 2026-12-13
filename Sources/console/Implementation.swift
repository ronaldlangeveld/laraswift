/// The parsed arguments and options of one command call.
public struct CommandInput: Sendable {
    // stored properties

    /// Parses arguments against a signature.
    public static func parse(signature: String, arguments: [String]) throws(CommandError) -> CommandInput {
        fatalError("NOT_IMPLEMENTED: console.parseInput")
    }

    /// An argument value.
    public func argument(_ name: String) -> String? {
        fatalError("NOT_IMPLEMENTED: console.argument")
    }

    /// An option value.
    public func option(_ name: String) -> String? {
        fatalError("NOT_IMPLEMENTED: console.option")
    }

    /// A flag.
    public func flag(_ name: String) -> Bool {
        fatalError("NOT_IMPLEMENTED: console.flag")
    }
}

/// Writes command output, with ANSI colors when enabled.
public struct CommandOutput: Sendable {
    // stored properties

    /// Output to two sinks.
    public init(ansi: Bool, write: @escaping @Sendable (String) -> Void, writeError: @escaping @Sendable (String) -> Void) {
        fatalError("NOT_IMPLEMENTED: console.makeOutput")
    }

    /// A plain line.
    public func line(_ text: String) {
        fatalError("NOT_IMPLEMENTED: console.line")
    }

    /// A success line.
    public func info(_ text: String) {
        fatalError("NOT_IMPLEMENTED: console.info")
    }

    /// An error line.
    public func error(_ text: String) {
        fatalError("NOT_IMPLEMENTED: console.errorLine")
    }

    /// A text table.
    public func table(headers: [String], rows: [[String]]) {
        fatalError("NOT_IMPLEMENTED: console.table")
    }
}

/// Finds and runs the registered commands.
public struct Console: Sendable {
    // stored properties

    /// A console with commands.
    public init(name: String, commands: [any Command]) {
        fatalError("NOT_IMPLEMENTED: console.makeConsole")
    }

    /// Runs one command line.
    public func run(_ arguments: [String], output: CommandOutput) async -> Int32 {
        fatalError("NOT_IMPLEMENTED: console.consoleRun")
    }

    /// Finds command definition errors for the startup check.
    public func problems() -> [String] {
        fatalError("NOT_IMPLEMENTED: console.consoleProblems")
    }
}
