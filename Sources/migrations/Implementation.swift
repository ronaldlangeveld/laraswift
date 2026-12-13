import LaraswiftDatabase
import LaraswiftSchema
import LaraswiftSql

/// Runs the registered migrations of an app.
public struct Migrator: Sendable {
    /// The advisory lock key on postgres: the ASCII text "LARASWIF" as one 64-bit number.
    static let lockKey: Int64 = 0x4C41_5241_5357_4946

    private let database: Database
    private let sorted: [any Migration]

    /// A migrator for these migrations.
    public init(db: Database, migrations: [any Migration]) {
        self.database = db
        self.sorted = migrations.sorted { $0.name < $1.name }
    }

    /// The registration problems.
    public func problems() -> [String] {
        var result: [String] = []
        var counts: [String: Int] = [:]
        var order: [String] = []
        for migration in sorted {
            let name = migration.name
            if name.isEmpty {
                result.append("A migration has an empty name.")
                continue
            }
            if counts[name] == nil { order.append(name) }
            counts[name, default: 0] += 1
        }
        for name in order where counts[name, default: 0] > 1 {
            result.append("Migration \(name) is registered more than once.")
        }
        return result
    }

    /// Runs the pending migrations.
    public func migrate() async throws -> [String] {
        try await ensureTable()
        let batch = try await nextBatch()
        let ran = Set(try await recordedNames())
        let dialect = database.dialect
        var done: [String] = []
        for migration in sorted where !ran.contains(migration.name) {
            let name = migration.name
            let didRun: Bool
            do {
                didRun = try await runOne(migration, name: name, batch: batch, dialect: dialect)
            } catch let error as MigrationError {
                // The migrations that committed in this run stay. The error reports them.
                var error = error
                error.completed = done
                throw error
            }
            if didRun { done.append(name) }
        }
        return done
    }

    /// Runs one migration in its own transaction. Returns false when another process ran it first.
    private func runOne(_ migration: any Migration, name: String, batch: Int, dialect: SQLDialect) async throws -> Bool {
        try await database.transaction { tx in
            if dialect == .postgres {
                _ = try await tx.rows("SELECT pg_advisory_xact_lock(\(Migrator.lockKey))", [])
            }
            // Another process can have run this migration while we waited for the lock.
            let existing = try await tx.rows("SELECT 1 FROM migrations WHERE migration = ?", [name])
            if !existing.isEmpty { return false }
            do {
                try await migration.up(Schema(tx))
            } catch {
                throw MigrationError(migration: name, message: String(describing: error))
            }
            _ = try await tx.execute("INSERT INTO migrations (migration, batch) VALUES (?, ?)", [name, batch])
            return true
        }
    }

    /// The state of every registered migration.
    public func status() async throws -> [MigrationStatus] {
        var batches: [String: Int] = [:]
        if try await Schema(database).hasTable("migrations") {
            for row in try await database.rows("SELECT migration, batch FROM migrations", []) {
                guard case .string(let name)? = row.value("migration") else { continue }
                batches[name] = Self.int(row.value("batch")) ?? 0
            }
        }
        return sorted.map { migration in
            let batch = batches[migration.name]
            return MigrationStatus(name: migration.name, ran: batch != nil, batch: batch)
        }
    }

    /// Drops every table, then migrates.
    public func fresh() async throws -> [String] {
        try await Schema(database).dropAllTables()
        return try await migrate()
    }

    // MARK: - Helpers

    /// Creates the migrations table when it is missing.
    private func ensureTable() async throws {
        let schema = Schema(database)
        if try await schema.hasTable("migrations") { return }
        do {
            try await schema.create("migrations") { table in
                table.id()
                table.string("migration").unique()
                table.integer("batch")
            }
        } catch {
            // Another process can have created the table after our check.
            if try await schema.hasTable("migrations") { return }
            throw error
        }
    }

    /// The highest batch number + 1, or 1 for an empty table.
    private func nextBatch() async throws -> Int {
        let highest = Self.int(try await database.scalar("SELECT MAX(batch) FROM migrations", [])) ?? 0
        return highest + 1
    }

    private func recordedNames() async throws -> [String] {
        try await database.rows("SELECT migration FROM migrations", []).compactMap { row in
            guard case .string(let name)? = row.value("migration") else { return nil }
            return name
        }
    }

    private static func int(_ value: SQLValue?) -> Int? {
        switch value {
        case .int(let number)?: return number
        case .double(let number)?: return Int(number)
        default: return nil
        }
    }
}

extension MigrationError {

    /// The error text.
    public var description: String {
        "Migration \(migration) failed: \(message)"
    }
}
