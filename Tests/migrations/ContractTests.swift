// Contract tests for migrations. A recording fake driver with scripted rows stands in for a real database.

import Foundation
import LaraswiftClock
import LaraswiftDatabase
import LaraswiftSchema
import LaraswiftSql
import Testing
@testable import LaraswiftMigrations

// MARK: - Recording fake driver

private final class FakeConnection: DatabaseConnection {
    let driver: FakeDriver

    init(driver: FakeDriver) {
        self.driver = driver
    }

    func query(_ sql: String, _ bindings: [SQLValue]) async throws -> [SQLRow] {
        driver.record(sql, bindings)
        return try driver.script(sql, bindings)
    }

    func execute(_ sql: String, _ bindings: [SQLValue]) async throws -> Int {
        driver.record(sql, bindings)
        if let failure = driver.failExecute(sql) { throw failure }
        return 1
    }
}

/// The scripted state of the migrations table, as the fake database sees it.
private final class FakeDriver: DatabaseDriver, @unchecked Sendable {
    let dialect: SQLDialect
    private let lock = NSLock()
    private var recorded: [(sql: String, bindings: [SQLValue])] = []

    /// Whether the migrations table exists.
    var tableExists = true
    /// The rows of the migrations table: name and batch.
    var recordedRows: [(name: String, batch: Int)] = []
    /// Names that the "already ran?" check inside the lock reports as ran.
    var ranMeanwhile: Set<String> = []
    /// SQL prefixes that make execute throw.
    var failingPrefixes: [String: DatabaseError] = [:]
    /// Table names that dropAllTables finds.
    var tables: [String] = []

    init(dialect: SQLDialect = .sqlite) {
        self.dialect = dialect
    }

    func record(_ sql: String, _ bindings: [SQLValue]) {
        lock.lock()
        defer { lock.unlock() }
        recorded.append((sql, bindings))
    }

    var sqls: [String] {
        lock.lock()
        defer { lock.unlock() }
        return recorded.map(\.sql)
    }

    var entries: [(sql: String, bindings: [SQLValue])] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    func failExecute(_ sql: String) -> DatabaseError? {
        failingPrefixes.first { sql.hasPrefix($0.key) }?.value
    }

    func script(_ sql: String, _ bindings: [SQLValue]) throws -> [SQLRow] {
        if sql.contains("sqlite_master") && bindings == [.string("migrations")] || sql.contains("information_schema.tables") && bindings == [.string("migrations")] {
            return tableExists ? [SQLRow(columns: ["1"], values: [.int(1)])] : []
        }
        if sql == "SELECT MAX(batch) FROM migrations" {
            let highest = recordedRows.map(\.batch).max()
            return [SQLRow(columns: ["max"], values: [highest.map { .int($0) } ?? .null])]
        }
        if sql == "SELECT migration FROM migrations" {
            return recordedRows.map { SQLRow(columns: ["migration"], values: [.string($0.name)]) }
        }
        if sql == "SELECT migration, batch FROM migrations" {
            return recordedRows.map { SQLRow(columns: ["migration", "batch"], values: [.string($0.name), .int($0.batch)]) }
        }
        if sql.hasPrefix("SELECT 1 FROM migrations WHERE migration") || sql.hasPrefix("SELECT 1 FROM migrations WHERE migration".replacingOccurrences(of: "?", with: "$1")) {
            if case .string(let name)? = bindings.first, ranMeanwhile.contains(name) {
                return [SQLRow(columns: ["1"], values: [.int(1)])]
            }
            return []
        }
        if sql.hasPrefix("SELECT name FROM sqlite_master") || sql.hasPrefix("SELECT table_name FROM information_schema.tables") {
            return tables.map { SQLRow(columns: ["name"], values: [.string($0)]) }
        }
        return []
    }

    func withConnection<T: Sendable>(_ body: @Sendable (any DatabaseConnection) async throws -> T) async throws -> T {
        try await body(FakeConnection(driver: self))
    }

    func run() async throws {}
}

private func makeDatabase(_ driver: FakeDriver) -> Database {
    Database(driver: driver, clock: TestClock(Date(timeIntervalSince1970: 1_797_156_000)))
}

private struct Boom: Error {}

private final class Order: @unchecked Sendable {
    private let lock = NSLock()
    private var names: [String] = []
    func add(_ name: String) {
        lock.lock()
        defer { lock.unlock() }
        names.append(name)
    }
    var values: [String] {
        lock.lock()
        defer { lock.unlock() }
        return names
    }
}

/// A migration that creates a table named after it, or throws after the create.
private struct FakeMigration: Migration {
    let name: String
    var order: Order? = nil
    var failing = false

    func up(_ schema: Schema) async throws {
        order?.add(name)
        try await schema.create("t_\(name)") { $0.id() }
        if failing { throw Boom() }
    }
}

private let lockSQL = "SELECT pg_advisory_xact_lock(5494763460893296966)"
private let insertSQL = "INSERT INTO migrations (migration, batch) VALUES (?, ?)"

// MARK: - Tests

@Suite("migrations.makeMigrator")
struct MakeMigratorContract {
    @Test("sorts the migrations by name")
    func sortsTheMigrationsByName() async throws {
        let driver = FakeDriver()
        let order = Order()
        let migrator = Migrator(db: makeDatabase(driver), migrations: [
            FakeMigration(name: "2026_02", order: order),
            FakeMigration(name: "2026_01", order: order),
            FakeMigration(name: "2026_03", order: order),
        ])
        #expect(try await migrator.migrate() == ["2026_01", "2026_02", "2026_03"])
        #expect(order.values == ["2026_01", "2026_02", "2026_03"])
        #expect(try await migrator.status().map(\.name) == ["2026_01", "2026_02", "2026_03"])
    }
}

@Suite("migrations.problems")
struct ProblemsContract {
    @Test("reports each empty name and each name that is registered more than once")
    func reportsProblems() async throws {
        let migrator = Migrator(db: makeDatabase(FakeDriver()), migrations: [
            FakeMigration(name: ""),
            FakeMigration(name: "a"),
            FakeMigration(name: ""),
            FakeMigration(name: "b"),
            FakeMigration(name: "a"),
            FakeMigration(name: "a"),
        ])
        #expect(migrator.problems() == [
            "A migration has an empty name.",
            "A migration has an empty name.",
            "Migration a is registered more than once.",
        ])
    }

    @Test("returns an empty list when the names are good")
    func noProblems() async throws {
        let migrator = Migrator(db: makeDatabase(FakeDriver()), migrations: [FakeMigration(name: "a"), FakeMigration(name: "b")])
        #expect(migrator.problems().isEmpty)
        #expect(Migrator(db: makeDatabase(FakeDriver()), migrations: []).problems().isEmpty)
    }
}

@Suite("migrations.migrate")
struct MigrateContract {
    @Test("creates the migrations table (id, migration, batch) when it is missing")
    func createsTheTable() async throws {
        let sqlite = FakeDriver(dialect: .sqlite)
        sqlite.tableExists = false
        _ = try await Migrator(db: makeDatabase(sqlite), migrations: []).migrate()
        #expect(sqlite.sqls == [
            "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
            "CREATE TABLE \"migrations\" (\"id\" INTEGER PRIMARY KEY AUTOINCREMENT, \"migration\" TEXT NOT NULL, \"batch\" INTEGER NOT NULL)",
            "CREATE UNIQUE INDEX \"migrations_migration_unique\" ON \"migrations\" (\"migration\")",
            "SELECT MAX(batch) FROM migrations",
            "SELECT migration FROM migrations",
        ])

        let postgres = FakeDriver(dialect: .postgres)
        postgres.tableExists = false
        _ = try await Migrator(db: makeDatabase(postgres), migrations: []).migrate()
        #expect(postgres.sqls[1] == "CREATE TABLE \"migrations\" (\"id\" bigint GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY, "
            + "\"migration\" varchar(255) NOT NULL, \"batch\" integer NOT NULL)")
        #expect(postgres.sqls[2] == "CREATE UNIQUE INDEX \"migrations_migration_unique\" ON \"migrations\" (\"migration\")")
    }

    @Test("does not create the table when it exists")
    func keepsAnExistingTable() async throws {
        let driver = FakeDriver()
        _ = try await Migrator(db: makeDatabase(driver), migrations: []).migrate()
        #expect(driver.sqls.contains { $0.hasPrefix("CREATE") } == false)
    }

    @Test("rethrows a failed create when the table is still missing afterwards")
    func rethrowsAFailedCreate() async throws {
        let driver = FakeDriver()
        driver.tableExists = false
        driver.failingPrefixes = ["CREATE TABLE": DatabaseError(kind: .query, message: "already exists")]
        await #expect(throws: DatabaseError.self) {
            _ = try await Migrator(db: makeDatabase(driver), migrations: []).migrate()
        }
    }

    @Test("runs each pending migration in name order in its own transaction, records its name with one batch number for the whole run (the highest batch + 1), and returns the names that ran")
    func runsPendingMigrations() async throws {
        let driver = FakeDriver()
        driver.recordedRows = [("2026_00", 1), ("2026_01", 4)]
        let migrator = Migrator(db: makeDatabase(driver), migrations: [
            FakeMigration(name: "2026_03"), FakeMigration(name: "2026_00"), FakeMigration(name: "2026_02"), FakeMigration(name: "2026_01"),
        ])
        #expect(try await migrator.migrate() == ["2026_02", "2026_03"])
        #expect(driver.sqls == [
            "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
            "SELECT MAX(batch) FROM migrations",
            "SELECT migration FROM migrations",
            "BEGIN IMMEDIATE",
            "SELECT 1 FROM migrations WHERE migration = ?",
            "CREATE TABLE \"t_2026_02\" (\"id\" INTEGER PRIMARY KEY AUTOINCREMENT)",
            insertSQL,
            "COMMIT",
            "BEGIN IMMEDIATE",
            "SELECT 1 FROM migrations WHERE migration = ?",
            "CREATE TABLE \"t_2026_03\" (\"id\" INTEGER PRIMARY KEY AUTOINCREMENT)",
            insertSQL,
            "COMMIT",
        ])
        let inserts = driver.entries.filter { $0.sql == insertSQL }.map(\.bindings)
        #expect(inserts == [[.string("2026_02"), .int(5)], [.string("2026_03"), .int(5)]])
    }

    @Test("uses batch 1 when the table is empty")
    func firstBatchIsOne() async throws {
        let driver = FakeDriver()
        _ = try await Migrator(db: makeDatabase(driver), migrations: [FakeMigration(name: "a")]).migrate()
        #expect(driver.entries.first { $0.sql == insertSQL }?.bindings == [.string("a"), .int(1)])
    }

    @Test("takes a lock in each transaction (pg_advisory_xact_lock on postgres; BEGIN IMMEDIATE on sqlite) and checks again that the migration did not run, so two processes never run one migration twice")
    func locksAndChecksAgain() async throws {
        let postgres = FakeDriver(dialect: .postgres)
        let migrator = Migrator(db: makeDatabase(postgres), migrations: [FakeMigration(name: "a"), FakeMigration(name: "b")])
        #expect(try await migrator.migrate() == ["a", "b"])
        #expect(postgres.sqls == [
            "SELECT 1 FROM information_schema.tables WHERE table_schema = current_schema() AND table_name = $1",
            "SELECT MAX(batch) FROM migrations",
            "SELECT migration FROM migrations",
            "BEGIN",
            lockSQL,
            "SELECT 1 FROM migrations WHERE migration = $1",
            "CREATE TABLE \"t_a\" (\"id\" bigint GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY)",
            "INSERT INTO migrations (migration, batch) VALUES ($1, $2)",
            "COMMIT",
            "BEGIN",
            lockSQL,
            "SELECT 1 FROM migrations WHERE migration = $1",
            "CREATE TABLE \"t_b\" (\"id\" bigint GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY)",
            "INSERT INTO migrations (migration, batch) VALUES ($1, $2)",
            "COMMIT",
        ])

        let sqlite = FakeDriver(dialect: .sqlite)
        _ = try await Migrator(db: makeDatabase(sqlite), migrations: [FakeMigration(name: "a")]).migrate()
        #expect(sqlite.sqls.contains("BEGIN IMMEDIATE"))
        #expect(sqlite.sqls.contains { $0.contains("pg_advisory") } == false)
    }

    @Test("skips a migration that another process ran while this one waited for the lock")
    func skipsWhenRanMeanwhile() async throws {
        let driver = FakeDriver(dialect: .postgres)
        driver.ranMeanwhile = ["a"]
        let migrator = Migrator(db: makeDatabase(driver), migrations: [FakeMigration(name: "a"), FakeMigration(name: "b")])
        #expect(try await migrator.migrate() == ["b"])
        #expect(driver.sqls.contains("CREATE TABLE \"t_a\" (\"id\" bigint GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY)") == false)
        let inserts = driver.entries.filter { $0.sql.hasPrefix("INSERT INTO migrations") }.map(\.bindings)
        #expect(inserts == [[.string("b"), .int(1)]])
        // The transaction of "a" still ends with COMMIT.
        #expect(driver.sqls.filter { $0 == "COMMIT" }.count == 2)
    }

    @Test("when a migration throws, rolls back that migration, keeps the earlier ones and throws MigrationError(migration:message:)")
    func rollsBackAFailingMigration() async throws {
        let driver = FakeDriver()
        let migrator = Migrator(db: makeDatabase(driver), migrations: [
            FakeMigration(name: "a"), FakeMigration(name: "b", failing: true), FakeMigration(name: "c"),
        ])
        await #expect(throws: MigrationError(migration: "b", message: String(describing: Boom()), completed: ["a"])) {
            _ = try await migrator.migrate()
        }
        #expect(driver.sqls == [
            "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
            "SELECT MAX(batch) FROM migrations",
            "SELECT migration FROM migrations",
            "BEGIN IMMEDIATE",
            "SELECT 1 FROM migrations WHERE migration = ?",
            "CREATE TABLE \"t_a\" (\"id\" INTEGER PRIMARY KEY AUTOINCREMENT)",
            insertSQL,
            "COMMIT",
            "BEGIN IMMEDIATE",
            "SELECT 1 FROM migrations WHERE migration = ?",
            "CREATE TABLE \"t_b\" (\"id\" INTEGER PRIMARY KEY AUTOINCREMENT)",
            "ROLLBACK",
        ])
    }

    @Test("the MigrationError carries the names that committed in this run")
    func errorCarriesTheCompletedNames() async throws {
        let driver = FakeDriver()
        let migrator = Migrator(db: makeDatabase(driver), migrations: [
            FakeMigration(name: "a"), FakeMigration(name: "b"), FakeMigration(name: "c", failing: true), FakeMigration(name: "d"),
        ])
        do {
            _ = try await migrator.migrate()
            Issue.record("migrate must throw")
        } catch let error as MigrationError {
            #expect(error.migration == "c")
            #expect(error.completed == ["a", "b"])
        }
        // A failure of the first migration has nothing completed.
        let first = Migrator(db: makeDatabase(FakeDriver()), migrations: [FakeMigration(name: "a", failing: true)])
        do {
            _ = try await first.migrate()
            Issue.record("migrate must throw")
        } catch let error as MigrationError {
            #expect(error.completed.isEmpty)
        }
    }

    @Test("turns the error of up into the message of the MigrationError")
    func messageOfAFailure() async throws {
        struct Failing: Migration {
            let name = "x"
            func up(_ schema: Schema) async throws {
                throw DatabaseError(kind: .query, message: "bad", sql: "SELECT 1")
            }
        }
        let migrator = Migrator(db: makeDatabase(FakeDriver()), migrations: [Failing()])
        do {
            _ = try await migrator.migrate()
            Issue.record("migrate must throw")
        } catch let error as MigrationError {
            #expect(error.migration == "x")
            #expect(error.message == "bad (SQL: SELECT 1)")
        }
    }

    @Test("returns an empty list when nothing is pending")
    func nothingPending() async throws {
        let driver = FakeDriver()
        driver.recordedRows = [("a", 1)]
        let migrator = Migrator(db: makeDatabase(driver), migrations: [FakeMigration(name: "a")])
        #expect(try await migrator.migrate().isEmpty)
        #expect(driver.sqls.contains("BEGIN IMMEDIATE") == false)
        #expect(try await Migrator(db: makeDatabase(FakeDriver()), migrations: []).migrate().isEmpty)
    }
}

@Suite("migrations.status")
struct StatusContract {
    @Test("lists the migrations in name order with ran and batch from the migrations table")
    func listsTheState() async throws {
        let driver = FakeDriver()
        driver.recordedRows = [("a", 1), ("c", 2)]
        let migrator = Migrator(db: makeDatabase(driver), migrations: [
            FakeMigration(name: "c"), FakeMigration(name: "b"), FakeMigration(name: "a"),
        ])
        #expect(try await migrator.status() == [
            MigrationStatus(name: "a", ran: true, batch: 1),
            MigrationStatus(name: "b", ran: false, batch: nil),
            MigrationStatus(name: "c", ran: true, batch: 2),
        ])
    }

    @Test("shows every migration as pending when the table does not exist")
    func pendingWithoutTable() async throws {
        let driver = FakeDriver()
        driver.tableExists = false
        driver.recordedRows = [("a", 1)]
        let migrator = Migrator(db: makeDatabase(driver), migrations: [FakeMigration(name: "a"), FakeMigration(name: "b")])
        #expect(try await migrator.status() == [
            MigrationStatus(name: "a", ran: false, batch: nil),
            MigrationStatus(name: "b", ran: false, batch: nil),
        ])
        #expect(driver.sqls.contains { $0.contains("FROM migrations") } == false)
    }
}

@Suite("migrations.fresh")
struct FreshContract {
    @Test("runs Schema.dropAllTables and then migrate")
    func dropsThenMigrates() async throws {
        let driver = FakeDriver()
        driver.tables = ["users", "migrations"]
        driver.tableExists = false
        let migrator = Migrator(db: makeDatabase(driver), migrations: [FakeMigration(name: "a")])
        #expect(try await migrator.fresh() == ["a"])
        let sqls = driver.sqls
        #expect(Array(sqls.prefix(6)) == [
            "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite!_%' ESCAPE '!'",
            "PRAGMA foreign_keys = OFF",
            "DROP TABLE \"users\"",
            "DROP TABLE \"migrations\"",
            "PRAGMA foreign_keys = ON",
            "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
        ])
        #expect(sqls.contains("BEGIN IMMEDIATE"))
        #expect(sqls.contains { $0.hasPrefix("CREATE TABLE \"migrations\"") })
    }
}

@Suite("migrations.migrationErrorDescription")
struct MigrationErrorDescriptionContract {
    @Test("returns \"Migration <name> failed: <message>\"")
    func describesTheError() async throws {
        let error = MigrationError(migration: "2026_01_create_users", message: "boom")
        #expect(error.description == "Migration 2026_01_create_users failed: boom")
        #expect("\(error)" == "Migration 2026_01_create_users failed: boom")
    }
}

@Suite("migrations invariants")
struct Invariants {
    @Test("A migration name is recorded only when its transaction commits.")
    func recordedOnlyOnCommit() async throws {
        // 1. The INSERT is inside BEGIN ... COMMIT.
        let ok = FakeDriver()
        _ = try await Migrator(db: makeDatabase(ok), migrations: [FakeMigration(name: "a")]).migrate()
        let sqls = ok.sqls
        let begin = try #require(sqls.firstIndex(of: "BEGIN IMMEDIATE"))
        let insert = try #require(sqls.firstIndex(of: insertSQL))
        let commit = try #require(sqls.firstIndex(of: "COMMIT"))
        #expect(begin < insert && insert < commit)

        // 2. A failing up writes no row.
        let failing = FakeDriver()
        _ = try? await Migrator(db: makeDatabase(failing), migrations: [FakeMigration(name: "a", failing: true)]).migrate()
        #expect(failing.sqls.contains(insertSQL) == false)
        #expect(failing.sqls.last == "ROLLBACK")

        // 3. A failing COMMIT ends with ROLLBACK and the error.
        let badCommit = FakeDriver()
        badCommit.failingPrefixes = ["COMMIT": DatabaseError(kind: .transaction, message: "busy")]
        await #expect(throws: DatabaseError.self) {
            _ = try await Migrator(db: makeDatabase(badCommit), migrations: [FakeMigration(name: "a")]).migrate()
        }
        #expect(badCommit.sqls.last == "ROLLBACK")
    }
}
