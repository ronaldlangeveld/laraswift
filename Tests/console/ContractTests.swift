// Contract tests for console. Turn each disabled ("todo") test into a real one before you implement.

import Testing
@testable import LaraswiftConsole

@Suite("console.parseInput")
struct ParseInputContract {
    @Test("assigns positional arguments in the order of {name} and {name?} in the signature", .disabled("todo"))
    func assignsPositionalArgumentsInTheOrderOfNameAndNameInTheSignat() async throws {}

    @Test("reads --flag, --option=value and --option value", .disabled("todo"))
    func readsFlagOptionValueAndOptionValue() async throws {}

    @Test("fails with missingArgument for a required argument, unknownOption for an option not in the signature and invalidSignature for a malformed signature", .disabled("todo"))
    func failsWithMissingargumentForARequiredArgumentUnknownoptionFor() async throws {}
}

@Suite("console.argument")
struct ArgumentContract {
    @Test("returns nil for an optional argument that was not given", .disabled("todo"))
    func returnsNilForAnOptionalArgumentThatWasNotGiven() async throws {}
}

@Suite("console.option")
struct OptionContract {
    @Test("returns the default from {--name=default} when the option was not given", .disabled("todo"))
    func returnsTheDefaultFromNameDefaultWhenTheOptionWasNotGiven() async throws {}
}

@Suite("console.flag")
struct FlagContract {
    @Test("returns true only when --name was given", .disabled("todo"))
    func returnsTrueOnlyWhenNameWasGiven() async throws {}
}

@Suite("console.makeOutput")
struct MakeOutputContract {
    @Test("sends error lines to writeError and all other lines to write", .disabled("todo"))
    func sendsErrorLinesToWriteerrorAndAllOtherLinesToWrite() async throws {}
}

@Suite("console.line")
struct LineContract {
    @Test("writes text and a newline", .disabled("todo"))
    func writesTextAndANewline() async throws {}
}

@Suite("console.info")
struct InfoContract {
    @Test("writes the text in green when ansi is true", .disabled("todo"))
    func writesTheTextInGreenWhenAnsiIsTrue() async throws {}
}

@Suite("console.errorLine")
struct ErrorLineContract {
    @Test("writes the text in red to writeError when ansi is true", .disabled("todo"))
    func writesTheTextInRedToWriteerrorWhenAnsiIsTrue() async throws {}
}

@Suite("console.table")
struct TableContract {
    @Test("pads each column to its widest cell and draws a border, as Laravel does", .disabled("todo"))
    func padsEachColumnToItsWidestCellAndDrawsABorderAsLaravelDoes() async throws {}
}

@Suite("console.makeConsole")
struct MakeConsoleContract {
    @Test("uses the command name (the signature text before the first space) as the key", .disabled("todo"))
    func usesTheCommandNameTheSignatureTextBeforeTheFirstSpaceAsTheKe() async throws {}
}

@Suite("console.consoleRun")
struct ConsoleRunContract {
    @Test("runs the command named by the first argument and returns its exit code", .disabled("todo"))
    func runsTheCommandNamedByTheFirstArgumentAndReturnsItsExitCode() async throws {}

    @Test("lists the commands with their descriptions for no arguments or \"list\"", .disabled("todo"))
    func listsTheCommandsWithTheirDescriptionsForNoArgumentsOrList() async throws {}

    @Test("prints the signature and description for --help", .disabled("todo"))
    func printsTheSignatureAndDescriptionForHelp() async throws {}

    @Test("prints the CommandError or the thrown error and returns 1", .disabled("todo"))
    func printsTheCommanderrorOrTheThrownErrorAndReturns1() async throws {}
}

@Suite("console.consoleProblems")
struct ConsoleProblemsContract {
    @Test("reports duplicate command names and invalid signatures", .disabled("todo"))
    func reportsDuplicateCommandNamesAndInvalidSignatures() async throws {}
}
