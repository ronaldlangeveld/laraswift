// Contract tests for database-package. Turn each disabled ("todo") test into a real one before you implement.

import Testing
@testable import LaraswiftDatabasePackage

@Suite("database-package.makePackage")
struct MakePackageContract {
    @Test("keeps the migrations for the migrator", .disabled("todo"))
    func keepsTheMigrationsForTheMigrator() async throws {}
}

@Suite("database-package.name")
struct NameContract {
    @Test("returns \"database\"", .disabled("todo"))
    func returnsDatabase() async throws {}
}

@Suite("database-package.register")
struct RegisterContract {
    @Test("registers the driver from DATABASE_URL: postgres:// and postgresql:// give PostgresDriver (pool size DB_POOL_SIZE, 1 to 100, default 10), sqlite: gives SQLiteDriver", .disabled("todo"))
    func registersTheDriverFromDatabaseUrlPostgresAndPostgresqlGivePo() async throws {}

    @Test("reports \"DATABASE_URL is not set.\", \"DATABASE_URL must start with postgres://, postgresql:// or sqlite:.\", an invalid DB_POOL_SIZE and the driver configuration message as boot problems", .disabled("todo"))
    func reportsDatabaseUrlIsNotSetDatabaseUrlMustStartWithPostgresPo() async throws {}

    @Test("registers the Database service over the driver and the app WallClock, and a background task that runs driver.run()", .disabled("todo"))
    func registersTheDatabaseServiceOverTheDriverAndTheAppWallclockAn() async throws {}

    @Test("registers the check \"database\": it reports the migrator problems and \"Database: cannot connect: <message>\" when SELECT 1 fails, and when DB_MIGRATE is auto it runs the pending migrations and reports a MigrationError as a problem", .disabled("todo"))
    func registersTheCheckDatabaseItReportsTheMigratorProblemsAndData() async throws {}

    @Test("registers the commands migrate, migrate:status and migrate:fresh {--force}", .disabled("todo"))
    func registersTheCommandsMigrateMigrateStatusAndMigrateFreshForce() async throws {}
}

@Suite("database-package.appDB")
struct AppDBContract {
    @Test("returns the Database service", .disabled("todo"))
    func returnsTheDatabaseService() async throws {}

    @Test("stops the process with \"Database is not registered. Add DatabasePackage to Options.packages.\" when it is missing", .disabled("todo"))
    func stopsTheProcessWithDatabaseIsNotRegisteredAddDatabasepackage() async throws {}
}

@Suite("database-package invariants")
struct Invariants {
    @Test("migrate prints \"Migrated: <name>\" for each migration or \"Nothing to migrate.\", and returns 1 with the error text on a MigrationError.", .disabled("todo"))
    func migratePrintsMigratedNameForEachMigrationOrNothingToMigrateA() async throws {}

    @Test("migrate:status prints a table with the columns Migration, Ran? (Yes or Pending) and Batch.", .disabled("todo"))
    func migrateStatusPrintsATableWithTheColumnsMigrationRanYesOrPend() async throws {}

    @Test("migrate:fresh returns 1 with \"Refused: APP_ENV is production. Use --force.\" when APP_ENV is production and --force is not given; otherwise it prints \"Dropped all tables.\" and the migrated names.", .disabled("todo"))
    func migrateFreshReturns1WithRefusedAppEnvIsProductionUseForceWhe() async throws {}
}
