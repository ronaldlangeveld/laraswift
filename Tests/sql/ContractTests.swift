// Contract tests for sql.

import Foundation
import Testing
@testable import LaraswiftSql

private func date(_ micros: Int64) -> Date {
    Date(timeIntervalSince1970: Double(micros) / 1_000_000)
}

private func micros(_ date: Date) -> Int64 {
    Int64((date.timeIntervalSince1970 * 1_000_000).rounded())
}

@Suite("sql.sqlValueSelf")
struct SqlValueSelfContract {
    @Test("returns the value unchanged")
    func returnsTheValueUnchanged() async throws {
        #expect(SQLValue.null.sqlValue == .null)
        #expect(SQLValue.json("{}").sqlValue == .json("{}"))
        #expect(SQLValue.bytes([1, 2]).sqlValue == .bytes([1, 2]))
    }
}

@Suite("sql.sqlValueInt")
struct SqlValueIntContract {
    @Test("returns .int(value) (the implementation adds the SQLConvertible conformance)")
    func returnsIntValueTheImplementationAddsTheSqlconvertibleConform() async throws {
        let convertible: any SQLConvertible = 42
        #expect(convertible.sqlValue == .int(42))
        #expect((-7).sqlValue == .int(-7))
    }
}

@Suite("sql.sqlValueString")
struct SqlValueStringContract {
    @Test("returns .string(value)")
    func returnsStringValue() async throws {
        #expect("abc".sqlValue == .string("abc"))
    }
}

@Suite("sql.sqlValueBool")
struct SqlValueBoolContract {
    @Test("returns .bool(value)")
    func returnsBoolValue() async throws {
        #expect(true.sqlValue == .bool(true))
        #expect(false.sqlValue == .bool(false))
    }
}

@Suite("sql.sqlValueDouble")
struct SqlValueDoubleContract {
    @Test("returns .double(value)")
    func returnsDoubleValue() async throws {
        #expect(1.5.sqlValue == .double(1.5))
    }
}

@Suite("sql.sqlValueDate")
struct SqlValueDateContract {
    @Test("returns .date(value)")
    func returnsDateValue() async throws {
        let now = Date(timeIntervalSince1970: 1_000)
        #expect(now.sqlValue == .date(now))
    }
}

@Suite("sql.sqlValueUUID")
struct SqlValueUUIDContract {
    @Test("returns .uuid(value)")
    func returnsUuidValue() async throws {
        let id = UUID()
        #expect(id.sqlValue == .uuid(id))
    }
}

@Suite("sql.sqlValueDecimal")
struct SqlValueDecimalContract {
    @Test("returns .decimal(value)")
    func returnsDecimalValue() async throws {
        let price = Decimal(string: "12.50")!
        #expect(price.sqlValue == .decimal(price))
    }
}

@Suite("sql.placeholder")
struct PlaceholderContract {
    @Test("returns \"$1\", \"$2\" … for postgres")
    func returns12ForPostgres() async throws {
        #expect(SQLDialect.postgres.placeholder(1) == "$1")
        #expect(SQLDialect.postgres.placeholder(12) == "$12")
    }

    @Test("returns \"?\" for sqlite")
    func returnsForSqlite() async throws {
        #expect(SQLDialect.sqlite.placeholder(1) == "?")
        #expect(SQLDialect.sqlite.placeholder(5) == "?")
    }
}

@Suite("sql.quote")
struct QuoteContract {
    @Test("quotes each dot-separated part with double quotes: users.email → \"users\".\"email\"")
    func quotesEachDotSeparatedPartWithDoubleQuotesUsersEmailUsersEma() async throws {
        #expect(SQLDialect.sqlite.quote("users.email") == "\"users\".\"email\"")
        #expect(SQLDialect.postgres.quote("email") == "\"email\"")
    }

    @Test("doubles a double quote inside a name")
    func doublesADoubleQuoteInsideAName() async throws {
        #expect(SQLDialect.postgres.quote("a\"b") == "\"a\"\"b\"")
    }

    @Test("leaves * unquoted (users.* → \"users\".*)")
    func leavesUnquotedUsersUsers() async throws {
        #expect(SQLDialect.sqlite.quote("users.*") == "\"users\".*")
        #expect(SQLDialect.sqlite.quote("*") == "*")
    }

    @Test("keeps an alias: \"name as n\" (any case of AS) → \"name\" AS \"n\"")
    func keepsAnAliasNameAsNAnyCaseOfAsNameAsN() async throws {
        #expect(SQLDialect.sqlite.quote("name as n") == "\"name\" AS \"n\"")
        #expect(SQLDialect.sqlite.quote("users.name AS n") == "\"users\".\"name\" AS \"n\"")
        #expect(SQLDialect.postgres.quote("name As n") == "\"name\" AS \"n\"")
    }
}

@Suite("sql.compile")
struct CompileContract {
    @Test("replaces each ? with placeholder(n) in order, but not a ? inside a quoted string or a quoted name")
    func replacesEachWithPlaceholderNInOrderButNotAInsideAQuotedStrin() async throws {
        let statement = SQLStatement(
            sql: "select * from t where a = ? and b = 'x?y' and \"c?\" = ? and d = 'it''s ?' and e = ?",
            bindings: [.int(1), .int(2), .int(3)])
        let postgres = try SQLDialect.postgres.compile(statement)
        #expect(postgres.sql == "select * from t where a = $1 and b = 'x?y' and \"c?\" = $2 and d = 'it''s ?' and e = $3")
        let sqlite = try SQLDialect.sqlite.compile(statement)
        #expect(sqlite.sql == statement.sql)
        let escaped = SQLStatement(sql: "select \"a\"\"?\", ?", bindings: [.int(1)])
        #expect(try SQLDialect.postgres.compile(escaped).sql == "select \"a\"\"?\", $1")
    }

    @Test("throws SQLError.bindingCount when the number of ? differs from the number of bindings")
    func throwsSqlerrorBindingcountWhenTheNumberOfDiffersFromTheNumbe() async throws {
        let few = SQLStatement(sql: "select ? , ?", bindings: [.int(1)])
        #expect(throws: SQLError.bindingCount(expected: 2, actual: 1)) { try SQLDialect.postgres.compile(few) }
        let many = SQLStatement(sql: "select 'a?'", bindings: [.int(1)])
        #expect(throws: SQLError.bindingCount(expected: 0, actual: 1)) { try SQLDialect.sqlite.compile(many) }
    }

    @Test("on sqlite stores values as: date → ISO 8601 UTC text with 6 fraction digits (2026-12-13T10:00:00.000000Z), uuid → lowercase text, decimal → text, bool → int 0 or 1, json → text")
    func onSqliteStoresValuesAsDateIso8601UtcTextWith6FractionDigits2() async throws {
        let when = Date(timeIntervalSince1970: 1_797_156_000)  // 2026-12-13T10:00:00Z
        let id = UUID(uuidString: "ABCDEF01-2345-6789-ABCD-EF0123456789")!
        let statement = SQLStatement(
            sql: "insert into t values (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
            bindings: [
                .date(when), .uuid(id), .decimal(Decimal(string: "12.50")!), .bool(true), .bool(false),
                .json("{\"a\":1}"), .int(5), .double(1.5), .string("s"), .bytes([1]),
            ])
        let compiled = try SQLDialect.sqlite.compile(statement)
        #expect(compiled.bindings == [
            .string("2026-12-13T10:00:00.000000Z"), .string("abcdef01-2345-6789-abcd-ef0123456789"),
            .string("12.5"), .int(1), .int(0), .string("{\"a\":1}"), .int(5), .double(1.5), .string("s"), .bytes([1]),
        ])
        let fractional = try SQLDialect.sqlite.compile(SQLStatement(sql: "?", bindings: [.date(date(1_797_156_000_123_456))]))
        #expect(fractional.bindings == [.string("2026-12-13T10:00:00.123456Z")])
        let early = try SQLDialect.sqlite.compile(SQLStatement(sql: "?", bindings: [.date(Date(timeIntervalSince1970: -1.5))]))
        #expect(early.bindings == [.string("1969-12-31T23:59:58.500000Z")])
    }

    @Test("on postgres keeps every value unchanged")
    func onPostgresKeepsEveryValueUnchanged() async throws {
        let values: [SQLValue] = [
            .date(Date(timeIntervalSince1970: 5)), .uuid(UUID()), .decimal(Decimal(3)), .bool(true), .json("[]"), .null,
            .bytes([9]),
        ]
        let sql = values.map { _ in "?" }.joined(separator: ",")
        let compiled = try SQLDialect.postgres.compile(SQLStatement(sql: sql, bindings: values))
        #expect(compiled.bindings == values)
        #expect(compiled.sql == "$1,$2,$3,$4,$5,$6,$7")
    }
}

@Suite("sql.beginTransaction")
struct BeginTransactionContract {
    @Test("returns \"BEGIN\" for postgres and \"BEGIN IMMEDIATE\" for sqlite, so a SQLite transaction takes the write lock at once")
    func returnsBeginForPostgresAndBeginImmediateForSqliteSoASqliteTr() async throws {
        #expect(SQLDialect.postgres.beginTransaction == "BEGIN")
        #expect(SQLDialect.sqlite.beginTransaction == "BEGIN IMMEDIATE")
    }
}

@Suite("sql.makeRow")
struct MakeRowContract {
    @Test("keeps the columns and values in the given order")
    func keepsTheColumnsAndValuesInTheGivenOrder() async throws {
        let row = SQLRow(columns: ["b", "a", "c"], values: [.int(2), .int(1), .null])
        #expect(row.columns == ["b", "a", "c"])
        #expect(row.value("b") == .int(2))
        #expect(row.value("a") == .int(1))
        #expect(row.value("c") == SQLValue.null)
        #expect(row == SQLRow(columns: ["b", "a", "c"], values: [.int(2), .int(1), .null]))
    }
}

@Suite("sql.rowColumns")
struct RowColumnsContract {
    @Test("returns the names as the driver gave them")
    func returnsTheNamesAsTheDriverGaveThem() async throws {
        let row = SQLRow(columns: ["ID", "Created_At", "created_at"], values: [.int(1), .int(2), .int(3)])
        #expect(row.columns == ["ID", "Created_At", "created_at"])
    }
}

@Suite("sql.rowValue")
struct RowValueContract {
    @Test("returns the value of the first column with exactly this name")
    func returnsTheValueOfTheFirstColumnWithExactlyThisName() async throws {
        let row = SQLRow(columns: ["id", "ID", "id"], values: [.int(1), .int(2), .int(3)])
        #expect(row.value("id") == .int(1))
        #expect(row.value("ID") == .int(2))
    }

    @Test("returns nil for an unknown column")
    func returnsNilForAnUnknownColumn() async throws {
        let row = SQLRow(columns: ["id"], values: [.int(1)])
        #expect(row.value("name") == nil)
        #expect(row.value("Id") == nil)
    }
}

private struct Address: Codable, Equatable {
    var city: String
    var zipCode: String
}

private enum Role: String, Codable, Equatable {
    case admin, member
}

private struct Everything: Codable, Equatable {
    var id: Int
    var userName: String
    var isActive: Bool
    var score: Double
    var createdAt: Date
    var publicId: UUID
    var price: Decimal
}

private struct WithJSON: Codable, Equatable {
    var homeAddress: Address
    var tags: [String]
    var settings: [String: Int]
    var role: Role
}

private struct WithOptionals: Codable, Equatable {
    var id: Int
    var nickName: String?
    var deletedAt: Date?
}

@Suite("sql.decodeRow")
struct DecodeRowContract {
    private struct Post: Decodable, Equatable {
        var id: Int
        var createdAt: Date
        var userID: Int
    }

    @Test("maps snake_case columns to camelCase properties (created_at → createdAt)")
    func mapsSnakeCaseColumnsToCamelcasePropertiesCreatedAtCreatedat() async throws {
        let when = Date(timeIntervalSince1970: 100)
        let row = SQLRow(columns: ["id", "created_at", "user_id"], values: [.int(1), .date(when), .int(7)])
        let post = try row.decode(Post.self)
        #expect(post == Post(id: 1, createdAt: when, userID: 7))
    }

    @Test("decodes Date from date, from ISO 8601 text with or without fractions, from \"YYYY-MM-DD HH:MM:SS\" and \"YYYY-MM-DD\" text (UTC), and from int or double Unix seconds")
    func decodesDateFromDateFromIso8601TextWithOrWithoutFractionsFrom() async throws {
        struct D: Decodable { var at: Date }
        func decode(_ value: SQLValue) throws -> Date {
            try SQLRow(columns: ["at"], values: [value]).decode(D.self).at
        }
        let base = Date(timeIntervalSince1970: 1_797_156_000)  // 2026-12-13T10:00:00Z
        #expect(try decode(.date(base)) == base)
        #expect(try decode(.string("2026-12-13T10:00:00Z")) == base)
        #expect(try decode(.string("2026-12-13T10:00:00.000000Z")) == base)
        #expect(micros(try decode(.string("2026-12-13T10:00:00.123456Z"))) == 1_797_156_000_123_456)
        #expect(micros(try decode(.string("2026-12-13T10:00:00.5Z"))) == 1_797_156_000_500_000)
        #expect(try decode(.string("2026-12-13 10:00:00")) == base)
        #expect(try decode(.string("2026-12-13T10:00:00")) == base)
        #expect(try decode(.string("2026-12-13T12:00:00+02:00")) == base)
        #expect(try decode(.string("2026-12-13")) == Date(timeIntervalSince1970: 1_797_120_000))
        #expect(try decode(.int(1_797_156_000)) == base)
        #expect(try decode(.double(1_797_156_000.5)) == Date(timeIntervalSince1970: 1_797_156_000.5))
        #expect(throws: SQLError.self) { try decode(.string("not a date")) }
        #expect(throws: SQLError.self) { try decode(.bool(true)) }
    }

    @Test("decodes UUID from uuid or text, Decimal from decimal, text, int or double, Bool from bool or int 0/1, and Int from int")
    func decodesUuidFromUuidOrTextDecimalFromDecimalTextIntOrDoubleBo() async throws {
        let id = UUID()
        let price = Decimal(string: "19.99")!
        func row(_ id: SQLValue, _ price: SQLValue, _ active: SQLValue, _ count: SQLValue) -> SQLRow {
            SQLRow(
                columns: ["id", "user_name", "is_active", "score", "created_at", "public_id", "price"],
                values: [count, .string("ann"), active, .double(2.5), .int(0), id, price])
        }
        let fromNative = try row(.uuid(id), .decimal(price), .bool(true), .int(9)).decode(Everything.self)
        #expect(fromNative == Everything(
            id: 9, userName: "ann", isActive: true, score: 2.5, createdAt: Date(timeIntervalSince1970: 0), publicId: id,
            price: price))
        let fromText = try row(.string(id.uuidString.lowercased()), .string("19.99"), .int(0), .int(9)).decode(Everything.self)
        #expect(fromText.publicId == id)
        #expect(fromText.price == price)
        #expect(fromText.isActive == false)
        #expect(try row(.uuid(id), .int(20), .int(1), .int(9)).decode(Everything.self).price == Decimal(20))
        #expect(try row(.uuid(id), .double(0.5), .int(1), .int(9)).decode(Everything.self).price == Decimal(string: "0.5")!)
        #expect(try row(.uuid(id), .decimal(price), .int(1), .int(9)).decode(Everything.self).isActive == true)
        // Wrong kinds and out-of-range values throw.
        #expect(throws: SQLError.self) { try row(.uuid(id), .decimal(price), .int(2), .int(9)).decode(Everything.self) }
        #expect(throws: SQLError.self) { try row(.uuid(id), .decimal(price), .bool(true), .string("9")).decode(Everything.self) }
        #expect(throws: SQLError.self) { try row(.string("nope"), .decimal(price), .bool(true), .int(9)).decode(Everything.self) }
        #expect(throws: SQLError.self) { try row(.uuid(id), .string("12abc"), .bool(true), .int(9)).decode(Everything.self) }
    }

    @Test("decodes a nested Decodable, array or dictionary property from json or JSON text")
    func decodesANestedDecodableArrayOrDictionaryPropertyFromJsonOrJs() async throws {
        let columns = ["home_address", "tags", "settings", "role"]
        let fromJSON = try SQLRow(columns: columns, values: [
            .json("{\"city\":\"Paris\",\"zipCode\":\"75001\"}"), .json("[\"a\",\"b\"]"), .json("{\"x\":1}"), .string("admin"),
        ]).decode(WithJSON.self)
        #expect(fromJSON == WithJSON(
            homeAddress: Address(city: "Paris", zipCode: "75001"), tags: ["a", "b"], settings: ["x": 1], role: .admin))
        let fromText = try SQLRow(columns: columns, values: [
            .string("{\"city\":\"Rome\",\"zipCode\":\"00100\"}"), .string("[]"), .string("{}"), .json("\"member\""),
        ]).decode(WithJSON.self)
        #expect(fromText.homeAddress.city == "Rome")
        #expect(fromText.tags == [])
        #expect(fromText.settings == [:])
        #expect(fromText.role == .member)
        #expect(throws: SQLError.self) {
            try SQLRow(columns: columns, values: [.string("oops"), .string("[]"), .string("{}"), .string("admin")])
                .decode(WithJSON.self)
        }
    }

    @Test("gives nil for an optional property whose column is null or missing, and throws SQLError.decoding(column:message:) for a non-optional one or a value of the wrong kind")
    func givesNilForAnOptionalPropertyWhoseColumnIsNullOrMissingAndTh() async throws {
        let nulls = try SQLRow(columns: ["id", "nick_name", "deleted_at"], values: [.int(1), .null, .null])
            .decode(WithOptionals.self)
        #expect(nulls == WithOptionals(id: 1, nickName: nil, deletedAt: nil))
        let missing = try SQLRow(columns: ["id"], values: [.int(1)]).decode(WithOptionals.self)
        #expect(missing == WithOptionals(id: 1, nickName: nil, deletedAt: nil))
        let present = try SQLRow(columns: ["id", "nick_name"], values: [.int(1), .string("x")]).decode(WithOptionals.self)
        #expect(present.nickName == "x")

        // Non-optional: null and missing.
        do {
            _ = try SQLRow(columns: ["id"], values: [.null]).decode(WithOptionals.self)
            Issue.record("expected an error")
        } catch let error as SQLError {
            guard case .decoding(let column, _) = error else { Issue.record("wrong error \(error)"); return }
            #expect(column == "id")
        }
        do {
            _ = try SQLRow(columns: [], values: []).decode(WithOptionals.self)
            Issue.record("expected an error")
        } catch let error as SQLError {
            guard case .decoding(let column, _) = error else { Issue.record("wrong error \(error)"); return }
            #expect(column == "id")
        }
        // Wrong kind.
        do {
            _ = try SQLRow(columns: ["id", "nick_name"], values: [.string("one"), .null]).decode(WithOptionals.self)
            Issue.record("expected an error")
        } catch let error as SQLError {
            guard case .decoding(let column, let message) = error else { Issue.record("wrong error \(error)"); return }
            #expect(column == "id")
            #expect(!message.isEmpty)
        }
        // A wrong kind in an optional property is an error as well.
        #expect(throws: SQLError.self) {
            try SQLRow(columns: ["id", "nick_name"], values: [.int(1), .int(5)]).decode(WithOptionals.self)
        }
        // A row is a keyed container, not a single value.
        #expect(throws: SQLError.self) { try SQLRow(columns: ["a"], values: [.int(1)]).decode(Int.self) }
    }
}

@Suite("sql.encodeColumns")
struct EncodeColumnsContract {
    @Test("maps camelCase properties to snake_case column names")
    func mapsCamelcasePropertiesToSnakeCaseColumnNames() async throws {
        struct M: Encodable {
            var userName = "a"
            var createdAt = 1
            var publicID = 2
            var id = 3
        }
        let columns = try encodeColumns(M())
        #expect(Set(columns.keys) == ["user_name", "created_at", "public_id", "id"])
    }

    @Test("encodes a nil optional property as .null and keeps its column (it does not drop the key)")
    func encodesANilOptionalPropertyAsNullAndKeepsItsColumnItDoesNotD() async throws {
        let columns = try encodeColumns(WithOptionals(id: 1, nickName: nil, deletedAt: nil))
        #expect(columns["nick_name"] == SQLValue.null)
        #expect(columns["deleted_at"] == SQLValue.null)
        #expect(columns.count == 3)
        let filled = try encodeColumns(WithOptionals(id: 1, nickName: "n", deletedAt: Date(timeIntervalSince1970: 3)))
        #expect(filled["nick_name"] == .string("n"))
        #expect(filled["deleted_at"] == .date(Date(timeIntervalSince1970: 3)))

        struct Optionals: Encodable {
            var a: Int8?
            var b: UInt16?
            var c: Float?
            var d: Bool?
            var e: [String]?
            var f: Address?
        }
        let all = try encodeColumns(Optionals())
        #expect(all.count == 6)
        #expect(all.values.allSatisfy { $0 == .null })
    }

    @Test("encodes Int and the other integer types as .int, Double and Float as .double, String, Bool, Date, UUID and Decimal as their cases")
    func encodesIntAndTheOtherIntegerTypesAsIntDoubleAndFloatAsDouble() async throws {
        struct Types: Encodable {
            var a: Int = 1
            var b: Int8 = 2
            var c: Int16 = 3
            var d: Int32 = 4
            var e: Int64 = 5
            var f: UInt = 6
            var g: UInt8 = 7
            var h: UInt16 = 8
            var i: UInt32 = 9
            var j: UInt64 = 10
            var k: Double = 1.5
            var l: Float = 2.5
            var m: String = "s"
            var n: Bool = true
            var o: Date = Date(timeIntervalSince1970: 7)
            var p: UUID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
            var q: Decimal = Decimal(string: "3.25")!
            var role: Role = .admin
        }
        let columns = try encodeColumns(Types())
        #expect(columns["a"] == .int(1))
        #expect(columns["b"] == .int(2))
        #expect(columns["c"] == .int(3))
        #expect(columns["d"] == .int(4))
        #expect(columns["e"] == .int(5))
        #expect(columns["f"] == .int(6))
        #expect(columns["g"] == .int(7))
        #expect(columns["h"] == .int(8))
        #expect(columns["i"] == .int(9))
        #expect(columns["j"] == .int(10))
        #expect(columns["k"] == .double(1.5))
        #expect(columns["l"] == .double(2.5))
        #expect(columns["m"] == .string("s"))
        #expect(columns["n"] == .bool(true))
        #expect(columns["o"] == .date(Date(timeIntervalSince1970: 7)))
        #expect(columns["p"] == .uuid(UUID(uuidString: "00000000-0000-0000-0000-000000000001")!))
        #expect(columns["q"] == .decimal(Decimal(string: "3.25")!))
        #expect(columns["role"] == .string("admin"))
        struct Huge: Encodable { var big: UInt64 = .max }
        #expect(throws: SQLError.self) { try encodeColumns(Huge()) }
    }

    @Test("encodes a nested struct, array or dictionary as .json with its JSON text")
    func encodesANestedStructArrayOrDictionaryAsJsonWithItsJsonText() async throws {
        let value = WithJSON(
            homeAddress: Address(city: "Paris", zipCode: "75001"), tags: ["a", "b"], settings: ["x": 1], role: .member)
        let columns = try encodeColumns(value)
        #expect(columns["home_address"] == .json("{\"city\":\"Paris\",\"zipCode\":\"75001\"}"))
        #expect(columns["tags"] == .json("[\"a\",\"b\"]"))
        #expect(columns["settings"] == .json("{\"x\":1}"))
        #expect(columns["role"] == .string("member"))
        // The encoded columns decode back to the same value.
        let names = Array(columns.keys)
        let row = SQLRow(columns: names, values: names.map { columns[$0]! })
        #expect(try row.decode(WithJSON.self) == value)
    }

    @Test("throws SQLError.encoding when the value is not a keyed container (for example a plain Int)")
    func throwsSqlerrorEncodingWhenTheValueIsNotAKeyedContainerForExa() async throws {
        #expect(throws: SQLError.self) { try encodeColumns(5) }
        do {
            _ = try encodeColumns([1, 2])
            Issue.record("expected an error")
        } catch {
            guard case .encoding = error else { Issue.record("wrong error \(error)"); return }
        }
        do {
            _ = try encodeColumns("text")
            Issue.record("expected an error")
        } catch {
            guard case .encoding = error else { Issue.record("wrong error \(error)"); return }
        }
    }
}

@Suite("sql invariants")
struct Invariants {
    @Test("A Date that compile stores on either dialect and decode reads back equals the original to the microsecond.")
    func aDateThatCompileStoresOnEitherDialectAndDecodeReadsBackEqual() async throws {
        struct D: Decodable { var at: Date }
        let samples: [Date] = [
            Date(timeIntervalSince1970: 0),
            Date(timeIntervalSince1970: 1_797_156_000.123456),
            date(1_797_156_000_000_001),
            date(1_797_156_059_999_999),
            date(-1),
            date(-86_400_000_000),
            Date(timeIntervalSince1970: 951_782_400.654321),  // 2000-02-29
            Date(timeIntervalSince1970: 4_102_444_800),  // 2100-01-01
            Date(timeIntervalSinceReferenceDate: 800_000_000.987654),
        ]
        for sample in samples {
            for dialect in [SQLDialect.sqlite, SQLDialect.postgres] {
                let stored = try dialect.compile(SQLStatement(sql: "?", bindings: [.date(sample)])).bindings[0]
                let back = try SQLRow(columns: ["at"], values: [stored]).decode(D.self).at
                #expect(micros(back) == micros(sample), "dialect \(dialect) sample \(sample.timeIntervalSince1970)")
            }
        }
    }

    @Test("compile never changes a ? inside a quoted string literal or a quoted name.")
    func compileNeverChangesAInsideAQuotedStringLiteralOrAQuotedName() async throws {
        let sql = "select '?', \"?\", 'a''?b', \"x\"\"?\" from \"t?\" where c = '??'"
        for dialect in [SQLDialect.sqlite, SQLDialect.postgres] {
            let compiled = try dialect.compile(SQLStatement(sql: sql, bindings: []))
            #expect(compiled.sql == sql)
        }
    }

    @Test("sql does no I/O.")
    func sqlDoesNoIO() async throws {
        // The module has no I/O API: compile and decode are pure, so the same input gives the same output.
        let statement = SQLStatement(sql: "a = ? and b = ?", bindings: [.int(1), .string("x")])
        #expect(try SQLDialect.postgres.compile(statement) == SQLDialect.postgres.compile(statement))
        let row = SQLRow(columns: ["id", "nick_name", "deleted_at"], values: [.int(1), .null, .null])
        #expect(try row.decode(WithOptionals.self) == row.decode(WithOptionals.self))
    }
}
