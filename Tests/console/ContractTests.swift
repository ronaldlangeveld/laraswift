// Contract tests for console.

import Foundation
import Testing
@testable import LaraswiftConsole

/// Collects what a CommandOutput writes.
final class OutputBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var outText = ""
    private var errText = ""

    var out: String { lock.withLock { outText } }
    var err: String { lock.withLock { errText } }

    func output(ansi: Bool = false) -> CommandOutput {
        CommandOutput(
            ansi: ansi,
            write: { text in self.lock.withLock { self.outText += text } },
            writeError: { text in self.lock.withLock { self.errText += text } }
        )
    }
}

struct TestFailure: Error, CustomStringConvertible {
    var description: String { "something broke" }
}

/// A command that echoes its input, or throws when --fail is given.
struct EchoCommand: Command {
    var signature = "mail:send {user} {subject?} {--queue=default} {--force} {--fail}"
    var description = "Sends a mail"
    var exitCode: Int32 = 0

    func run(_ input: CommandInput, _ output: CommandOutput) async throws -> Int32 {
        if input.flag("fail") { throw TestFailure() }
        output.line("user=\(input.argument("user") ?? "-") queue=\(input.option("queue") ?? "-") force=\(input.flag("force"))")
        return exitCode
    }
}

@Suite("console.parseInput")
struct ParseInputContract {
    @Test("assigns positional arguments in the order of {name} and {name?} in the signature")
    func assignsPositionalArgumentsInTheOrderOfNameAndNameInTheSignat() async throws {
        let input = try CommandInput.parse(signature: "copy {source} {target?} {mode=fast}", arguments: ["a", "b", "c"])
        #expect(input.argument("source") == "a")
        #expect(input.argument("target") == "b")
        #expect(input.argument("mode") == "c")

        let short = try CommandInput.parse(signature: "copy {source} {target?} {mode=fast}", arguments: ["a"])
        #expect(short.argument("source") == "a")
        #expect(short.argument("target") == nil)
        #expect(short.argument("mode") == "fast")
    }

    @Test("reads --flag, --option=value and --option value")
    func readsFlagOptionValueAndOptionValue() async throws {
        let signature = "mail:send {user} {--queue=} {--tries=} {--force}"
        let input = try CommandInput.parse(signature: signature, arguments: ["--force", "--queue=high", "--tries", "3", "bob"])
        #expect(input.flag("force"))
        #expect(input.option("queue") == "high")
        #expect(input.option("tries") == "3")
        #expect(input.argument("user") == "bob")

        let ended = try CommandInput.parse(signature: signature, arguments: ["--", "--force"])
        #expect(ended.argument("user") == "--force")
        #expect(!ended.flag("force"))
    }

    @Test("fails with missingArgument for a required argument, unknownOption for an option not in the signature and invalidSignature for a malformed signature")
    func failsWithMissingargumentForARequiredArgumentUnknownoptionFor() async throws {
        #expect(throws: CommandError.missingArgument("user")) {
            try CommandInput.parse(signature: "mail:send {user}", arguments: [])
        }
        #expect(throws: CommandError.unknownOption("nope")) {
            try CommandInput.parse(signature: "mail:send {user}", arguments: ["bob", "--nope"])
        }
        #expect(throws: CommandError.missingArgument("--queue")) {
            try CommandInput.parse(signature: "mail:send {--queue=}", arguments: ["--queue"])
        }
        for bad in ["mail:send {user", "mail:send user}", "", "   {user}", "mail:send {user?} {target}", "mail:send {}"] {
            #expect(throws: CommandError.self, "\(bad)") {
                try CommandInput.parse(signature: bad, arguments: [])
            }
            do {
                _ = try CommandInput.parse(signature: bad, arguments: [])
            } catch {
                guard case .invalidSignature = error else {
                    Issue.record("expected invalidSignature for \"\(bad)\", got \(error)")
                    continue
                }
            }
        }
    }
}

@Suite("console.argument")
struct ArgumentContract {
    @Test("returns nil for an optional argument that was not given")
    func returnsNilForAnOptionalArgumentThatWasNotGiven() async throws {
        let input = try CommandInput.parse(signature: "greet {name?}", arguments: [])
        #expect(input.argument("name") == nil)
        #expect(input.argument("unknown") == nil)
    }
}

@Suite("console.option")
struct OptionContract {
    @Test("returns the default from {--name=default} when the option was not given")
    func returnsTheDefaultFromNameDefaultWhenTheOptionWasNotGiven() async throws {
        let signature = "work {--queue=default} {--connection=}"
        let input = try CommandInput.parse(signature: signature, arguments: [])
        #expect(input.option("queue") == "default")
        #expect(input.option("connection") == nil)
        let given = try CommandInput.parse(signature: signature, arguments: ["--queue=emails"])
        #expect(given.option("queue") == "emails")
    }
}

@Suite("console.flag")
struct FlagContract {
    @Test("returns true only when --name was given")
    func returnsTrueOnlyWhenNameWasGiven() async throws {
        let signature = "cache:clear {--force} {--quiet}"
        let input = try CommandInput.parse(signature: signature, arguments: ["--force"])
        #expect(input.flag("force"))
        #expect(!input.flag("quiet"))
        #expect(!input.flag("other"))
    }
}

@Suite("console.makeOutput")
struct MakeOutputContract {
    @Test("sends error lines to writeError and all other lines to write")
    func sendsErrorLinesToWriteerrorAndAllOtherLinesToWrite() async throws {
        let buffer = OutputBuffer()
        let output = buffer.output()
        output.line("plain")
        output.info("good")
        output.error("bad")
        #expect(buffer.out == "plain\ngood\n")
        #expect(buffer.err == "bad\n")
    }
}

@Suite("console.line")
struct LineContract {
    @Test("writes text and a newline")
    func writesTextAndANewline() async throws {
        let buffer = OutputBuffer()
        buffer.output(ansi: true).line("hello")
        #expect(buffer.out == "hello\n")
    }
}

@Suite("console.info")
struct InfoContract {
    @Test("writes the text in green when ansi is true")
    func writesTheTextInGreenWhenAnsiIsTrue() async throws {
        let colored = OutputBuffer()
        colored.output(ansi: true).info("done")
        #expect(colored.out == "\u{1B}[32mdone\u{1B}[0m\n")

        let plain = OutputBuffer()
        plain.output(ansi: false).info("done")
        #expect(plain.out == "done\n")
    }
}

@Suite("console.errorLine")
struct ErrorLineContract {
    @Test("writes the text in red to writeError when ansi is true")
    func writesTheTextInRedToWriteerrorWhenAnsiIsTrue() async throws {
        let colored = OutputBuffer()
        colored.output(ansi: true).error("failed")
        #expect(colored.err == "\u{1B}[31mfailed\u{1B}[0m\n")
        #expect(colored.out.isEmpty)

        let plain = OutputBuffer()
        plain.output(ansi: false).error("failed")
        #expect(plain.err == "failed\n")
    }
}

@Suite("console.table")
struct TableContract {
    @Test("pads each column to its widest cell and draws a border, as Laravel does")
    func padsEachColumnToItsWidestCellAndDrawsABorderAsLaravelDoes() async throws {
        let buffer = OutputBuffer()
        buffer.output().table(headers: ["Name", "Age"], rows: [["Alice", "30"], ["Bo", "7"]])
        let expected = """
        +-------+-----+
        | Name  | Age |
        +-------+-----+
        | Alice | 30  |
        | Bo    | 7   |
        +-------+-----+

        """
        #expect(buffer.out == expected)
    }
}

@Suite("console.makeConsole")
struct MakeConsoleContract {
    @Test("uses the command name (the signature text before the first space) as the key")
    func usesTheCommandNameTheSignatureTextBeforeTheFirstSpaceAsTheKe() async throws {
        let console = Console(name: "Laraswift", commands: [EchoCommand(exitCode: 5)])
        let buffer = OutputBuffer()
        #expect(await console.run(["mail:send", "bob"], output: buffer.output()) == 5)
        #expect(await console.run(["mail:send {user}", "bob"], output: buffer.output()) == 1)
    }
}

@Suite("console.consoleRun")
struct ConsoleRunContract {
    @Test("runs the command named by the first argument and returns its exit code")
    func runsTheCommandNamedByTheFirstArgumentAndReturnsItsExitCode() async throws {
        let console = Console(name: "Laraswift", commands: [EchoCommand(exitCode: 3)])
        let buffer = OutputBuffer()
        let code = await console.run(["mail:send", "bob", "--queue", "high", "--force"], output: buffer.output())
        #expect(code == 3)
        #expect(buffer.out == "user=bob queue=high force=true\n")
    }

    @Test("lists the commands with their descriptions for no arguments or \"list\"")
    func listsTheCommandsWithTheirDescriptionsForNoArgumentsOrList() async throws {
        let console = Console(name: "Laraswift", commands: [
            EchoCommand(),
            EchoCommand(signature: "about", description: "Shows app info"),
        ])
        for arguments in [[], ["list"]] {
            let buffer = OutputBuffer()
            #expect(await console.run(arguments, output: buffer.output()) == 0)
            let out = buffer.out
            #expect(out.contains("Laraswift"))
            let about = try #require(out.range(of: "about      Shows app info"))
            let mail = try #require(out.range(of: "mail:send  Sends a mail"))
            #expect(about.lowerBound < mail.lowerBound)
        }
    }

    @Test("prints the signature and description for --help")
    func printsTheSignatureAndDescriptionForHelp() async throws {
        let console = Console(name: "Laraswift", commands: [EchoCommand()])
        let buffer = OutputBuffer()
        #expect(await console.run(["mail:send", "--help"], output: buffer.output()) == 0)
        #expect(buffer.out.contains("Sends a mail"))
        #expect(buffer.out.contains(EchoCommand().signature))
        #expect(!buffer.out.contains("user="))
    }

    @Test("prints the CommandError or the thrown error and returns 1")
    func printsTheCommanderrorOrTheThrownErrorAndReturns1() async throws {
        let console = Console(name: "Laraswift", commands: [EchoCommand()])

        let unknown = OutputBuffer()
        #expect(await console.run(["nope"], output: unknown.output()) == 1)
        #expect(unknown.err.contains("nope"))

        let missing = OutputBuffer()
        #expect(await console.run(["mail:send"], output: missing.output()) == 1)
        #expect(missing.err.contains("user"))

        let badOption = OutputBuffer()
        #expect(await console.run(["mail:send", "bob", "--nope"], output: badOption.output()) == 1)
        #expect(badOption.err.contains("--nope"))

        let thrown = OutputBuffer()
        #expect(await console.run(["mail:send", "bob", "--fail"], output: thrown.output()) == 1)
        #expect(thrown.err == "something broke\n")
        #expect(thrown.out.isEmpty)
    }
}

@Suite("console.consoleProblems")
struct ConsoleProblemsContract {
    @Test("reports duplicate command names and invalid signatures")
    func reportsDuplicateCommandNamesAndInvalidSignatures() async throws {
        let good = Console(name: "Laraswift", commands: [EchoCommand(), EchoCommand(signature: "about")])
        #expect(good.problems().isEmpty)

        let bad = Console(name: "Laraswift", commands: [
            EchoCommand(),
            EchoCommand(signature: "mail:send {other}"),
            EchoCommand(signature: "broken {user"),
        ])
        let problems = bad.problems()
        #expect(problems.count == 2)
        #expect(problems.contains { $0.contains("mail:send") && $0.contains("Duplicate") })
        #expect(problems.contains { $0.contains("broken") })
    }
}
