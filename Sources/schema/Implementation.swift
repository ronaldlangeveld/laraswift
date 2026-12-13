import LaraswiftDatabase
import LaraswiftSql

/// Runs portable DDL statements on a database.
public struct Schema: Sendable {
    // stored properties

    /// The schema of a database.
    public init(_ db: Database) {
        fatalError("NOT_IMPLEMENTED: schema.makeSchema")
    }

    /// The database, for data changes in a migration.
    public var db: Database {
        fatalError("NOT_IMPLEMENTED: schema.schemaDB")
    }

    /// Creates a table.
    public func create(_ table: String, _ body: (TableBlueprint) -> Void) async throws {
        fatalError("NOT_IMPLEMENTED: schema.create")
    }

    /// Changes a table.
    public func table(_ table: String, _ body: (TableBlueprint) -> Void) async throws {
        fatalError("NOT_IMPLEMENTED: schema.alter")
    }

    /// Drops a table.
    public func drop(_ table: String) async throws {
        fatalError("NOT_IMPLEMENTED: schema.drop")
    }

    /// Drops a table if it exists.
    public func dropIfExists(_ table: String) async throws {
        fatalError("NOT_IMPLEMENTED: schema.dropIfExists")
    }

    /// Renames a table.
    public func rename(_ from: String, to: String) async throws {
        fatalError("NOT_IMPLEMENTED: schema.rename")
    }

    /// Tells if a table exists.
    public func hasTable(_ name: String) async throws -> Bool {
        fatalError("NOT_IMPLEMENTED: schema.hasTable")
    }

    /// Tells if a column exists.
    public func hasColumn(_ table: String, _ column: String) async throws -> Bool {
        fatalError("NOT_IMPLEMENTED: schema.hasColumn")
    }

    /// Drops every table.
    public func dropAllTables() async throws {
        fatalError("NOT_IMPLEMENTED: schema.dropAllTables")
    }
}

/// The columns, indexes and keys of one create or alter call.
public final class TableBlueprint: Sendable {
    // stored properties

    /// An auto-increment bigint primary key named id.
    public func id() -> ColumnDefinition {
        fatalError("NOT_IMPLEMENTED: schema.id")
    }

    /// A varchar(255) column.
    public func string(_ name: String) -> ColumnDefinition {
        fatalError("NOT_IMPLEMENTED: schema.string")
    }

    /// A text column.
    public func text(_ name: String) -> ColumnDefinition {
        fatalError("NOT_IMPLEMENTED: schema.text")
    }

    /// An integer column.
    public func integer(_ name: String) -> ColumnDefinition {
        fatalError("NOT_IMPLEMENTED: schema.integer")
    }

    /// A bigint column.
    public func bigInteger(_ name: String) -> ColumnDefinition {
        fatalError("NOT_IMPLEMENTED: schema.bigInteger")
    }

    /// A boolean column.
    public func boolean(_ name: String) -> ColumnDefinition {
        fatalError("NOT_IMPLEMENTED: schema.boolean")
    }

    /// An exact decimal column.
    public func decimal(_ name: String, precision: Int, scale: Int) -> ColumnDefinition {
        fatalError("NOT_IMPLEMENTED: schema.decimal")
    }

    /// A double column.
    public func double(_ name: String) -> ColumnDefinition {
        fatalError("NOT_IMPLEMENTED: schema.double")
    }

    /// A date column.
    public func date(_ name: String) -> ColumnDefinition {
        fatalError("NOT_IMPLEMENTED: schema.date")
    }

    /// A timestamp column.
    public func timestamp(_ name: String) -> ColumnDefinition {
        fatalError("NOT_IMPLEMENTED: schema.timestamp")
    }

    /// The nullable created_at and updated_at columns.
    public func timestamps() {
        fatalError("NOT_IMPLEMENTED: schema.timestamps")
    }

    /// A JSON column.
    public func json(_ name: String) -> ColumnDefinition {
        fatalError("NOT_IMPLEMENTED: schema.json")
    }

    /// A UUID column.
    public func uuid(_ name: String) -> ColumnDefinition {
        fatalError("NOT_IMPLEMENTED: schema.uuid")
    }

    /// A bigint column for a foreign key.
    public func foreignId(_ name: String) -> ColumnDefinition {
        fatalError("NOT_IMPLEMENTED: schema.foreignId")
    }

    /// Adds an index.
    public func index(_ columns: [String]) {
        fatalError("NOT_IMPLEMENTED: schema.index")
    }

    /// Adds a unique index.
    public func unique(_ columns: [String]) {
        fatalError("NOT_IMPLEMENTED: schema.unique")
    }

    /// Adds a foreign key.
    public func foreign(_ column: String, references: String, on table: String, onDelete: ForeignKeyAction) {
        fatalError("NOT_IMPLEMENTED: schema.foreign")
    }

    /// Drops a column (alter only).
    public func dropColumn(_ name: String) {
        fatalError("NOT_IMPLEMENTED: schema.dropColumn")
    }

    /// Renames a column (alter only).
    public func renameColumn(_ from: String, to: String) {
        fatalError("NOT_IMPLEMENTED: schema.renameColumn")
    }

    /// Drops an index by name (alter only).
    public func dropIndex(_ name: String) {
        fatalError("NOT_IMPLEMENTED: schema.dropIndex")
    }
}

/// One column with its modifiers.
public final class ColumnDefinition: Sendable {
    // stored properties

    /// Allows NULL.
    public func nullable() -> ColumnDefinition {
        fatalError("NOT_IMPLEMENTED: schema.nullable")
    }

    /// Sets a default.
    public func defaultValue(_ value: any SQLConvertible) -> ColumnDefinition {
        fatalError("NOT_IMPLEMENTED: schema.defaultValue")
    }

    /// Adds a unique index on this column.
    public func unique() -> ColumnDefinition {
        fatalError("NOT_IMPLEMENTED: schema.columnUnique")
    }

    /// Adds an index on this column.
    public func index() -> ColumnDefinition {
        fatalError("NOT_IMPLEMENTED: schema.columnIndex")
    }

    /// Adds a foreign key to table(id).
    public func constrained(_ table: String) -> ColumnDefinition {
        fatalError("NOT_IMPLEMENTED: schema.constrained")
    }

    /// Sets the ON DELETE action of the foreign key.
    public func onDelete(_ action: ForeignKeyAction) -> ColumnDefinition {
        fatalError("NOT_IMPLEMENTED: schema.onDelete")
    }
}
