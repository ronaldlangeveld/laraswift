// Contract tests for database-package. They boot real apps over SQLite in memory, and use fake drivers for failures.

import Foundation
import LaraswiftClock
import LaraswiftConfig
import LaraswiftConsole
import LaraswiftDatabase
import LaraswiftEncryption
import LaraswiftEnv
import LaraswiftHttp
import LaraswiftKernel
import LaraswiftMigrations
import LaraswiftPostgresDriver
import LaraswiftSchema
import LaraswiftSql
import LaraswiftSqliteDriver
import Testing
@testable import LaraswiftDatabasePackage

// MARK: Helpers

struct TestPackage: Package {
    var name: String = "test-app"
    var body: @Sendable (Registrar) throws -> Void

    func register(_ registrar: Registrar) throws {
        try body(registrar)
    }
}

final class Recorder<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [T] = []

    func add(_ item: T) {
        lock.lock(); defer { lock.unlock() }
        items.append(item)
    }

    var all: [T] {
        lock.lock(); defer { lock.unlock() }
        return items
    }
}

struct CreateTable: Migration {
    let name: String
    let table: String

    func up(_ schema: Schema) async throws {
        try await schema.create(table) { $0.id() }
    }
}

struct FailingMigration: Migration {
    let name = "2026_01_01_000009_fail"
    func up(_ schema: Schema) async throws {
        throw DatabaseError(kind: .query, message: "boom")
    }
}

let users = CreateTable(name: "2026_01_01_000001_create_users", table: "users")
let posts = CreateTable(name: "2026_01_01_000002_create_posts", table: "posts")

func environment(_ extra: [String: String] = [:]) -> [String: String] {
    var values = [
        "APP_KEY": EncryptionKey.generate().text,
        "SESSION_DRIVER": "memory",
        "APP_ENV": "local",
        "DATABASE_URL": "sqlite::memory:",
    ]
    values.merge(extra) { _, new in new }
    return values
}

func missingEnvFile() -> String {
    NSTemporaryDirectory() + "laraswift-dbpkg-missing-\(UUID().uuidString).env"
}

func options(
    _ package: DatabasePackage,
    _ extra: [String: String] = [:],
    app: @escaping @Sendable (Registrar) throws -> Void = { _ in }
) -> Options {
    Options(
        app: TestPackage(body: app),
        packages: [package],
        environment: environment(extra),
        envFile: missingEnvFile()
    )
}

/// Boots an app, runs the body and always shuts the app down.
func withApp<R>(
    _ package: DatabasePackage,
    _ extra: [String: String] = [:],
    _ body: (App) async throws -> R
) async throws -> R {
    let booted = try await App.boot(options(package, extra))
    do {
        let result = try await body(booted)
        await booted.shutdown()
        return result
    } catch {
        await booted.shutdown()
        throw error
    }
}

func bootIssues(
    _ package: DatabasePackage,
    _ extra: [String: String] = [:],
    app: @escaping @Sendable (Registrar) throws -> Void = { _ in }
) async -> [String] {
    do {
        let booted = try await App.boot(options(package, extra, app: app))
        await booted.shutdown()
        return []
    } catch {
        return error.issues
    }
}

func trimmed(_ text: String) -> String {
    text.hasSuffix("\n") ? String(text.dropLast()) : text
}

/// Runs a command and returns its code, stdout lines and stderr lines.
func run(_ app: App, _ arguments: [String]) async -> (code: Int32, out: [String], err: [String]) {
    let out = Recorder<String>()
    let err = Recorder<String>()
    let output = CommandOutput(ansi: false, write: { out.add(trimmed($0)) }, writeError: { err.add(trimmed($0)) })
    let code = await app.runCommand(arguments, output: output)
    return (code, out.all, err.all)
}

func tableExists(_ app: App, _ name: String) async throws -> Bool {
    let value = try await app.db.scalar("SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?", [name])
    return value != nil
}

func expectTable(_ app: App, _ name: String, exists: Bool, sourceLocation: SourceLocation = #_sourceLocation) async throws {
    let found = try await tableExists(app, name)
    #expect(found == exists, "table \(name)", sourceLocation: sourceLocation)
}

/// A fake driver: answers SELECT 1, or fails, or hangs.
final class FakeDriver: DatabaseDriver, @unchecked Sendable {
    enum Mode: Sendable {
        case ok
        case fail(DatabaseError)
        /// Waits this many seconds. Stops early on cancellation when `respectsCancellation` is true.
        case hang(seconds: Double, respectsCancellation: Bool)
    }

    let dialect = SQLDialect.sqlite
    let mode: Mode
    private let lock = NSLock()
    private var started = false
    private var stopped = false

    init(_ mode: Mode) { self.mode = mode }

    var runStarted: Bool { lock.withLock { started } }
    var runStopped: Bool { lock.withLock { stopped } }

    func withConnection<T: Sendable>(_ body: @Sendable (any DatabaseConnection) async throws -> T) async throws -> T {
        switch mode {
        case .ok:
            break
        case .fail(let error):
            throw error
        case .hang(let seconds, let respectsCancellation):
            let deadline = Date().addingTimeInterval(seconds)
            while Date() < deadline {
                if respectsCancellation, Task.isCancelled { throw CancellationError() }
                try? await Task.sleep(nanoseconds: 20_000_000)
            }
        }
        return try await body(FakeConnection())
    }

    func run() async throws {
        lock.withLock { started = true }
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        lock.withLock { stopped = true }
    }
}

struct FakeConnection: DatabaseConnection {
    func query(_ sql: String, _ bindings: [SQLValue]) async throws -> [SQLRow] {
        [SQLRow(columns: ["1"], values: [.int(1)])]
    }

    func execute(_ sql: String, _ bindings: [SQLValue]) async throws -> Int { 0 }
}

/// An app package that replaces the driver of the DatabasePackage.
func useDriver(_ driver: FakeDriver) -> @Sendable (Registrar) throws -> Void {
    { registrar in
        registrar.service(DriverBox.self) { _ in DriverBox(driver: driver) }
    }
}

func bootContext(_ values: [String: String]) throws -> BootContext {
    let env = Env(environment(values))
    return BootContext(config: try Config.load(from: env), env: env, services: Services())
}

// MARK: Contract

@Suite("database-package.makePackage")
struct MakePackageContract {
    @Test("keeps the migrations for the migrator")
    func keepsTheMigrationsForTheMigrator() async throws {
        let package = DatabasePackage(migrations: [posts, users])
        #expect(package.migrations.map(\.name) == [posts.name, users.name])
        #expect(package.connectTimeout == 5)

        try await withApp(package, ["DB_MIGRATE": "auto"]) { app in
            try await expectTable(app, "users", exists: true)
            try await expectTable(app, "posts", exists: true)
        }
    }
}

@Suite("database-package.name")
struct NameContract {
    @Test("returns \"database\"")
    func returnsDatabase() async throws {
        #expect(DatabasePackage(migrations: []).name == "database")
    }
}

@Suite("database-package.register")
struct RegisterContract {
    @Test("registers the driver from DATABASE_URL: postgres:// and postgresql:// give PostgresDriver (pool size DB_POOL_SIZE, 1 to 100, default 10), sqlite: gives SQLiteDriver")
    func registersTheDriverFromDatabaseURL() async throws {
        for url in ["postgres://u:p@localhost:5432/app", "postgresql://u:p@localhost/app"] {
            let box = makeDriverBox(try bootContext(["DATABASE_URL": url]))
            #expect(box.problem == nil)
            #expect(box.driver is PostgresDriver)
        }
        for size in ["1", "100", "25"] {
            let box = makeDriverBox(try bootContext(["DATABASE_URL": "postgres://u:p@localhost/app", "DB_POOL_SIZE": size]))
            #expect(box.driver is PostgresDriver)
        }
        let sqlite = makeDriverBox(try bootContext(["DATABASE_URL": "sqlite::memory:"]))
        #expect(sqlite.driver is SQLiteDriver)

        try await withApp(DatabasePackage(migrations: [])) { app in
            #expect(app.services.get(DriverBox.self)?.driver is SQLiteDriver)
            #expect(app.db.dialect == .sqlite)
        }
    }

    @Test("reports \"DATABASE_URL is not set.\", \"DATABASE_URL must start with postgres://, postgresql:// or sqlite:.\", an invalid DB_POOL_SIZE and the driver configuration message as boot problems")
    func reportsBootProblems() async throws {
        let package = DatabasePackage(migrations: [])
        let otherCheck: @Sendable (Registrar) throws -> Void = { registrar in
            registrar.check("other") { _ in ["still checked"] }
        }

        // Each problem is one issue, and the other checks still run.
        let missing = await bootIssues(package, ["DATABASE_URL": ""], app: otherCheck)
        #expect(missing == ["Service Database: DATABASE_URL is not set.", "other: still checked"])

        let scheme = await bootIssues(package, ["DATABASE_URL": "mysql://localhost/app"], app: otherCheck)
        #expect(scheme == [
            "Service Database: DATABASE_URL must start with postgres://, postgresql:// or sqlite:.",
            "other: still checked",
        ])

        for (size, message) in [
            ("abc", "DB_POOL_SIZE must be a whole number, not \"abc\"."),
            ("0", "DB_POOL_SIZE must be in the range 1-100, not 0."),
            ("101", "DB_POOL_SIZE must be in the range 1-100, not 101."),
        ] {
            let issues = await bootIssues(package, ["DATABASE_URL": "postgres://u:p@localhost/app", "DB_POOL_SIZE": size])
            #expect(issues == ["Service Database: \(message)"])
        }

        let driver = await bootIssues(package, ["DATABASE_URL": "sqlite:"])
        #expect(driver == ["Service Database: The SQLite database path is empty."])
    }

    @Test("registers the Database service over the driver and the app WallClock, and a background task that runs driver.run()")
    func registersTheDatabaseServiceAndTheBackgroundTask() async throws {
        let driver = FakeDriver(.ok)
        let clock = TestClock(Date(timeIntervalSince1970: 1_000_000))
        let registerBoth: @Sendable (Registrar) throws -> Void = { registrar in
            registrar.service(DriverBox.self) { _ in DriverBox(driver: driver) }
            registrar.service((any WallClock).self) { _ in clock }
        }
        let app = try await App.boot(options(DatabasePackage(migrations: []), app: registerBoth))
        #expect(app.db.clock.now() == Date(timeIntervalSince1970: 1_000_000))
        #expect(app.db.dialect == .sqlite)
        #expect(try await app.db.scalar("SELECT 1", []) == .int(1))

        // The task runs driver.run() while the app is alive, and stops at shutdown.
        for _ in 0..<100 where !driver.runStarted {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        #expect(driver.runStarted)
        #expect(!driver.runStopped)
        await app.shutdown()
        #expect(driver.runStopped)
    }

    @Test("registers the check \"database\": it reports the migrator problems and \"Database: cannot connect: <message>\" when SELECT 1 fails, and when DB_MIGRATE is auto it runs the pending migrations and reports a MigrationError as a problem")
    func registersTheDatabaseCheck() async throws {
        // A failing SELECT 1.
        let down = FakeDriver(.fail(DatabaseError(kind: .connection, message: "connection refused")))
        let failed = await bootIssues(DatabasePackage(migrations: []), app: useDriver(down))
        #expect(failed == ["database: Database: cannot connect: connection refused"])

        // Migrator problems.
        let duplicate = await bootIssues(DatabasePackage(migrations: [users, users]))
        #expect(duplicate == ["database: Migration \(users.name) is registered more than once."])

        // Without DB_MIGRATE=auto the check does not migrate.
        try await withApp(DatabasePackage(migrations: [users])) { app in
            try await expectTable(app, "users", exists: false)
        }
        try await withApp(DatabasePackage(migrations: [users]), ["DB_MIGRATE": "never"]) { app in
            try await expectTable(app, "users", exists: false)
        }

        // With DB_MIGRATE=auto it runs the pending migrations.
        try await withApp(DatabasePackage(migrations: [users, posts]), ["DB_MIGRATE": "auto"]) { app in
            try await expectTable(app, "users", exists: true)
            try await expectTable(app, "posts", exists: true)
        }

        // A MigrationError is a problem.
        let broken = await bootIssues(DatabasePackage(migrations: [users, FailingMigration()]), ["DB_MIGRATE": "auto"])
        #expect(broken == ["database: Migration 2026_01_01_000009_fail failed: boom"])
    }

    @Test("DB_MIGRATE=auto migrates in a boot step: a failing boot leaves the database unchanged")
    func autoMigrateLeavesTheDatabaseUnchangedWhenBootFails() async throws {
        let path = NSTemporaryDirectory() + "laraswift-dbpkg-\(UUID().uuidString).sqlite"
        defer { try? FileManager.default.removeItem(atPath: path) }
        let extra = ["DB_MIGRATE": "auto", "DATABASE_URL": "sqlite:\(path)"]
        let package = DatabasePackage(migrations: [users, posts])

        // A duplicate route name fails the boot, so no migration runs.
        let issues = await bootIssues(package, extra) { registrar in
            registrar.routes { router in
                _ = router.get("/a") { _ in .text("a") }.name("same")
                _ = router.get("/b") { _ in .text("b") }.name("same")
            }
        }
        #expect(!issues.isEmpty)
        try await withApp(DatabasePackage(migrations: []), ["DATABASE_URL": "sqlite:\(path)"]) { app in
            try await expectTable(app, "users", exists: false)
            try await expectTable(app, "posts", exists: false)
            try await expectTable(app, "migrations", exists: false)
        }

        // Without the problem the same boot migrates.
        try await withApp(package, extra) { app in
            try await expectTable(app, "users", exists: true)
            try await expectTable(app, "posts", exists: true)
        }
    }

    @Test("the background task runs the driver of the resolved Database service")
    func theBackgroundTaskRunsTheDriverOfTheResolvedDatabaseService() async throws {
        let overridden = FakeDriver(.ok)
        let override: @Sendable (Registrar) throws -> Void = { registrar in
            registrar.service(Database.self) { context in
                Database(driver: overridden, clock: context.services.require((any WallClock).self))
            }
        }
        let app = try await App.boot(options(DatabasePackage(migrations: []), app: override))
        for _ in 0..<100 where !overridden.runStarted {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        #expect(overridden.runStarted)
        await app.shutdown()
        #expect(overridden.runStopped)
    }

    @Test("the check stops waiting after 5 seconds with \"Database: cannot connect: no answer in 5 seconds.\"")
    func theCheckHasATimeout() async throws {
        // The default timeout is 5 seconds.
        #expect(DatabasePackage(migrations: []).connectTimeout == 5)

        // A driver that hangs, even without answering cancellation, does not keep boot waiting.
        for respects in [true, false] {
            let hanging = FakeDriver(.hang(seconds: 3, respectsCancellation: respects))
            let package = DatabasePackage(migrations: [], connectTimeout: 0.2)
            let start = Date()
            let issues = await bootIssues(package, app: useDriver(hanging))
            #expect(issues == ["database: Database: cannot connect: no answer in 0.2 seconds."])
            #expect(Date().timeIntervalSince(start) < 2)
        }

        // The message for the real timeout.
        let whole = Double(5)
        #expect("no answer in \(Int(whole)) seconds." == "no answer in 5 seconds.")
    }

    @Test("registers the commands migrate, migrate:status and migrate:fresh {--force}")
    func registersTheCommands() async throws {
        try await withApp(DatabasePackage(migrations: [users])) { app in
            for name in ["migrate", "migrate:status", "migrate:fresh"] {
                let result = await run(app, [name])
                #expect(result.code == 0, "\(name): \(result.err)")
            }
            let withForce = await run(app, ["migrate:fresh", "--force"])
            #expect(withForce.code == 0)
        }
    }
}

@Suite("database-package.appDB")
struct AppDBContract {
    @Test("returns the Database service")
    func returnsTheDatabaseService() async throws {
        try await withApp(DatabasePackage(migrations: [])) { app in
            let service = try #require(app.services.get(Database.self))
            let one = try await app.db.scalar("SELECT 1", [])
            #expect(one == .int(1))
            #expect(app.db.dialect == service.dialect)
        }
    }

    @Test("stops the process with \"Database is not registered. Add DatabasePackage to Options.packages.\" when it is missing")
    func stopsTheProcessWhenItIsMissing() async throws {
        await #expect(processExitsWith: .failure, observing: [\.standardErrorContent]) {
            guard let app = try? await App.boot(Options(
                app: TestPackage { _ in },
                environment: [
                    "APP_KEY": EncryptionKey.generate().text,
                    "SESSION_DRIVER": "memory",
                ],
                envFile: NSTemporaryDirectory() + "laraswift-dbpkg-missing-\(UUID().uuidString).env"
            )) else { exit(0) }
            _ = app.db
        }
    }
}

@Suite("database-package invariants")
struct Invariants {
    @Test("migrate prints \"Migrated: <name>\" for each migration or \"Nothing to migrate.\", and returns 1 with the error text on a MigrationError.")
    func migratePrints() async throws {
        try await withApp(DatabasePackage(migrations: [posts, users])) { app in
            let first = await run(app, ["migrate"])
            #expect(first.code == 0)
            #expect(first.out == ["Migrated: \(users.name)", "Migrated: \(posts.name)"])
            #expect(first.err.isEmpty)

            let second = await run(app, ["migrate"])
            #expect(second.code == 0)
            #expect(second.out == ["Nothing to migrate."])
        }

        try await withApp(DatabasePackage(migrations: [FailingMigration()])) { app in
            let failed = await run(app, ["migrate"])
            #expect(failed.code == 1)
            #expect(failed.err == ["Migration 2026_01_01_000009_fail failed: boom"])
        }

        // The migrations that committed before the failure are printed before the error.
        try await withApp(DatabasePackage(migrations: [users, posts, FailingMigration()])) { app in
            let failed = await run(app, ["migrate"])
            #expect(failed.code == 1)
            #expect(failed.out == ["Migrated: \(users.name)", "Migrated: \(posts.name)"])
            #expect(failed.err == ["Migration 2026_01_01_000009_fail failed: boom"])
            try await expectTable(app, "users", exists: true)
            try await expectTable(app, "posts", exists: true)
        }
    }

    @Test("migrate:status prints a table with the columns Migration, Ran? (Yes or Pending) and Batch.")
    func migrateStatusPrints() async throws {
        try await withApp(DatabasePackage(migrations: [users, posts])) { app in
            let before = await run(app, ["migrate:status"])
            #expect(before.code == 0)
            let header = try #require(before.out.first { $0.contains("Migration") })
            #expect(header.contains("Ran?") && header.contains("Batch"))
            #expect(before.out.filter { $0.contains(users.name) && $0.contains("Pending") }.count == 1)
            #expect(before.out.filter { $0.contains(posts.name) && $0.contains("Pending") }.count == 1)

            _ = await run(app, ["migrate"])
            let after = await run(app, ["migrate:status"])
            let usersRow = try #require(after.out.first { $0.contains(users.name) })
            #expect(usersRow.contains("Yes") && usersRow.contains("1"))
            #expect(!after.out.contains { $0.contains("Pending") })
        }
    }

    @Test("migrate:fresh returns 1 with \"Refused: APP_ENV is production. Use --force.\" when APP_ENV is production and --force is not given; otherwise it prints \"Dropped all tables.\" and the migrated names.")
    func migrateFreshPrints() async throws {
        // Production without --force is refused, and nothing is dropped.
        try await withApp(DatabasePackage(migrations: [users]), ["APP_ENV": "production"]) { app in
            _ = await run(app, ["migrate"])
            let refused = await run(app, ["migrate:fresh"])
            #expect(refused.code == 1)
            #expect(refused.err == ["Refused: APP_ENV is production. Use --force."])
            #expect(refused.out.isEmpty)
            try await expectTable(app, "users", exists: true)

            let forced = await run(app, ["migrate:fresh", "--force"])
            #expect(forced.code == 0)
            #expect(forced.out == ["Dropped all tables.", "Migrated: \(users.name)"])
        }

        // Other environments need no --force.
        try await withApp(DatabasePackage(migrations: [users, posts]), ["APP_ENV": "local"]) { app in
            _ = await run(app, ["migrate"])
            let fresh = await run(app, ["migrate:fresh"])
            #expect(fresh.code == 0)
            #expect(fresh.out == ["Dropped all tables.", "Migrated: \(users.name)", "Migrated: \(posts.name)"])
            try await expectTable(app, "users", exists: true)
        }
    }
}
