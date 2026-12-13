// Contract tests for migrations. Turn each disabled ("todo") test into a real one before you implement.

import Testing
@testable import LaraswiftMigrations

@Suite("migrations.makeMigrator")
struct MakeMigratorContract {
    @Test("sorts the migrations by name", .disabled("todo"))
    func sortsTheMigrationsByName() async throws {}
}

@Suite("migrations.problems")
struct ProblemsContract {
    @Test("reports each empty name and each name that is registered more than once", .disabled("todo"))
    func reportsEachEmptyNameAndEachNameThatIsRegisteredMoreThanOnce() async throws {}

    @Test("returns an empty list when the names are good", .disabled("todo"))
    func returnsAnEmptyListWhenTheNamesAreGood() async throws {}
}

@Suite("migrations.migrate")
struct MigrateContract {
    @Test("creates the migrations table (id, migration, batch) when it is missing", .disabled("todo"))
    func createsTheMigrationsTableIdMigrationBatchWhenItIsMissing() async throws {}

    @Test("runs each pending migration in name order in its own transaction, records its name with one batch number for the whole run (the highest batch + 1), and returns the names that ran", .disabled("todo"))
    func runsEachPendingMigrationInNameOrderInItsOwnTransactionRecord() async throws {}

    @Test("takes a lock in each transaction (pg_advisory_xact_lock on postgres; BEGIN IMMEDIATE on sqlite) and checks again that the migration did not run, so two processes never run one migration twice", .disabled("todo"))
    func takesALockInEachTransactionPgAdvisoryXactLockOnPostgresBegin() async throws {}

    @Test("when a migration throws, rolls back that migration, keeps the earlier ones and throws MigrationError(migration:message:)", .disabled("todo"))
    func whenAMigrationThrowsRollsBackThatMigrationKeepsTheEarlierOne() async throws {}

    @Test("returns an empty list when nothing is pending", .disabled("todo"))
    func returnsAnEmptyListWhenNothingIsPending() async throws {}
}

@Suite("migrations.status")
struct StatusContract {
    @Test("lists the migrations in name order with ran and batch from the migrations table", .disabled("todo"))
    func listsTheMigrationsInNameOrderWithRanAndBatchFromTheMigration() async throws {}

    @Test("shows every migration as pending when the table does not exist", .disabled("todo"))
    func showsEveryMigrationAsPendingWhenTheTableDoesNotExist() async throws {}
}

@Suite("migrations.fresh")
struct FreshContract {
    @Test("runs Schema.dropAllTables and then migrate", .disabled("todo"))
    func runsSchemaDropalltablesAndThenMigrate() async throws {}
}

@Suite("migrations.migrationErrorDescription")
struct MigrationErrorDescriptionContract {
    @Test("returns \"Migration <name> failed: <message>\"", .disabled("todo"))
    func returnsMigrationNameFailedMessage() async throws {}
}

@Suite("migrations invariants")
struct Invariants {
    @Test("A migration name is recorded only when its transaction commits.", .disabled("todo"))
    func aMigrationNameIsRecordedOnlyWhenItsTransactionCommits() async throws {}
}
