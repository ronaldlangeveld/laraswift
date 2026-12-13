// Contract tests for postgres-driver.
// The URL and mapping tests always run. The integration tests need a real server:
// they run only when the environment variable DATABASE_TEST_URL is set.

import Foundation
import LaraswiftDatabase
import LaraswiftSql
import Logging
import PostgresNIO
import Testing
@testable import LaraswiftPostgresDriver

// MARK: - Helpers

private let testLogger = Logger(label: "laraswift.postgres-driver.tests", factory: { _ in SwiftLogNoOpLogHandler() })
private let integrationURL = ProcessInfo.processInfo.environment["DATABASE_TEST_URL"]
private let integrationEnabled = integrationURL != nil

private func parse(_ url: String) throws -> PostgresURL {
    try PostgresURL.parse(url)
}

private func expectConfigurationError(_ url: String, poolSize: Int = 1, sourceLocation: SourceLocation = #_sourceLocation) {
    do {
        _ = try PostgresDriver(url: url, poolSize: poolSize, logger: testLogger)
        Issue.record("expected a configuration error for \(url)", sourceLocation: sourceLocation)
    } catch {
        #expect(error.kind == .configuration, "url \(url)", sourceLocation: sourceLocation)
    }
}

/// Runs the body with a driver whose pool runs, and stops the pool at the end.
private func withPostgres<T: Sendable>(
    url: String? = nil,
    poolSize: Int = 2,
    _ body: (PostgresDriver) async throws -> T
) async throws -> T {
    let driver = try PostgresDriver(url: url ?? integrationURL ?? "", poolSize: poolSize, logger: testLogger)
    let runner = Task { try await driver.run() }
    let result: T
    do {
        result = try await body(driver)
    } catch {
        runner.cancel()
        try? await runner.value
        throw error
    }
    runner.cancel()
    try await runner.value
    return result
}

/// Creates a table with a unique name, runs the body and drops the table.
private func withTable<T: Sendable>(
    _ driver: PostgresDriver,
    columns: String,
    _ body: @Sendable (String) async throws -> T
) async throws -> T {
    let name = "lsw_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12).lowercased()
    _ = try await driver.withConnection { try await $0.execute("CREATE TABLE \(name) (\(columns))", []) }
    let result: T
    do {
        result = try await body(name)
    } catch {
        _ = try? await driver.withConnection { try await $0.execute("DROP TABLE IF EXISTS \(name) CASCADE", []) }
        throw error
    }
    _ = try await driver.withConnection { try await $0.execute("DROP TABLE IF EXISTS \(name) CASCADE", []) }
    return result
}

private func expectDatabaseError(
    kind: DatabaseErrorKind,
    sql: String? = nil,
    messageContains: String? = nil,
    sourceLocation: SourceLocation = #_sourceLocation,
    _ operation: () async throws -> some Any
) async {
    do {
        _ = try await operation()
        Issue.record("expected a DatabaseError of kind \(kind)", sourceLocation: sourceLocation)
    } catch let error as DatabaseError {
        #expect(error.kind == kind, "message: \(error.message)", sourceLocation: sourceLocation)
        if let sql { #expect(error.sql == sql, sourceLocation: sourceLocation) }
        if let messageContains {
            #expect(error.message.contains(messageContains), "message: \(error.message)", sourceLocation: sourceLocation)
        }
    } catch {
        Issue.record("expected a DatabaseError, got \(error)", sourceLocation: sourceLocation)
    }
}

private func cell(_ type: PostgresDataType, _ bytes: ByteBuffer?, format: PostgresFormat = .binary) -> PostgresCell {
    PostgresCell(bytes: bytes, dataType: type, format: format, columnName: "c", columnIndex: 0)
}

private func buffer(_ build: (inout ByteBuffer) -> Void) -> ByteBuffer {
    var buffer = ByteBuffer()
    build(&buffer)
    return buffer
}

private actor Counter {
    var current = 0
    var maximum = 0

    func enter() -> Int {
        current += 1
        maximum = max(maximum, current)
        return current
    }

    func leave() { current -= 1 }
}

// MARK: - makePostgres

@Suite("postgres-driver.makePostgres")
struct MakePostgresContract {
    @Test("accepts postgres:// and postgresql:// URLs with user, password (percent-decoded), host, port (default 5432) and the database name as the path")
    func acceptsPostgresAndPostgresqlUrlsWithUserPasswordPercentDecod() throws {
        let full = try parse("postgres://app:s3cret@db.example.com:6543/shop")
        #expect(full == PostgresURL(host: "db.example.com", port: 6543, user: "app", password: "s3cret", database: "shop", sslMode: .disable))

        let alias = try parse("postgresql://app:pw@localhost/shop")
        #expect(alias.host == "localhost")
        #expect(alias.port == 5432)
        #expect(alias.database == "shop")

        let upper = try parse("POSTGRES://app:pw@localhost/shop")
        #expect(upper.user == "app")

        // Percent-encoded characters in the user, the password and the database name.
        let encoded = try parse("postgres://my%40user:p%40ss%2Fw%3Ard%23%25@localhost/my%20db")
        #expect(encoded.user == "my@user")
        #expect(encoded.password == "p@ss/w:rd#%")
        #expect(encoded.database == "my db")

        // No password: nil. Empty password: empty string.
        #expect(try parse("postgres://app@localhost/shop").password == nil)
        #expect(try parse("postgres://app:@localhost/shop").password == "")

        // An IP address host and other query items.
        let ip = try parse("postgres://postgres:secret@127.0.0.1:55432/laraswift?application_name=x")
        #expect(ip.host == "127.0.0.1")
        #expect(ip.port == 55432)
        #expect(ip.sslMode == .disable)

        // The driver accepts the same URLs.
        _ = try PostgresDriver(url: "postgres://app:s3cret@db.example.com:6543/shop", poolSize: 4, logger: testLogger)
    }

    @Test("reads the sslmode query value: disable (default), require or verify-full")
    func readsTheSslmodeQueryValueDisableDefaultRequireOrVerifyFull() throws {
        #expect(try parse("postgres://u:p@h/d").sslMode == .disable)
        #expect(try parse("postgres://u:p@h/d?sslmode=disable").sslMode == .disable)
        #expect(try parse("postgres://u:p@h/d?sslmode=require").sslMode == .require)
        #expect(try parse("postgres://u:p@h/d?sslmode=verify-full").sslMode == .verifyFull)
        #expect(try parse("postgres://u:p@h/d?application_name=x&sslmode=require").sslMode == .require)
        // Each mode builds a driver.
        for mode in ["disable", "require", "verify-full"] {
            _ = try PostgresDriver(url: "postgres://u:p@h/d?sslmode=\(mode)", poolSize: 1, logger: testLogger)
        }
    }

    @Test("throws DatabaseError (kind configuration) for another scheme, a missing host, user or database, a bad port, an unknown sslmode or a poolSize below 1")
    func throwsDatabaseerrorKindConfigurationForAnotherSchemeAMissing() throws {
        expectConfigurationError("mysql://u:p@localhost/db")
        expectConfigurationError("sqlite::memory:")
        expectConfigurationError("http://u:p@localhost/db")
        expectConfigurationError("")
        expectConfigurationError("not a url")
        // Missing host, user or database.
        expectConfigurationError("postgres:///db")
        expectConfigurationError("postgres://:p@localhost/db")
        expectConfigurationError("postgres://localhost/db")
        expectConfigurationError("postgres://u:p@localhost")
        expectConfigurationError("postgres://u:p@localhost/")
        // A bad port.
        expectConfigurationError("postgres://u:p@localhost:0/db")
        expectConfigurationError("postgres://u:p@localhost:99999/db")
        expectConfigurationError("postgres://u:p@localhost:abc/db")
        // An unknown sslmode.
        expectConfigurationError("postgres://u:p@localhost/db?sslmode=prefer")
        expectConfigurationError("postgres://u:p@localhost/db?sslmode=")
        // A pool size below 1.
        expectConfigurationError("postgres://u:p@localhost/db", poolSize: 0)
        expectConfigurationError("postgres://u:p@localhost/db", poolSize: -3)
    }

    @Test("does not connect")
    func doesNotConnect() async throws {
        // Nothing listens on port 1. The initializer still returns at once, with no error.
        let start = ContinuousClock.now
        let driver = try PostgresDriver(url: "postgres://u:p@127.0.0.1:1/db", poolSize: 2, logger: testLogger)
        #expect(ContinuousClock.now - start < .seconds(1))
        #expect(driver.dialect == .postgres)
    }
}

// MARK: - dialect

@Suite("postgres-driver.pgDialect")
struct PgDialectContract {
    @Test("returns .postgres")
    func returnsPostgres() throws {
        let driver = try PostgresDriver(url: "postgres://u:p@localhost/db", poolSize: 1, logger: testLogger)
        #expect(driver.dialect == .postgres)
    }
}

// MARK: - value mapping (no server)

@Suite("postgres-driver.pgWithConnection mapping")
struct PgMappingContract {
    @Test("binds int as int8, double as float8, string with no type (the server infers it, so \"1\" works with a bigint column), bool, date as timestamptz rounded to the microsecond, uuid, decimal as numeric, bytes as bytea, json as jsonb and null as NULL")
    func bindsTheSqlValueCasesWithTheContractTypes() throws {
        let date = Date(timeIntervalSince1970: 1_797_156_000.125)
        let uuid = UUID(uuidString: "6BA7B810-9DAD-11D1-80B4-00C04FD430C8")!
        let decimal = Decimal(string: "12345.678901")!
        let json = #"{"a":[1,2]}"#

        let actual = try PostgresMapping.bindings([
            .null, .int(-5), .double(2.5), .string("hi"), .bool(true), .date(date), .uuid(uuid), .decimal(decimal),
            .bytes([0, 255, 7]), .json(json),
        ])

        var expected = PostgresBindings()
        expected.appendNull()
        expected.append(PostgresData(type: .int8, value: buffer { $0.writeInteger(Int64(-5)) }))
        expected.append(PostgresData(type: .float8, value: buffer { $0.writeInteger(Double(2.5).bitPattern) }))
        expected.append(UntypedText(text: "hi"))
        expected.append(PostgresData(type: .bool, value: buffer { $0.writeInteger(UInt8(1)) }))
        expected.append(PostgresData(type: .timestamptz, value: buffer {
            $0.writeInteger(Int64((date.timeIntervalSince1970 - 946_684_800) * 1_000_000))
        }))
        expected.append(PostgresData(type: .uuid, value: buffer { $0.writeBytes(withUnsafeBytes(of: uuid.uuid) { Array($0) }) }))
        expected.append(PostgresData(type: .numeric, value: buffer { decimal.encode(into: &$0, context: .default) }))
        expected.append(PostgresData(type: .bytea, value: buffer { $0.writeBytes([0, 255, 7]) }))
        expected.append(PostgresData(type: .jsonb, value: buffer {
            $0.writeInteger(UInt8(1))
            $0.writeString(json)
        }))
        #expect(actual == expected)
        #expect(actual.count == 10)

        // A different type gives different bindings: json is jsonb, not text.
        var asText = PostgresBindings()
        asText.append(PostgresData(type: .text, value: buffer { $0.writeString(json) }))
        #expect(try PostgresMapping.bindings([.json(json)]) != asText)
    }

    @Test("reads int2/int4/int8 as .int, float4/float8 as .double, numeric as .decimal, text/varchar/char/name as .string, bool, timestamp/timestamptz/date as .date, uuid, bytea as .bytes, json/jsonb as .json, and any other type as .string")
    func readsCellsByTheirDataType() throws {
        func read(_ cell: PostgresCell) throws -> SQLValue { try PostgresMapping.value(cell, sql: "SELECT 1") }

        #expect(try read(cell(.int2, buffer { $0.writeInteger(Int16(-7)) })) == .int(-7))
        #expect(try read(cell(.int4, buffer { $0.writeInteger(Int32(70_000)) })) == .int(70_000))
        #expect(try read(cell(.int8, buffer { $0.writeInteger(Int64.max) })) == .int(Int.max))
        #expect(try read(cell(.oid, buffer { $0.writeInteger(UInt32(4_000_000_000)) })) == .int(4_000_000_000))
        #expect(try read(cell(.float4, buffer { $0.writeInteger(Float(1.5).bitPattern) })) == .double(1.5))
        #expect(try read(cell(.float8, buffer { $0.writeInteger(Double(-2.25).bitPattern) })) == .double(-2.25))
        let decimal = Decimal(string: "-9876.54321")!
        #expect(try read(cell(.numeric, buffer { decimal.encode(into: &$0, context: .default) })) == .decimal(decimal))
        for type in [PostgresDataType.text, .varchar, .bpchar, .name] {
            #expect(try read(cell(type, buffer { $0.writeString("héllo") })) == .string("héllo"))
        }
        #expect(try read(cell(.bool, buffer { $0.writeInteger(UInt8(1)) })) == .bool(true))
        #expect(try read(cell(.bool, buffer { $0.writeInteger(UInt8(0)) })) == .bool(false))

        // 2000-01-01 plus 1.5 seconds (timestamp, timestamptz) and 2000-01-02 (date).
        let epoch2000 = Date(timeIntervalSince1970: 946_684_800)
        #expect(try read(cell(.timestamptz, buffer { $0.writeInteger(Int64(1_500_000)) })) == .date(epoch2000.addingTimeInterval(1.5)))
        #expect(try read(cell(.timestamp, buffer { $0.writeInteger(Int64(1_500_000)) })) == .date(epoch2000.addingTimeInterval(1.5)))
        #expect(try read(cell(.date, buffer { $0.writeInteger(Int32(1)) })) == .date(epoch2000.addingTimeInterval(86_400)))

        let uuid = UUID(uuidString: "6BA7B810-9DAD-11D1-80B4-00C04FD430C8")!
        #expect(try read(cell(.uuid, buffer { $0.writeBytes(withUnsafeBytes(of: uuid.uuid) { Array($0) }) })) == .uuid(uuid))
        #expect(try read(cell(.bytea, buffer { $0.writeBytes([9, 0, 255]) })) == .bytes([9, 0, 255]))
        #expect(try read(cell(.json, buffer { $0.writeString(#"{"a":1}"#) })) == .json(#"{"a":1}"#))
        #expect(try read(cell(.jsonb, buffer {
            $0.writeInteger(UInt8(1))
            $0.writeString(#"{"a": 1}"#)
        })) == .json(#"{"a": 1}"#))

        // NULL, and any other type as text.
        #expect(try read(cell(.int4, nil)) == .null)
        #expect(try read(cell(.xml, buffer { $0.writeString("<a/>") })) == .string("<a/>"))
        #expect(try read(cell(.interval, buffer { $0.writeBytes([0, 255, 1]) })) == .string("\\x00ff01"))
    }

    @Test("a cell that cannot be decoded throws kind query with the SQL")
    func aBrokenCellThrowsQueryError() {
        #expect(throws: DatabaseError.self) {
            try PostgresMapping.value(cell(.int4, buffer { $0.writeInteger(UInt8(1)) }), sql: "SELECT 1")
        }
        do {
            _ = try PostgresMapping.value(cell(.int4, buffer { $0.writeInteger(UInt8(1)) }), sql: "SELECT 1")
        } catch let error as DatabaseError {
            #expect(error.kind == .query)
            #expect(error.sql == "SELECT 1")
        } catch {
            Issue.record("unexpected error \(error)")
        }
    }
}

// MARK: - run and withConnection (real server)

@Suite("postgres-driver.pgRun", .enabled(if: integrationEnabled), .timeLimit(.minutes(2)))
struct PgRunContract {
    @Test("runs the pool until the task is cancelled, then closes the connections")
    func runsThePoolUntilTheTaskIsCancelledThenClosesTheConnections() async throws {
        let driver = try PostgresDriver(url: integrationURL ?? "", poolSize: 2, logger: testLogger)
        let runner = Task { try await driver.run() }

        let one = try await driver.withConnection { try await $0.query("SELECT 1 AS one", []) }
        #expect(one.first?.value("one") == .int(1))

        // run() does not return while the task is active.
        try await Task.sleep(for: .milliseconds(200))
        let again = try await driver.withConnection { try await $0.query("SELECT 2 AS two", []) }
        #expect(again.first?.value("two") == .int(2))

        runner.cancel()
        try await runner.value

        // The pool is closed: no new connection.
        do {
            _ = try await driver.withConnection { try await $0.query("SELECT 1", []) }
            Issue.record("expected an error after the pool closed")
        } catch {
            #expect(error is DatabaseError, "error: \(error)")
        }
    }
}

@Suite("postgres-driver.pgWithConnection", .enabled(if: integrationEnabled), .timeLimit(.minutes(3)))
struct PgWithConnectionContract {
    @Test("gives the body one connection and returns it to the pool afterwards, also when the body throws")
    func givesTheBodyOneConnectionAndReturnsItToThePoolAfterwards() async throws {
        struct Boom: Error {}
        try await withPostgres(poolSize: 1) { driver in
            // With one connection, a second call can only work when the first returned it.
            for _ in 1...3 {
                await #expect(throws: Boom.self) {
                    try await driver.withConnection { _ in throw Boom() }
                }
                let rows = try await driver.withConnection { try await $0.query("SELECT 42 AS answer", []) }
                #expect(rows.first?.value("answer") == .int(42))
            }
            // The same after a SQL error in the body.
            await expectDatabaseError(kind: .query) {
                try await driver.withConnection { try await $0.query("SELEC 1", []) }
            }
            let rows = try await driver.withConnection { try await $0.query("SELECT 7 AS seven", []) }
            #expect(rows.first?.value("seven") == .int(7))
        }
    }

    @Test("leases at most poolSize connections at one time")
    func leasesAtMostPoolSizeConnections() async throws {
        // poolSize 1: bodies never overlap.
        try await withPostgres(poolSize: 1) { driver in
            let counter = Counter()
            try await withThrowingTaskGroup(of: Void.self) { group in
                for _ in 1...4 {
                    group.addTask {
                        try await driver.withConnection { connection in
                            _ = await counter.enter()
                            _ = try await connection.query("SELECT pg_sleep(0.05)", [])
                            await counter.leave()
                        }
                    }
                }
                try await group.waitForAll()
            }
            #expect(await counter.maximum == 1)
        }

        // poolSize 3: three bodies run at the same time, with three different connections.
        try await withPostgres(poolSize: 3) { driver in
            let counter = Counter()
            let pids = try await withThrowingTaskGroup(of: Int.self) { group in
                for _ in 1...3 {
                    group.addTask {
                        try await driver.withConnection { connection in
                            _ = await counter.enter()
                            // Wait until all three bodies are inside.
                            for _ in 0..<500 where await counter.current < 3 {
                                try await Task.sleep(for: .milliseconds(10))
                            }
                            let rows = try await connection.query("SELECT pg_backend_pid() AS pid", [])
                            await counter.leave()
                            guard case .int(let pid)? = rows.first?.value("pid") else { return 0 }
                            return pid
                        }
                    }
                }
                var pids: [Int] = []
                for try await pid in group { pids.append(pid) }
                return pids
            }
            #expect(await counter.maximum == 3)
            #expect(Set(pids).count == 3, "pids: \(pids)")
        }
    }

    @Test("binds and reads every SQLValue case")
    func bindsAndReadsEverySQLValueCase() async throws {
        let date = Date(timeIntervalSince1970: 1_797_156_000.125)
        let uuid = UUID(uuidString: "6BA7B810-9DAD-11D1-80B4-00C04FD430C8")!
        let decimal = Decimal(string: "12345.678901")!
        try await withPostgres { driver in
            // Echo each value with its own parameter type.
            let echoes: [(String, SQLValue, SQLValue)] = [
                ("SELECT $1::text AS v", .null, .null),
                ("SELECT $1 AS v", .int(-9_000_000_000), .int(-9_000_000_000)),
                ("SELECT $1 AS v", .double(3.25), .double(3.25)),
                ("SELECT $1 AS v", .string("a 'quoted' ? value, ünïcode"), .string("a 'quoted' ? value, ünïcode")),
                ("SELECT $1 AS v", .bool(true), .bool(true)),
                ("SELECT $1 AS v", .bool(false), .bool(false)),
                ("SELECT $1 AS v", .date(date), .date(date)),
                ("SELECT $1 AS v", .uuid(uuid), .uuid(uuid)),
                ("SELECT $1 AS v", .decimal(decimal), .decimal(decimal)),
                ("SELECT $1 AS v", .bytes([0, 1, 2, 254, 255]), .bytes([0, 1, 2, 254, 255])),
                ("SELECT $1 AS v", .bytes([]), .bytes([])),
            ]
            try await driver.withConnection { connection in
                for (sql, input, expected) in echoes {
                    let rows = try await connection.query(sql, [input])
                    #expect(rows.first?.value("v") == expected, "input \(input)")
                }
                // The jsonb type: the server may change the spaces, so compare the JSON values.
                let rows = try await connection.query("SELECT $1 AS v, jsonb_typeof($1) AS t", [.json(#"{"a":[1,2,{"b":null}]}"#)])
                guard case .json(let text)? = rows.first?.value("v") else {
                    Issue.record("expected a json value")
                    return
                }
                let parsed = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? NSDictionary
                #expect(parsed == ["a": [1, 2, ["b": NSNull()]]] as NSDictionary)
                #expect(rows.first?.value("t") == .string("object"))
            }

            // The same values stored in columns and read back.
            try await withTable(driver, columns: "i bigint, d float8, t text, b boolean, ts timestamptz, u uuid, n numeric, by bytea, j jsonb, nul text") { table in
                try await driver.withConnection { connection in
                    let changed = try await connection.execute(
                        "INSERT INTO \(table) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)",
                        [.int(Int.max), .double(-0.5), .string("text"), .bool(true), .date(date), .uuid(uuid), .decimal(decimal), .bytes([1, 2, 3]), .json("[true]"), .null]
                    )
                    #expect(changed == 1)
                    let rows = try await connection.query("SELECT * FROM \(table)", [])
                    let row = try #require(rows.first)
                    #expect(row.columns == ["i", "d", "t", "b", "ts", "u", "n", "by", "j", "nul"])
                    #expect(row.value("i") == .int(Int.max))
                    #expect(row.value("d") == .double(-0.5))
                    #expect(row.value("t") == .string("text"))
                    #expect(row.value("b") == .bool(true))
                    #expect(row.value("ts") == .date(date))
                    #expect(row.value("u") == .uuid(uuid))
                    #expect(row.value("n") == .decimal(decimal))
                    #expect(row.value("by") == .bytes([1, 2, 3]))
                    #expect(row.value("j") == .json("[true]"))
                    #expect(row.value("nul") == .null)
                }
            }

            // Invalid JSON text is an error from the server.
            await expectDatabaseError(kind: .query) {
                try await driver.withConnection { try await $0.query("SELECT $1 AS v", [.json("{not json")]) }
            }
        }
    }

    @Test("reads types by their data type")
    func readsTypesByTheirDataType() async throws {
        try await withPostgres { driver in
            let rows = try await driver.withConnection { connection in
                try await connection.query(
                    """
                    SELECT 1::int2 AS a, 2::int4 AS b, 3::int8 AS c, 1.5::float4 AS d, 2.5::float8 AS e,
                           'x'::varchar AS f, 'y'::char(3) AS g, 'z'::name AS h, 't'::text AS i,
                           '2026-12-13'::date AS j, '2026-12-13 10:00:00'::timestamp AS k,
                           '2026-12-13 10:00:00+00'::timestamptz AS l, '{"a":1}'::json AS m,
                           '<a/>'::xml AS n, NULL::int AS o, true AS p, 1.50::numeric AS q,
                           '6ba7b810-9dad-11d1-80b4-00c04fd430c8'::uuid AS r, '\\x00ff'::bytea AS s
                    """,
                    []
                )
            }
            let row = try #require(rows.first)
            let midnight = Date(timeIntervalSince1970: 1_797_120_000) // 2026-12-13T00:00:00Z
            #expect(row.value("a") == .int(1))
            #expect(row.value("b") == .int(2))
            #expect(row.value("c") == .int(3))
            #expect(row.value("d") == .double(1.5))
            #expect(row.value("e") == .double(2.5))
            #expect(row.value("f") == .string("x"))
            #expect(row.value("g") == .string("y  ")) // char(3) pads with spaces
            #expect(row.value("h") == .string("z"))
            #expect(row.value("i") == .string("t"))
            #expect(row.value("j") == .date(midnight))
            #expect(row.value("k") == .date(midnight.addingTimeInterval(36_000)))
            #expect(row.value("l") == .date(midnight.addingTimeInterval(36_000)))
            #expect(row.value("m") == .json(#"{"a":1}"#))
            #expect(row.value("n") == .string("<a/>"))
            #expect(row.value("o") == .null)
            #expect(row.value("p") == .bool(true))
            #expect(row.value("q") == .decimal(Decimal(string: "1.50")!))
            #expect(row.value("r") == .uuid(UUID(uuidString: "6BA7B810-9DAD-11D1-80B4-00C04FD430C8")!))
            #expect(row.value("s") == .bytes([0, 255]))
        }
    }

    @Test("execute returns the number of rows that the statement changed")
    func executeReturnsTheNumberOfRowsThatTheStatementChanged() async throws {
        try await withPostgres { driver in
            try await withTable(driver, columns: "id serial PRIMARY KEY, n int") { table in
                try await driver.withConnection { connection in
                    try #expect(await connection.execute("INSERT INTO \(table) (n) VALUES ($1)", [.int(1)]) == 1)
                    try #expect(await connection.execute("INSERT INTO \(table) (n) VALUES (1), (2), (2), (3)", []) == 4)
                    try #expect(await connection.execute("UPDATE \(table) SET n = n + 10 WHERE n = $1", [.int(2)]) == 2)
                    try #expect(await connection.execute("UPDATE \(table) SET n = 0 WHERE n = $1", [.int(999)]) == 0)
                    try #expect(await connection.execute("CREATE INDEX \(table)_n ON \(table) (n)", []) == 0)
                    try #expect(await connection.execute("DELETE FROM \(table) WHERE n >= $1", [.int(10)]) == 2)
                    try #expect(await connection.execute("DELETE FROM \(table)", []) == 3)
                    try #expect(await connection.execute("DELETE FROM \(table)", []) == 0)
                    // A row count also comes with RETURNING.
                    try #expect(await connection.execute("INSERT INTO \(table) (n) VALUES (5), (6) RETURNING id", []) == 2)
                    let rows = try await connection.query("INSERT INTO \(table) (n) VALUES (8) RETURNING n", [])
                    #expect(rows.first?.value("n") == .int(8))
                }
            }
        }
    }

    @Test("throws DatabaseError with kind connection when it cannot connect, constraint for SQLSTATE class 23, and query for other server errors, with the server message and the SQL")
    func throwsDatabaseErrorsByKind() async throws {
        try await withPostgres { driver in
            try await withTable(driver, columns: "id int PRIMARY KEY, email text NOT NULL UNIQUE, age int CHECK (age >= 0)") { table in
                _ = try await driver.withConnection { try await $0.execute("INSERT INTO \(table) VALUES (1, 'a@b.c', 1)", []) }
                try await driver.withConnection { connection in
                    let unique = "INSERT INTO \(table) VALUES ($1, $2, 1)"
                    await expectDatabaseError(kind: .constraint, sql: unique, messageContains: "duplicate key") {
                        try await connection.execute(unique, [.int(2), .string("a@b.c")])
                    }
                    let primaryKey = "INSERT INTO \(table) VALUES (1, 'x@y.z', 1)"
                    await expectDatabaseError(kind: .constraint, sql: primaryKey, messageContains: "duplicate key") {
                        try await connection.execute(primaryKey, [])
                    }
                    let notNull = "INSERT INTO \(table) VALUES (3, NULL, 1)"
                    await expectDatabaseError(kind: .constraint, sql: notNull, messageContains: "null value") {
                        try await connection.execute(notNull, [])
                    }
                    let check = "INSERT INTO \(table) VALUES (4, 'c@d.e', -1)"
                    await expectDatabaseError(kind: .constraint, sql: check, messageContains: "check constraint") {
                        try await connection.query(check, [])
                    }

                    let syntax = "SELEC 1"
                    await expectDatabaseError(kind: .query, sql: syntax, messageContains: "syntax error") {
                        try await connection.query(syntax, [])
                    }
                    let missing = "SELECT * FROM lsw_missing_table"
                    await expectDatabaseError(kind: .query, sql: missing, messageContains: "does not exist") {
                        try await connection.query(missing, [])
                    }
                    await expectDatabaseError(kind: .query, sql: missing) {
                        try await connection.execute(missing, [])
                    }
                    let divide = "SELECT 1 / $1"
                    await expectDatabaseError(kind: .query, sql: divide, messageContains: "division by zero") {
                        try await connection.query(divide, [.int(0)])
                    }

                    // The connection still works after the errors.
                    let rows = try await connection.query("SELECT COUNT(*) AS n FROM \(table)", [])
                    #expect(rows.first?.value("n") == .int(1))
                }
            }
        }
    }

    @Test("throws kind connection when the server does not accept the connection")
    func throwsConnectionKindWhenItCannotConnect() async throws {
        // Nothing listens on port 1. PostgresNIO has no setting for its pool circuit breaker (15 seconds),
        // so the error comes after about a minute.
        try await withPostgres(url: "postgres://u:p@127.0.0.1:1/db", poolSize: 1) { driver in
            await expectDatabaseError(kind: .connection) {
                try await driver.withConnection { _ in 1 }
            }
        }
    }
}
