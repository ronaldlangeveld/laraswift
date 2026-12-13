import LaraswiftClock
import LaraswiftConfig
import LaraswiftConsole
import LaraswiftDatabase
import LaraswiftEnv
import LaraswiftHttp
import LaraswiftKernel
import LaraswiftMigrations
import LaraswiftPostgresDriver
import LaraswiftSqliteDriver
import Logging

/// Adds the database to an app.
public struct DatabasePackage: Package, Sendable {
    let migrations: [any Migration]
    /// How long the "database" check waits for SELECT 1. A driver can wait much longer
    /// (PostgresNIO waits 15 to 70 seconds for an unreachable server).
    let connectTimeout: Double

    /// The package with the app migrations.
    public init(migrations: [any Migration]) {
        self.init(migrations: migrations, connectTimeout: 5)
    }

    init(migrations: [any Migration], connectTimeout: Double) {
        self.migrations = migrations
        self.connectTimeout = connectTimeout
    }

    /// The package name.
    public var name: String { "database" }

    /// Registers the database services, task, check and commands.
    public func register(_ registrar: Registrar) throws {
        let migrations = migrations
        let connectTimeout = connectTimeout

        // The driver. A problem does not throw here: the Database factory throws it, so that
        // boot reports it once and the other checks still run.
        registrar.service(DriverBox.self) { context in
            makeDriverBox(context)
        }
        registrar.service(Database.self) { context in
            guard let box = context.services.get(DriverBox.self) else {
                throw DatabaseError(kind: .configuration, message: "The database driver is not registered.")
            }
            if let problem = box.problem { throw problem }
            guard let driver = box.driver else {
                throw DatabaseError(kind: .configuration, message: "The database driver is not available.")
            }
            return Database(driver: driver, clock: context.services.require((any WallClock).self))
        }

        // The driver of the resolved Database service, so that an override of Database gets its driver run.
        registrar.background("database") { app in
            guard let driver = app.services.get(Database.self)?.driver else { return }
            try await driver.run()
        }

        registrar.check("database") { app in
            await checkDatabase(app, migrations: migrations, timeout: connectTimeout)
        }

        // DB_MIGRATE=auto. A boot step, so that a failing boot leaves the database unchanged.
        registrar.bootStep("database") { app in
            await autoMigrate(app, migrations: migrations)
        }

        registrar.command { app in MigrateCommand(app: app, migrations: migrations) }
        registrar.command { app in MigrateStatusCommand(app: app, migrations: migrations) }
        registrar.command { app in MigrateFreshCommand(app: app, migrations: migrations) }
    }
}

extension App {

    /// The database of the app.
    public var db: Database {
        guard let database = services.get(Database.self) else {
            fatalError("Database is not registered. Add DatabasePackage to Options.packages.")
        }
        return database
    }
}

// MARK: Driver

/// The driver of the app, or the reason why there is none. A service, so the background task can find it.
struct DriverBox: Sendable {
    var driver: (any DatabaseDriver)?
    var problem: DatabaseError?
}

func makeDriverBox(_ context: BootContext) -> DriverBox {
    let url = context.env.string("DATABASE_URL") ?? ""
    if url.isEmpty {
        return DriverBox(problem: DatabaseError(kind: .configuration, message: "DATABASE_URL is not set."))
    }
    do {
        if url.hasPrefix("postgres://") || url.hasPrefix("postgresql://") {
            let poolSize = try poolSize(context.env)
            let logger = context.services.get(Logger.self) ?? Logger(label: "laraswift")
            return DriverBox(driver: try PostgresDriver(url: url, poolSize: poolSize, logger: logger))
        }
        if url.hasPrefix("sqlite:") {
            return DriverBox(driver: try SQLiteDriver(url: url))
        }
    } catch {
        return DriverBox(problem: error)
    }
    return DriverBox(problem: DatabaseError(
        kind: .configuration,
        message: "DATABASE_URL must start with postgres://, postgresql:// or sqlite:."
    ))
}

/// DB_POOL_SIZE: 1 to 100, default 10.
private func poolSize(_ env: Env) throws(DatabaseError) -> Int {
    let value: Int?
    do {
        value = try env.int("DB_POOL_SIZE")
    } catch {
        throw DatabaseError(kind: .configuration, message: "DB_POOL_SIZE must be a whole number, not \"\(error.value)\".")
    }
    guard let value else { return 10 }
    guard (1...100).contains(value) else {
        throw DatabaseError(kind: .configuration, message: "DB_POOL_SIZE must be in the range 1-100, not \(value).")
    }
    return value
}

// MARK: Check

private func checkDatabase(_ app: App, migrations: [any Migration], timeout: Double) async -> [String] {
    // Without a Database, boot already reported the reason.
    guard let database = app.services.get(Database.self) else { return [] }
    var problems = Migrator(db: database, migrations: migrations).problems()

    let outcome = await race(timeout: timeout) { try await database.scalar("SELECT 1", []) }
    switch outcome {
    case .value:
        break
    case .failed(let error):
        problems.append("Database: cannot connect: \(describe(error))")
        return problems
    case .timedOut:
        problems.append("Database: cannot connect: no answer in \(describeSeconds(timeout)) seconds.")
        return problems
    }

    return problems
}

// MARK: Boot step

/// Runs the pending migrations when DB_MIGRATE is auto. The kernel runs it only when boot has no other problem.
private func autoMigrate(_ app: App, migrations: [any Migration]) async -> [String] {
    guard app.services.get(Env.self)?.string("DB_MIGRATE") == "auto" else { return [] }
    guard let database = app.services.get(Database.self) else { return [] }
    do {
        _ = try await Migrator(db: database, migrations: migrations).migrate()
        return []
    } catch {
        return [describe(error)]
    }
}

private func describe(_ error: any Error) -> String {
    if let error = error as? DatabaseError { return error.description }
    if let error = error as? MigrationError { return error.description }
    return "\(error)"
}

private func describeSeconds(_ seconds: Double) -> String {
    seconds == seconds.rounded() ? "\(Int(seconds))" : "\(seconds)"
}
