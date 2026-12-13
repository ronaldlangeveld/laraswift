// Contract tests for sqlite-driver. They use real SQLite: sqlite::memory: and temporary files.

import Foundation
import LaraswiftDatabase
import LaraswiftSql
import Testing
@testable import LaraswiftSqliteDriver

// MARK: - Helpers

/// Runs the body with a driver whose run() loop is active, and closes the driver at the end.
private func withDriver<T: Sendable>(
    _ url: String = "sqlite::memory:",
    _ body: (SQLiteDriver) async throws -> T
) async throws -> T {
    let driver = try SQLiteDriver(url: url)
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

private func temporaryDatabasePath() -> String {
    NSTemporaryDirectory() + "laraswift-sqlite-\(UUID().uuidString).db"
}

private func removeDatabase(_ path: String) {
    for suffix in ["", "-wal", "-shm"] {
        try? FileManager.default.removeItem(atPath: path + suffix)
    }
}

private func waitUntil(timeout: Duration = .seconds(5), _ condition: () -> Bool) async -> Bool {
    let clock = ContinuousClock()
    let deadline = clock.now + timeout
    while clock.now < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(2))
    }
    return condition()
}

private func expectDatabaseError(
    kind: DatabaseErrorKind,
    sql: String? = nil,
    messageContains: String? = nil,
    _ operation: () async throws -> some Any
) async {
    do {
        _ = try await operation()
        Issue.record("expected a DatabaseError of kind \(kind)")
    } catch let error as DatabaseError {
        #expect(error.kind == kind)
        if let sql { #expect(error.sql == sql) }
        if let messageContains { #expect(error.message.contains(messageContains), "message: \(error.message)") }
    } catch {
        Issue.record("expected a DatabaseError, got \(error)")
    }
}

private actor Recorder {
    var order: [Int] = []
    var running = 0
    var maxRunning = 0
    var started = false

    func markStarted() { started = true }

    func enter(_ id: Int) {
        order.append(id)
        running += 1
        maxRunning = max(maxRunning, running)
    }

    func leave() { running -= 1 }
}

// MARK: - makeSQLite

@Suite("sqlite-driver.makeSQLite")
struct MakeSQLiteContract {
    @Test("accepts sqlite::memory: (an in-memory database), sqlite:<path> and sqlite://<path>, with a relative or absolute file path")
    func acceptsSqliteMemoryAnInMemoryDatabaseSqlitePathAndSqlitePath() async throws {
        // In memory: the data lives as long as the driver, also across calls.
        try await withDriver("sqlite::memory:") { driver in
            _ = try await driver.withConnection { try await $0.execute("CREATE TABLE t (id INTEGER)", []) }
            let count = try await driver.withConnection { try await $0.query("SELECT COUNT(*) AS n FROM t", []) }
            #expect(count.first?.value("n") == .int(0))
        }

        // Absolute path, with sqlite: and with sqlite://
        for prefix in ["sqlite:", "sqlite://"] {
            let path = temporaryDatabasePath()
            defer { removeDatabase(path) }
            try await withDriver(prefix + path) { driver in
                _ = try await driver.withConnection { try await $0.execute("CREATE TABLE t (id INTEGER)", []) }
            }
            #expect(FileManager.default.fileExists(atPath: path), "prefix \(prefix)")
        }

        // Relative path, with sqlite: and with sqlite://
        for prefix in ["sqlite:", "sqlite://"] {
            let name = "laraswift-relative-\(UUID().uuidString).db"
            defer { removeDatabase(name) }
            try await withDriver(prefix + name) { driver in
                _ = try await driver.withConnection { try await $0.execute("CREATE TABLE t (id INTEGER)", []) }
            }
            #expect(FileManager.default.fileExists(atPath: name), "prefix \(prefix)")
        }
    }

    @Test("throws DatabaseError (kind configuration) for another scheme or an empty path")
    func throwsDatabaseerrorKindConfigurationForAnotherSchemeOrAnEmpt() async throws {
        for url in ["postgres://localhost/db", "mysql://localhost/db", "file:test.db", "test.db", "", "sqlite:", "sqlite://"] {
            do {
                _ = try SQLiteDriver(url: url)
                Issue.record("expected a configuration error for \(url)")
            } catch {
                #expect(error.kind == .configuration, "url \(url)")
            }
        }
    }

    @Test("does not open the database")
    func doesNotOpenTheDatabase() async throws {
        let path = temporaryDatabasePath()
        defer { removeDatabase(path) }
        let driver = try SQLiteDriver(url: "sqlite:" + path)
        #expect(!FileManager.default.fileExists(atPath: path))
        #expect(driver.state.connection == nil)

        // The first use opens it.
        try await driver.withConnection { _ in }
        #expect(driver.state.connection != nil)
        #expect(FileManager.default.fileExists(atPath: path))

        let runner = Task { try await driver.run() }
        runner.cancel()
        try await runner.value
    }
}

// MARK: - dialect

@Suite("sqlite-driver.sqliteDialect")
struct SqliteDialectContract {
    @Test("returns .sqlite")
    func returnsSqlite() async throws {
        let driver = try SQLiteDriver(url: "sqlite::memory:")
        #expect(driver.dialect == .sqlite)
    }
}

// MARK: - run

@Suite("sqlite-driver.sqliteRun")
struct SqliteRunContract {
    @Test("returns after it closes the connection when the task is cancelled")
    func returnsAfterItClosesTheConnectionWhenTheTaskIsCancelled() async throws {
        let driver = try SQLiteDriver(url: "sqlite::memory:")
        let runner = Task { try await driver.run() }
        try await driver.withConnection { _ in }
        let connection = try #require(driver.state.connection)
        #expect(!connection.isClosed)

        // run() keeps waiting while the task is not cancelled.
        try await Task.sleep(for: .milliseconds(50))
        #expect(!connection.isClosed)

        runner.cancel()
        try await runner.value
        #expect(connection.isClosed)

        // The driver does not open a new database after it closed.
        await expectDatabaseError(kind: .connection) {
            try await driver.withConnection { _ in 1 }
        }
    }

    @Test("run closes the connection after a running body ends")
    func runWaitsForTheRunningBody() async throws {
        let driver = try SQLiteDriver(url: "sqlite::memory:")
        let runner = Task { try await driver.run() }
        let (release, releaseSignal) = AsyncStream<Void>.makeStream()
        let recorder = Recorder()
        let body = Task {
            try await driver.withConnection { connection in
                await recorder.markStarted()
                for await _ in release { break }
                return try await connection.query("SELECT 1 AS one", [])
            }
        }
        while await !recorder.started { try await Task.sleep(for: .milliseconds(2)) }
        let connection = try #require(driver.state.connection)
        runner.cancel()
        try await Task.sleep(for: .milliseconds(50))
        #expect(!connection.isClosed)
        releaseSignal.yield()
        let rows = try await body.value
        #expect(rows.first?.value("one") == .int(1))
        try await runner.value
        #expect(connection.isClosed)
    }
}

// MARK: - withConnection

@Suite("sqlite-driver.sqliteWithConnection")
struct SqliteWithConnectionContract {
    @Test("opens the database on first use, then sets PRAGMA foreign_keys = ON, busy_timeout = 5000 and (for a file) journal_mode = WAL")
    func opensTheDatabaseOnFirstUseThenSetsPragmaForeignKeysOnBusyTim() async throws {
        try await withDriver("sqlite::memory:") { driver in
            try await driver.withConnection { connection in
                let foreignKeys = try await connection.query("PRAGMA foreign_keys", [])
                #expect(foreignKeys.first?.value("foreign_keys") == .int(1))
                let timeout = try await connection.query("PRAGMA busy_timeout", [])
                #expect(timeout.first?.value("timeout") == .int(5000))
                let journal = try await connection.query("PRAGMA journal_mode", [])
                #expect(journal.first?.value("journal_mode") == .string("memory"))
            }
        }

        let path = temporaryDatabasePath()
        defer { removeDatabase(path) }
        try await withDriver("sqlite:" + path) { driver in
            try await driver.withConnection { connection in
                let foreignKeys = try await connection.query("PRAGMA foreign_keys", [])
                #expect(foreignKeys.first?.value("foreign_keys") == .int(1))
                let timeout = try await connection.query("PRAGMA busy_timeout", [])
                #expect(timeout.first?.value("timeout") == .int(5000))
                let journal = try await connection.query("PRAGMA journal_mode", [])
                #expect(journal.first?.value("journal_mode") == .string("wal"))
            }
        }
    }

    @Test("runs one body at a time: a second caller waits until the first body returns, in FIFO order")
    func runsOneBodyAtATimeASecondCallerWaitsUntilTheFirstBodyReturns() async throws {
        try await withDriver { driver in
            let recorder = Recorder()
            let (release, releaseSignal) = AsyncStream<Void>.makeStream()

            // The first body holds the connection until we release it.
            let first = Task {
                try await driver.withConnection { _ in
                    await recorder.enter(0)
                    await recorder.markStarted()
                    for await _ in release { break }
                    await recorder.leave()
                }
            }
            while await !recorder.started { try await Task.sleep(for: .milliseconds(2)) }

            // Queue the other callers one by one, so the queue order is known.
            var others: [Task<Void, any Error>] = []
            for id in 1...6 {
                others.append(Task {
                    try await driver.withConnection { _ in
                        await recorder.enter(id)
                        await Task.yield()
                        await recorder.leave()
                    }
                })
                #expect(await waitUntil { driver.state.waiterCount == id }, "caller \(id) did not queue")
            }
            #expect(await recorder.order == [0])

            releaseSignal.yield()
            try await first.value
            for task in others { try await task.value }

            #expect(await recorder.order == [0, 1, 2, 3, 4, 5, 6])
            #expect(await recorder.maxRunning == 1)
            #expect(driver.state.waiterCount == 0)
        }
    }

    @Test("a cancelled waiter leaves the queue and the others keep their order")
    func aCancelledWaiterLeavesTheQueue() async throws {
        try await withDriver { driver in
            let recorder = Recorder()
            let (release, releaseSignal) = AsyncStream<Void>.makeStream()
            let first = Task {
                try await driver.withConnection { _ in
                    await recorder.markStarted()
                    for await _ in release { break }
                }
            }
            while await !recorder.started { try await Task.sleep(for: .milliseconds(2)) }

            var tasks: [Task<Void, any Error>] = []
            for id in 1...3 {
                tasks.append(Task {
                    try await driver.withConnection { _ in await recorder.enter(id) }
                })
                #expect(await waitUntil { driver.state.waiterCount == id })
            }
            tasks[1].cancel()
            #expect(await waitUntil { driver.state.waiterCount == 2 })
            await #expect(throws: CancellationError.self) { try await tasks[1].value }

            releaseSignal.yield()
            try await first.value
            try await tasks[0].value
            try await tasks[2].value
            #expect(await recorder.order == [1, 3])
        }
    }

    @Test("reads integer as .int, float as .double, text as .string, blob as .bytes and null as .null")
    func readsIntegerAsIntFloatAsDoubleTextAsStringBlobAsBytesAndNull() async throws {
        try await withDriver { driver in
            try await driver.withConnection { connection in
                let rows = try await connection.query(
                    "SELECT 42 AS i, -7 AS neg, 2.5 AS f, 'héllo' AS t, X'00FF10' AS b, NULL AS n, 9223372036854775807 AS big",
                    []
                )
                let row = try #require(rows.first)
                #expect(row.columns == ["i", "neg", "f", "t", "b", "n", "big"])
                #expect(row.value("i") == .int(42))
                #expect(row.value("neg") == .int(-7))
                #expect(row.value("f") == .double(2.5))
                #expect(row.value("t") == .string("héllo"))
                #expect(row.value("b") == .bytes([0x00, 0xFF, 0x10]))
                #expect(row.value("n") == .null)
                #expect(row.value("big") == .int(Int.max))
            }
        }
    }

    @Test("binds and reads every SQLValue case")
    func roundTripOfEverySQLValueCase() async throws {
        let date = Date(timeIntervalSince1970: 1_797_156_000.123456)
        let uuid = UUID(uuidString: "6BA7B810-9DAD-11D1-80B4-00C04FD430C8")!
        let cases: [(name: String, value: SQLValue, expected: SQLValue)] = [
            ("null", .null, .null),
            ("int", .int(-12_345), .int(-12_345)),
            ("double", .double(3.25), .double(3.25)),
            ("string", .string("a 'quoted' ? value, ünïcode"), .string("a 'quoted' ? value, ünïcode")),
            ("bool_true", .bool(true), .int(1)),
            ("bool_false", .bool(false), .int(0)),
            ("date", .date(date), .string("2026-12-13T10:00:00.123456Z")),
            ("uuid", .uuid(uuid), .string("6ba7b810-9dad-11d1-80b4-00c04fd430c8")),
            ("decimal", .decimal(Decimal(string: "12345.678901")!), .string("12345.678901")),
            ("bytes", .bytes([0, 1, 2, 254, 255]), .bytes([0, 1, 2, 254, 255])),
            ("empty_bytes", .bytes([]), .bytes([])),
            ("json", .json(#"{"a":[1,2,{"b":null}]}"#), .string(#"{"a":[1,2,{"b":null}]}"#)),
        ]
        try await withDriver { driver in
            try await driver.withConnection { connection in
                _ = try await connection.execute("CREATE TABLE v (name TEXT PRIMARY KEY, value)", [])
                for item in cases {
                    let changed = try await connection.execute("INSERT INTO v (name, value) VALUES (?, ?)", [.string(item.name), item.value])
                    #expect(changed == 1)
                }
                for item in cases {
                    let rows = try await connection.query("SELECT value FROM v WHERE name = ?", [.string(item.name)])
                    #expect(rows.first?.value("value") == item.expected, "case \(item.name)")
                }
                // The date text is the same text that the sql module writes for SQLite.
                let compiled = try SQLDialect.sqlite.compile(SQLStatement(sql: "?", bindings: [.date(date)]))
                #expect(compiled.bindings == [cases.first { $0.name == "date" }!.expected])
            }
        }
    }

    @Test("execute returns the number of rows that the statement changed")
    func executeReturnsTheNumberOfRowsThatTheStatementChanged() async throws {
        try await withDriver { driver in
            try await driver.withConnection { connection in
                try #expect(await connection.execute("CREATE TABLE t (id INTEGER PRIMARY KEY, n INTEGER)", []) == 0)
                try #expect(await connection.execute("INSERT INTO t (n) VALUES (?)", [.int(1)]) == 1)
                try #expect(await connection.execute("INSERT INTO t (n) VALUES (1), (2), (2), (3)", []) == 4)
                try #expect(await connection.execute("UPDATE t SET n = n + 10 WHERE n = ?", [.int(2)]) == 2)
                try #expect(await connection.execute("UPDATE t SET n = 0 WHERE n = ?", [.int(999)]) == 0)
                // A statement that is not a write does not repeat the count of the statement before it.
                try #expect(await connection.execute("CREATE INDEX t_n ON t (n)", []) == 0)
                try #expect(await connection.execute("DELETE FROM t WHERE n >= ?", [.int(10)]) == 2)
                try #expect(await connection.execute("DELETE FROM t", []) == 3)
                try #expect(await connection.execute("DELETE FROM t", []) == 0)
                try #expect(await connection.execute("DROP TABLE t", []) == 0)
            }
        }
    }

    @Test("throws DatabaseError with kind constraint for SQLITE_CONSTRAINT errors and query for other errors, with the SQLite message and the SQL")
    func throwsDatabaseerrorWithKindConstraintForSqliteConstraintErro() async throws {
        try await withDriver { driver in
            try await driver.withConnection { connection in
                _ = try await connection.execute("CREATE TABLE parent (id INTEGER PRIMARY KEY)", [])
                _ = try await connection.execute(
                    "CREATE TABLE child (id INTEGER PRIMARY KEY, email TEXT NOT NULL UNIQUE, age INTEGER CHECK (age >= 0), parent_id INTEGER REFERENCES parent (id))",
                    []
                )
                _ = try await connection.execute("INSERT INTO parent (id) VALUES (1)", [])
                _ = try await connection.execute("INSERT INTO child (email, age, parent_id) VALUES ('a@b.c', 1, 1)", [])

                let unique = "INSERT INTO child (email) VALUES (?)"
                await expectDatabaseError(kind: .constraint, sql: unique, messageContains: "UNIQUE") {
                    try await connection.execute(unique, [.string("a@b.c")])
                }
                let notNull = "INSERT INTO child (email) VALUES (NULL)"
                await expectDatabaseError(kind: .constraint, sql: notNull, messageContains: "NOT NULL") {
                    try await connection.execute(notNull, [])
                }
                let check = "INSERT INTO child (email, age) VALUES ('x@y.z', -1)"
                await expectDatabaseError(kind: .constraint, sql: check, messageContains: "CHECK") {
                    try await connection.execute(check, [])
                }
                // foreign_keys = ON
                let foreignKey = "INSERT INTO child (email, parent_id) VALUES ('f@k.z', 99)"
                await expectDatabaseError(kind: .constraint, sql: foreignKey, messageContains: "FOREIGN KEY") {
                    try await connection.execute(foreignKey, [])
                }

                let syntax = "SELEC 1"
                await expectDatabaseError(kind: .query, sql: syntax, messageContains: "syntax") {
                    try await connection.query(syntax, [])
                }
                let missing = "SELECT * FROM nothing_here"
                await expectDatabaseError(kind: .query, sql: missing, messageContains: "no such table") {
                    try await connection.query(missing, [])
                }
                await expectDatabaseError(kind: .query, sql: missing) {
                    try await connection.execute(missing, [])
                }

                // The connection still works after the errors.
                let rows = try await connection.query("SELECT COUNT(*) AS n FROM child", [])
                #expect(rows.first?.value("n") == .int(1))
            }
        }
    }

    @Test("the gate is free after a body throws")
    func theGateIsFreeAfterABodyThrows() async throws {
        try await withDriver { driver in
            struct Boom: Error {}
            await #expect(throws: Boom.self) {
                try await driver.withConnection { _ in throw Boom() }
            }
            #expect(driver.state.waiterCount == 0)
            let value = try await driver.withConnection { try await $0.query("SELECT 5 AS five", []) }
            #expect(value.first?.value("five") == .int(5))
        }
    }

    @Test("a database that cannot be opened throws kind connection")
    func aDatabaseThatCannotBeOpenedThrowsConnection() async throws {
        let driver = try SQLiteDriver(url: "sqlite:/nonexistent-directory-\(UUID().uuidString)/db.sqlite")
        await expectDatabaseError(kind: .connection) {
            try await driver.withConnection { _ in 1 }
        }
        // The gate is free after the failure.
        #expect(driver.state.waiterCount == 0)
    }
}
