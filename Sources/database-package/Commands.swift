import LaraswiftConsole
import LaraswiftKernel
import LaraswiftMigrations

/// migrate: runs the pending migrations.
struct MigrateCommand: Command {
    let app: App
    let migrations: [any Migration]

    var signature: String { "migrate" }
    var description: String { "Run the pending database migrations" }

    func run(_ input: CommandInput, _ output: CommandOutput) async throws -> Int32 {
        do {
            let names = try await Migrator(db: app.db, migrations: migrations).migrate()
            printMigrated(names, to: output, emptyText: "Nothing to migrate.")
            return 0
        } catch let error as MigrationError {
            printMigrated(error.completed, to: output, emptyText: nil)
            output.error(error.description)
            return 1
        }
    }
}

/// migrate:status: shows which migrations ran.
struct MigrateStatusCommand: Command {
    let app: App
    let migrations: [any Migration]

    var signature: String { "migrate:status" }
    var description: String { "Show the status of each migration" }

    func run(_ input: CommandInput, _ output: CommandOutput) async throws -> Int32 {
        do {
            let statuses = try await Migrator(db: app.db, migrations: migrations).status()
            output.table(
                headers: ["Migration", "Ran?", "Batch"],
                rows: statuses.map { [$0.name, $0.ran ? "Yes" : "Pending", $0.batch.map(String.init) ?? ""] }
            )
            return 0
        } catch let error as MigrationError {
            output.error(error.description)
            return 1
        }
    }
}

/// migrate:fresh: drops every table, then migrates.
struct MigrateFreshCommand: Command {
    let app: App
    let migrations: [any Migration]

    var signature: String { "migrate:fresh {--force}" }
    var description: String { "Drop all tables and run all migrations again" }

    func run(_ input: CommandInput, _ output: CommandOutput) async throws -> Int32 {
        if app.config.app.environment == "production", !input.flag("force") {
            output.error("Refused: APP_ENV is production. Use --force.")
            return 1
        }
        do {
            let names = try await Migrator(db: app.db, migrations: migrations).fresh()
            output.info("Dropped all tables.")
            printMigrated(names, to: output, emptyText: nil)
            return 0
        } catch let error as MigrationError {
            output.info("Dropped all tables.")
            printMigrated(error.completed, to: output, emptyText: nil)
            output.error(error.description)
            return 1
        }
    }
}

private func printMigrated(_ names: [String], to output: CommandOutput, emptyText: String?) {
    if names.isEmpty {
        if let emptyText { output.line(emptyText) }
        return
    }
    for name in names {
        output.info("Migrated: \(name)")
    }
}
