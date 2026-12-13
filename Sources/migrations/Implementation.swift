import LaraswiftDatabase
import LaraswiftSchema
import LaraswiftSql

/// Runs the registered migrations of an app.
public struct Migrator: Sendable {
    // stored properties

    /// A migrator for these migrations.
    public init(db: Database, migrations: [any Migration]) {
        fatalError("NOT_IMPLEMENTED: migrations.makeMigrator")
    }

    /// The registration problems.
    public func problems() -> [String] {
        fatalError("NOT_IMPLEMENTED: migrations.problems")
    }

    /// Runs the pending migrations.
    public func migrate() async throws -> [String] {
        fatalError("NOT_IMPLEMENTED: migrations.migrate")
    }

    /// The state of every registered migration.
    public func status() async throws -> [MigrationStatus] {
        fatalError("NOT_IMPLEMENTED: migrations.status")
    }

    /// Drops every table, then migrates.
    public func fresh() async throws -> [String] {
        fatalError("NOT_IMPLEMENTED: migrations.fresh")
    }
}

extension MigrationError {

    /// The error text.
    public var description: String {
        fatalError("NOT_IMPLEMENTED: migrations.migrationErrorDescription")
    }
}
