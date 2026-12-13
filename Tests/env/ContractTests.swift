// Contract tests for env.

import Foundation
import Testing
@testable import LaraswiftEnv

@Suite("env.makeEnv")
struct MakeEnvContract {
    @Test("string(_:) returns each given value unchanged")
    func stringReturnsEachGivenValueUnchanged() async throws {
        let env = Env(["APP_NAME": "Laraswift", "SPACED": "  a b  ", "EMPTY_TEXT": ""])
        #expect(env.string("APP_NAME") == "Laraswift")
        #expect(env.string("SPACED") == "  a b  ")
        #expect(env.string("EMPTY_TEXT") == "")
    }
}

@Suite("env.parse")
struct ParseContract {
    @Test("reads KEY=VALUE lines, skips blank lines and lines that start with #, and accepts an optional export prefix")
    func readsKeyValueLinesSkipsBlankLinesAndLinesThatStartWithAndAcc() async throws {
        let contents = """
        # A comment
        APP_NAME=Laraswift

          # An indented comment
        export APP_ENV=local
        EMPTY=
        exporter=yes
        """
        let env = try Env.parse(contents, path: ".env", process: [:])
        #expect(env.string("APP_NAME") == "Laraswift")
        #expect(env.string("APP_ENV") == "local")
        #expect(env.string("EMPTY") == "")
        #expect(env.string("exporter") == "yes")
        #expect(env.string("# A comment") == nil)
        #expect(env == Env(["APP_NAME": "Laraswift", "APP_ENV": "local", "EMPTY": "", "exporter": "yes"]))
    }

    @Test("trims unquoted values and ends them at \" #\"; double-quoted values decode \\n, \\t, \\\" and \\\\; single-quoted values stay literal")
    func trimsUnquotedValuesAndEndsThemAtDoubleQuotedValuesDecodeNTAn() async throws {
        let contents = #"""
        PLAIN=   hello world
        COMMENTED=value # a comment
        HASH=pass#word
        DOUBLE="a\nb\tc\"d\\e" # comment
        SINGLE='a\nb ${PLAIN} # not a comment'
        MULTI="line one
        line two"
        CRLF=windows
        """#.replacingOccurrences(of: "CRLF=windows", with: "CRLF=windows\r")
        let env = try Env.parse(contents, path: ".env", process: [:])
        #expect(env.string("PLAIN") == "hello world")
        #expect(env.string("COMMENTED") == "value")
        #expect(env.string("HASH") == "pass#word")
        #expect(env.string("DOUBLE") == "a\nb\tc\"d\\e")
        #expect(env.string("SINGLE") == #"a\nb ${PLAIN} # not a comment"#)
        #expect(env.string("MULTI") == "line one\nline two")
        #expect(env.string("CRLF") == "windows")
    }

    @Test("replaces ${NAME} in unquoted and double-quoted values with an earlier .env value or a process value, and with an empty string when NAME is unknown")
    func replacesNameInUnquotedAndDoubleQuotedValuesWithAnEarlierEnvV() async throws {
        let contents = """
        HOST=localhost
        URL=http://${HOST}:${PORT}/
        QUOTED="${HOST} and ${MISSING}!"
        SINGLE='${HOST}'
        ESCAPED="\\${HOST}"
        """
        let env = try Env.parse(contents, path: ".env", process: ["PORT": "8080"])
        #expect(env.string("URL") == "http://localhost:8080/")
        #expect(env.string("QUOTED") == "localhost and !")
        #expect(env.string("SINGLE") == "${HOST}")
        #expect(env.string("ESCAPED") == "${HOST}")
    }

    @Test("uses the process value when a key is in the process environment and in the file")
    func usesTheProcessValueWhenAKeyIsInTheProcessEnvironmentAndInThe() async throws {
        let contents = """
        APP_ENV=local
        APP_URL=http://${APP_ENV}.test
        FILE_ONLY=file
        """
        let env = try Env.parse(contents, path: ".env", process: ["APP_ENV": "production", "OTHER": "x"])
        #expect(env.string("APP_ENV") == "production")
        #expect(env.string("APP_URL") == "http://production.test")
        #expect(env.string("FILE_ONLY") == "file")
        #expect(env.string("OTHER") == "x")
    }

    @Test("rejects a line without = or with an unterminated quote with EnvFileError that gives the path and the line number")
    func rejectsALineWithoutOrWithAnUnterminatedQuoteWithEnvfileerror() async throws {
        let missingEquals = "A=1\n\nNOT_A_PAIR\n"
        let error1 = #expect(throws: EnvFileError.self) {
            try Env.parse(missingEquals, path: "/app/.env", process: [:])
        }
        #expect(error1?.path == "/app/.env")
        #expect(error1?.line == 3)

        let unterminated = "A=1\nB=\"open\nstill open\nC=3\n"
        let error2 = #expect(throws: EnvFileError.self) {
            try Env.parse(unterminated, path: "/app/.env", process: [:])
        }
        #expect(error2?.path == "/app/.env")
        #expect(error2?.line == 2)

        let unterminatedSingle = "X='abc"
        let error3 = #expect(throws: EnvFileError.self) {
            try Env.parse(unterminatedSingle, path: ".env", process: [:])
        }
        #expect(error3?.line == 1)
    }
}

@Suite("env.load")
struct LoadContract {
    private func temporaryPath() -> String {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("laraswift-env-\(UUID().uuidString).env").path
    }

    @Test("gives the same result as parse(_:path:process:) with the file contents")
    func givesTheSameResultAsParsePathProcessWithTheFileContents() async throws {
        let path = temporaryPath()
        let contents = "APP_NAME=\"My App\"\nDEBUG=true\nURL=http://${HOST}\n"
        try contents.write(toFile: path, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(atPath: path) }

        let process = ["HOST": "example.com"]
        let loaded = try Env.load(path: path, process: process)
        let parsed = try Env.parse(contents, path: path, process: process)
        #expect(loaded == parsed)
        #expect(loaded.string("APP_NAME") == "My App")
        #expect(loaded.string("URL") == "http://example.com")

        try "BAD LINE".write(toFile: path, atomically: true, encoding: .utf8)
        let error = #expect(throws: EnvFileError.self) {
            try Env.load(path: path, process: [:])
        }
        #expect(error?.path == path)
        #expect(error?.line == 1)
    }

    @Test("returns only the process values when the file does not exist")
    func returnsOnlyTheProcessValuesWhenTheFileDoesNotExist() async throws {
        let process = ["APP_ENV": "testing"]
        let env = try Env.load(path: temporaryPath(), process: process)
        #expect(env == Env(process))
    }
}

@Suite("env.string")
struct StringContract {
    @Test("returns nil for a missing key and for the values null and (null)")
    func returnsNilForAMissingKeyAndForTheValuesNullAndNull() async throws {
        let env = Env(["A": "null", "B": "(null)", "C": "NULL"])
        #expect(env.string("MISSING") == nil)
        #expect(env.string("A") == nil)
        #expect(env.string("B") == nil)
        #expect(env.string("C") == nil)
    }

    @Test("returns an empty string for the values empty and (empty)")
    func returnsAnEmptyStringForTheValuesEmptyAndEmpty() async throws {
        let env = Env(["A": "empty", "B": "(empty)", "C": "Empty"])
        #expect(env.string("A") == "")
        #expect(env.string("B") == "")
        #expect(env.string("C") == "")
    }
}

@Suite("env.int")
struct IntContract {
    @Test("returns nil for a missing or empty key")
    func returnsNilForAMissingOrEmptyKey() async throws {
        let env = Env(["EMPTY": "", "NULL": "null", "PORT": "8080", "NEG": "-3"])
        #expect(try env.int("MISSING") == nil)
        #expect(try env.int("EMPTY") == nil)
        #expect(try env.int("NULL") == nil)
        #expect(try env.int("PORT") == 8080)
        #expect(try env.int("NEG") == -3)
    }

    @Test("rejects a value that is not a whole number with EnvValueError (expected: \"integer\")")
    func rejectsAValueThatIsNotAWholeNumberWithEnvvalueerrorExpectedI() async throws {
        let env = Env(["PORT": "80a", "FLOAT": "1.5"])
        #expect(throws: EnvValueError(key: "PORT", value: "80a", expected: "integer")) {
            try env.int("PORT")
        }
        #expect(throws: EnvValueError(key: "FLOAT", value: "1.5", expected: "integer")) {
            try env.int("FLOAT")
        }
    }
}

@Suite("env.bool")
struct BoolContract {
    @Test("returns true for true, (true), 1, yes and on, and false for false, (false), 0, no and off, with any letter case")
    func returnsTrueForTrueTrue1YesAndOnAndFalseForFalseFalse0NoAndOf() async throws {
        let trueValues = ["true", "(true)", "1", "yes", "on", "TRUE", "(True)", "Yes", "ON"]
        let falseValues = ["false", "(false)", "0", "no", "off", "FALSE", "(FALSE)", "No", "Off"]
        for value in trueValues {
            #expect(try Env(["K": value]).bool("K") == true, "\(value)")
        }
        for value in falseValues {
            #expect(try Env(["K": value]).bool("K") == false, "\(value)")
        }
    }

    @Test("returns nil for a missing or empty key")
    func returnsNilForAMissingOrEmptyKey() async throws {
        let env = Env(["EMPTY": "", "NULL": "(null)"])
        #expect(try env.bool("MISSING") == nil)
        #expect(try env.bool("EMPTY") == nil)
        #expect(try env.bool("NULL") == nil)
    }

    @Test("rejects other values with EnvValueError (expected: \"boolean\")")
    func rejectsOtherValuesWithEnvvalueerrorExpectedBoolean() async throws {
        let env = Env(["DEBUG": "maybe", "TWO": "2"])
        #expect(throws: EnvValueError(key: "DEBUG", value: "maybe", expected: "boolean")) {
            try env.bool("DEBUG")
        }
        #expect(throws: EnvValueError(key: "TWO", value: "2", expected: "boolean")) {
            try env.bool("TWO")
        }
    }
}

@Suite("env.list")
struct ListContract {
    @Test("splits on commas, trims each item and drops empty items")
    func splitsOnCommasTrimsEachItemAndDropsEmptyItems() async throws {
        let env = Env(["HOSTS": " a.test, b.test ,,c.test, ", "EMPTY": "", "ONE": "solo"])
        #expect(env.list("HOSTS") == ["a.test", "b.test", "c.test"])
        #expect(env.list("EMPTY") == [])
        #expect(env.list("ONE") == ["solo"])
    }

    @Test("returns nil for a missing key")
    func returnsNilForAMissingKey() async throws {
        let env = Env(["OTHER": "x"])
        #expect(env.list("MISSING") == nil)
    }
}
