import Foundation
import LaraswiftDatabase
import LaraswiftSql

/// Runs portable DDL statements on a database.
public struct Schema: Sendable {
    private let database: Database

    /// The schema of a database.
    public init(_ db: Database) {
        self.database = db
    }

    /// The database, for data changes in a migration.
    public var db: Database {
        database
    }

    /// Creates a table.
    public func create(_ table: String, _ body: (TableBlueprint) -> Void) async throws {
        let blueprint = TableBlueprint()
        body(blueprint)
        let statements = try SchemaSQL(dialect: database.dialect).createStatements(table: table, ops: blueprint.recorded())
        try await run(statements)
    }

    /// Changes a table.
    public func table(_ table: String, _ body: (TableBlueprint) -> Void) async throws {
        let blueprint = TableBlueprint()
        body(blueprint)
        let statements = try SchemaSQL(dialect: database.dialect).alterStatements(table: table, ops: blueprint.recorded())
        try await run(statements)
    }

    /// Drops a table.
    public func drop(_ table: String) async throws {
        _ = try await database.execute("DROP TABLE \(database.dialect.quote(table))", [])
    }

    /// Drops a table if it exists.
    public func dropIfExists(_ table: String) async throws {
        _ = try await database.execute("DROP TABLE IF EXISTS \(database.dialect.quote(table))", [])
    }

    /// Renames a table.
    public func rename(_ from: String, to: String) async throws {
        let dialect = database.dialect
        _ = try await database.execute("ALTER TABLE \(dialect.quote(from)) RENAME TO \(dialect.quote(to))", [])
    }

    /// Tells if a table exists.
    public func hasTable(_ name: String) async throws -> Bool {
        let sql: String
        switch database.dialect {
        case .postgres:
            sql = "SELECT 1 FROM information_schema.tables WHERE table_schema = current_schema() AND table_name = ?"
        case .sqlite:
            sql = "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?"
        }
        return !(try await database.rows(sql, [name])).isEmpty
    }

    /// Tells if a column exists.
    public func hasColumn(_ table: String, _ column: String) async throws -> Bool {
        switch database.dialect {
        case .postgres:
            let sql = "SELECT 1 FROM information_schema.columns WHERE table_schema = current_schema() AND table_name = ? AND column_name = ?"
            return !(try await database.rows(sql, [table, column])).isEmpty
        case .sqlite:
            let sql = "SELECT 1 FROM pragma_table_info(?) WHERE name = ?"
            return !(try await database.rows(sql, [table, column])).isEmpty
        }
    }

    /// Drops every table.
    public func dropAllTables() async throws {
        let dialect = database.dialect
        switch dialect {
        case .postgres:
            let rows = try await database.rows(
                "SELECT table_name FROM information_schema.tables WHERE table_schema = current_schema() AND table_type = 'BASE TABLE'", [])
            let names = Self.names(in: rows)
            guard !names.isEmpty else { return }
            let list = names.map { dialect.quote($0) }.joined(separator: ", ")
            _ = try await database.execute("DROP TABLE \(list) CASCADE", [])
        case .sqlite:
            let rows = try await database.rows(
                "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite!_%' ESCAPE '!'", [])
            let names = Self.names(in: rows)
            _ = try await database.execute("PRAGMA foreign_keys = OFF", [])
            do {
                for name in names {
                    _ = try await database.execute("DROP TABLE \(dialect.quote(name))", [])
                }
            } catch {
                _ = try? await database.execute("PRAGMA foreign_keys = ON", [])
                throw error
            }
            _ = try await database.execute("PRAGMA foreign_keys = ON", [])
        }
    }

    private func run(_ statements: [String]) async throws {
        for statement in statements {
            _ = try await database.execute(statement, [])
        }
    }

    private static func names(in rows: [SQLRow]) -> [String] {
        rows.compactMap { row in
            guard let column = row.columns.first, case .string(let name)? = row.value(column) else { return nil }
            return name
        }
    }
}

/// The columns, indexes and keys of one create or alter call.
public final class TableBlueprint: @unchecked Sendable {
    private let lock = NSLock()
    private var ops: [SchemaOp] = []

    init() {}

    func recorded() -> [SchemaOp] {
        lock.lock()
        defer { lock.unlock() }
        return ops
    }

    func append(_ op: SchemaOp) {
        lock.lock()
        defer { lock.unlock() }
        ops.append(op)
    }

    private func addColumn(_ name: String, _ kind: ColumnKind, nullable: Bool = false) -> ColumnDefinition {
        let column = ColumnDefinition(owner: self, name: name, kind: kind, nullable: nullable)
        append(.column(column))
        return column
    }

    /// An auto-increment bigint primary key named id.
    @discardableResult
    public func id() -> ColumnDefinition {
        addColumn("id", .id)
    }

    /// A varchar(255) column.
    @discardableResult
    public func string(_ name: String) -> ColumnDefinition {
        addColumn(name, .string)
    }

    /// A text column.
    @discardableResult
    public func text(_ name: String) -> ColumnDefinition {
        addColumn(name, .text)
    }

    /// An integer column.
    @discardableResult
    public func integer(_ name: String) -> ColumnDefinition {
        addColumn(name, .integer)
    }

    /// A bigint column.
    @discardableResult
    public func bigInteger(_ name: String) -> ColumnDefinition {
        addColumn(name, .bigInteger)
    }

    /// A boolean column.
    @discardableResult
    public func boolean(_ name: String) -> ColumnDefinition {
        addColumn(name, .boolean)
    }

    /// An exact decimal column.
    @discardableResult
    public func decimal(_ name: String, precision: Int, scale: Int) -> ColumnDefinition {
        addColumn(name, .decimal(precision: precision, scale: scale))
    }

    /// A double column.
    @discardableResult
    public func double(_ name: String) -> ColumnDefinition {
        addColumn(name, .double)
    }

    /// A date column.
    @discardableResult
    public func date(_ name: String) -> ColumnDefinition {
        addColumn(name, .date)
    }

    /// A timestamp column.
    @discardableResult
    public func timestamp(_ name: String) -> ColumnDefinition {
        addColumn(name, .timestamp)
    }

    /// The nullable created_at and updated_at columns.
    public func timestamps() {
        _ = addColumn("created_at", .timestamp, nullable: true)
        _ = addColumn("updated_at", .timestamp, nullable: true)
    }

    /// A JSON column.
    @discardableResult
    public func json(_ name: String) -> ColumnDefinition {
        addColumn(name, .json)
    }

    /// A UUID column.
    @discardableResult
    public func uuid(_ name: String) -> ColumnDefinition {
        addColumn(name, .uuid)
    }

    /// A bigint column for a foreign key.
    @discardableResult
    public func foreignId(_ name: String) -> ColumnDefinition {
        addColumn(name, .bigInteger)
    }

    /// Adds an index.
    public func index(_ columns: [String]) {
        append(.index(IndexSpec(columns: columns, unique: false)))
    }

    /// Adds a unique index.
    public func unique(_ columns: [String]) {
        append(.index(IndexSpec(columns: columns, unique: true)))
    }

    /// Adds a foreign key.
    public func foreign(_ column: String, references: String, on table: String, onDelete: ForeignKeyAction) {
        append(.foreign(ForeignKeySpec(column: column, references: references, table: table, action: onDelete)))
    }

    /// Drops a column (alter only).
    public func dropColumn(_ name: String) {
        append(.dropColumn(name))
    }

    /// Renames a column (alter only).
    public func renameColumn(_ from: String, to: String) {
        append(.renameColumn(from: from, to: to))
    }

    /// Drops an index by name (alter only).
    public func dropIndex(_ name: String) {
        append(.dropIndex(name))
    }
}

/// One column with its modifiers.
public final class ColumnDefinition: @unchecked Sendable {
    private let lock = NSLock()
    private weak var owner: TableBlueprint?
    let name: String
    let kind: ColumnKind
    private var isNullable: Bool
    private var defaultSQLValue: SQLValue?
    private var foreignKey: ForeignKeySpec?
    private var requestedAction: ForeignKeyAction = .noAction

    init(owner: TableBlueprint, name: String, kind: ColumnKind, nullable: Bool) {
        self.owner = owner
        self.name = name
        self.kind = kind
        self.isNullable = nullable
    }

    var nullableFlag: Bool {
        lock.lock()
        defer { lock.unlock() }
        return isNullable
    }

    var defaultValueSQL: SQLValue? {
        lock.lock()
        defer { lock.unlock() }
        return defaultSQLValue
    }

    /// Allows NULL.
    @discardableResult
    public func nullable() -> ColumnDefinition {
        lock.lock()
        isNullable = true
        lock.unlock()
        return self
    }

    /// Sets a default.
    @discardableResult
    public func defaultValue(_ value: any SQLConvertible) -> ColumnDefinition {
        lock.lock()
        defaultSQLValue = value.sqlValue
        lock.unlock()
        return self
    }

    /// Adds a unique index on this column.
    @discardableResult
    public func unique() -> ColumnDefinition {
        owner?.append(.index(IndexSpec(columns: [name], unique: true)))
        return self
    }

    /// Adds an index on this column.
    @discardableResult
    public func index() -> ColumnDefinition {
        owner?.append(.index(IndexSpec(columns: [name], unique: false)))
        return self
    }

    /// Adds a foreign key to table(id).
    @discardableResult
    public func constrained(_ table: String) -> ColumnDefinition {
        lock.lock()
        let spec = ForeignKeySpec(column: name, references: "id", table: table, action: requestedAction)
        foreignKey = spec
        lock.unlock()
        owner?.append(.foreign(spec))
        return self
    }

    /// Sets the ON DELETE action of the foreign key.
    @discardableResult
    public func onDelete(_ action: ForeignKeyAction) -> ColumnDefinition {
        lock.lock()
        requestedAction = action
        let spec = foreignKey
        lock.unlock()
        spec?.setAction(action)
        return self
    }
}
