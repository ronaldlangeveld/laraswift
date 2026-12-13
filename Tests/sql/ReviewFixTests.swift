// Regression tests for the review findings R-009, R-013 and R-014.

import Foundation
import Testing
@testable import LaraswiftSql

@Suite("sql.reviewFixes.scanner")
struct ScannerReviewFixes {
    private func compile(_ dialect: SQLDialect, _ sql: String, _ count: Int = 1) throws -> String {
        try dialect.compile(SQLStatement(sql: sql, bindings: Array(repeating: .int(1), count: count))).sql
    }

    @Test("an apostrophe in a -- comment does not hide a later ?")
    func lineComment() throws {
        #expect(try compile(.postgres, "SELECT 1 -- don't\nWHERE id = ?") == "SELECT 1 -- don't\nWHERE id = $1")
        #expect(try compile(.sqlite, "SELECT 1 -- don't\nWHERE id = ?") == "SELECT 1 -- don't\nWHERE id = ?")
    }

    @Test("a ? in a -- comment is not a placeholder")
    func questionInLineComment() throws {
        #expect(try compile(.sqlite, "SELECT ? -- really?\n, ?", 2) == "SELECT ? -- really?\n, ?")
        #expect(try compile(.postgres, "SELECT ? -- really?\n, ?", 2) == "SELECT $1 -- really?\n, $2")
    }

    @Test("a comment with an apostrophe or a ? in /* */ is skipped")
    func blockComment() throws {
        #expect(try compile(.sqlite, "SELECT /* it's ? */ ?") == "SELECT /* it's ? */ ?")
        #expect(try compile(.postgres, "SELECT /* it's ? */ ?") == "SELECT /* it's ? */ $1")
    }

    @Test("Postgres block comments nest, SQLite block comments do not")
    func nestedBlockComment() throws {
        #expect(try compile(.postgres, "SELECT /* a /* ? */ ? */ ?") == "SELECT /* a /* ? */ ? */ $1")
        #expect(try compile(.sqlite, "SELECT /* a /* ? */ ?", 1) == "SELECT /* a /* ? */ ?")
    }

    @Test("a ? in a Postgres E'' string with a backslash escape stays")
    func escapeString() throws {
        #expect(try compile(.postgres, "SELECT E'it\\'s ?' , ?") == "SELECT E'it\\'s ?' , $1")
        #expect(try compile(.postgres, "SELECT e'a\\\\' , ?") == "SELECT e'a\\\\' , $1")
    }

    @Test("a backslash is no escape in a normal string or on SQLite")
    func backslashIsPlain() throws {
        #expect(try compile(.postgres, "SELECT 'a\\' , ?") == "SELECT 'a\\' , $1")
        #expect(try compile(.sqlite, "SELECT E'a\\' , ?") == "SELECT E'a\\' , ?")
        // The E belongs to a longer name here, so the string is a normal string.
        #expect(try compile(.postgres, "SELECT name'a\\' , ?") == "SELECT name'a\\' , $1")
    }

    @Test("a ? in a Postgres dollar-quoted string stays")
    func dollarString() throws {
        #expect(try compile(.postgres, "SELECT $$what?$$, ?") == "SELECT $$what?$$, $1")
        #expect(try compile(.postgres, "SELECT $tag$a ? $$ b$tag$, ?") == "SELECT $tag$a ? $$ b$tag$, $1")
    }

    @Test("$1 is a parameter name, not a dollar quote")
    func dollarParameter() throws {
        #expect(try compile(.postgres, "SELECT $1, ?") == "SELECT $1, $1")
    }

    @Test("an unterminated comment or string hides the rest")
    func unterminated() throws {
        #expect(try compile(.postgres, "SELECT ? /* ?", 1) == "SELECT $1 /* ?")
        #expect(try compile(.postgres, "SELECT ?, $$ ?", 1) == "SELECT $1, $$ ?")
    }

    @Test("a doubled quote and a quoted name still work")
    func quotes() throws {
        #expect(try compile(.postgres, "SELECT 'a''?b', \"c?\", ?") == "SELECT 'a''?b', \"c?\", $1")
    }
}

@Suite("sql.reviewFixes.dates")
struct DateReviewFixes {
    @Test("a day that the month does not have is not a date")
    func impossibleDays() {
        #expect(SQLDateText.parse("2023-02-30") == nil)
        #expect(SQLDateText.parse("2023-02-29") == nil)
        #expect(SQLDateText.parse("2023-02-29 10:00:00") == nil)
        #expect(SQLDateText.parse("2023-04-31") == nil)
        #expect(SQLDateText.parse("2023-06-31T00:00:00Z") == nil)
        #expect(SQLDateText.parse("2023-11-31") == nil)
        #expect(SQLDateText.parse("1900-02-29") == nil)
    }

    @Test("a real last day and a leap day are dates")
    func realDays() {
        #expect(SQLDateText.parse("2024-02-29") == Date(timeIntervalSince1970: 1_709_164_800))
        #expect(SQLDateText.parse("2000-02-29") != nil)
        #expect(SQLDateText.parse("2023-02-28") != nil)
        #expect(SQLDateText.parse("2023-04-30") != nil)
        #expect(SQLDateText.parse("2023-12-31") != nil)
    }

    @Test("a decoded row rejects an impossible date with the column name")
    func rowRejectsImpossibleDate() {
        struct Post: Decodable { let publishedAt: Date }
        let row = SQLRow(columns: ["published_at"], values: [.string("2023-02-30")])
        #expect(throws: SQLError.self) { try row.decode(Post.self) }
        do {
            _ = try row.decode(Post.self)
        } catch {
            guard case .decoding(let column, _) = error else { Issue.record("wrong error \(error)"); return }
            #expect(column == "published_at")
        }
    }

    @Test("a date before year 1 is written in a form that parse reads, to the microsecond")
    func oldDatesRoundTrip() throws {
        for seconds in [-70_000_000_000.0, -62_167_219_200.0 - 1, -62_167_219_200.0, -62_135_596_800.0, -62_135_596_800.0 - 0.5] {
            let date = Date(timeIntervalSince1970: seconds)
            let text = SQLDateText.format(date)
            let back = try #require(SQLDateText.parse(text), "text \(text)")
            #expect(Int64((back.timeIntervalSince1970 * 1_000_000).rounded()) == Int64((seconds * 1_000_000).rounded()))
        }
        #expect(SQLDateText.format(Date(timeIntervalSince1970: -62_167_219_200.0 - 86_400)).hasPrefix("-0001-12-31"))
    }

    @Test("an old date survives compile on SQLite and decode")
    func oldDateThroughCompile() throws {
        struct Old: Decodable { let at: Date }
        let date = Date(timeIntervalSince1970: -70_000_000_000)
        let statement = try SQLDialect.sqlite.compile(SQLStatement(sql: "?", bindings: [.date(date)]))
        let row = SQLRow(columns: ["at"], values: [statement.bindings[0]])
        #expect(try row.decode(Old.self).at == date)
    }
}

@Suite("sql.reviewFixes.decodeErrors")
struct DecodeErrorReviewFixes {
    enum Status: String, Decodable { case active, archived }
    struct WithStatus: Decodable { let status: Status }
    enum Level: Int, Decodable { case low = 1, high = 2 }
    struct WithLevel: Decodable { let level: Level }
    struct Meta: Decodable { let a: Int }
    struct WithMeta: Decodable { let meta: Meta }
    struct WithOptionalLevel: Decodable { let level: Level? }

    private func failure<T: Decodable>(_ type: T.Type, _ row: SQLRow) -> (column: String, message: String)? {
        do {
            _ = try row.decode(type)
            return nil
        } catch {
            if case .decoding(let column, let message) = error { return (column, message) }
            return ("<other error>", "\(error)")
        }
    }

    @Test("an unknown String enum value names the column and is not called invalid JSON")
    func stringEnum() throws {
        let found = try #require(failure(WithStatus.self, SQLRow(columns: ["status"], values: [.string("deleted")])))
        #expect(found.column == "status")
        #expect(!found.message.contains("invalid JSON"))
        #expect(found.message.contains("deleted"))
    }

    @Test("an unknown Int enum value names the column")
    func intEnum() throws {
        let found = try #require(failure(WithLevel.self, SQLRow(columns: ["level"], values: [.int(9)])))
        #expect(found.column == "level")
    }

    @Test("an unknown enum value in an optional property names the column")
    func optionalEnum() throws {
        let found = try #require(failure(WithOptionalLevel.self, SQLRow(columns: ["level"], values: [.int(9)])))
        #expect(found.column == "level")
    }

    @Test("a known enum value still decodes")
    func knownEnum() throws {
        #expect(try SQLRow(columns: ["status"], values: [.string("active")]).decode(WithStatus.self).status == .active)
        #expect(try SQLRow(columns: ["level"], values: [.int(2)]).decode(WithLevel.self).level == .high)
    }

    @Test("JSON text that starts with { is still decoded as JSON, and a bad one names the column as invalid JSON")
    func jsonText() throws {
        #expect(try SQLRow(columns: ["meta"], values: [.string("{\"a\":1}")]).decode(WithMeta.self).meta.a == 1)
        let found = try #require(failure(WithMeta.self, SQLRow(columns: ["meta"], values: [.string("{\"a\":\"x\"}")])))
        #expect(found.column == "meta")
        #expect(found.message.contains("invalid JSON"))
    }

    @Test("plain text for a struct property names the column")
    func plainTextForStruct() throws {
        let found = try #require(failure(WithMeta.self, SQLRow(columns: ["meta"], values: [.string("hello")])))
        #expect(found.column == "meta")
        #expect(!found.message.contains("invalid JSON"))
    }
}
