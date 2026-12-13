import Foundation
import LaraswiftClock
import LaraswiftDatabase
import LaraswiftHttp
import LaraswiftQuery
import LaraswiftSql

extension Model {

    /// The default table name.
    public static var table: String {
        fatalError("NOT_IMPLEMENTED: models.table")
    }

    /// A query on the model table.
    public static func query(_ db: Database) -> Query {
        fatalError("NOT_IMPLEMENTED: models.modelQuery")
    }

    /// Every row, in id order.
    public static func all(_ db: Database) async throws -> [Self] {
        fatalError("NOT_IMPLEMENTED: models.all")
    }

    /// Finds a model by id.
    public static func find(_ db: Database, _ id: Int) async throws -> Self? {
        fatalError("NOT_IMPLEMENTED: models.find")
    }

    /// Finds a model by id or fails with 404.
    public static func findOrFail(_ db: Database, _ id: Int) async throws -> Self {
        fatalError("NOT_IMPLEMENTED: models.findOrFail")
    }

    /// Saves a new model and returns it with its id.
    public static func create(_ db: Database, _ model: Self) async throws -> Self {
        fatalError("NOT_IMPLEMENTED: models.create")
    }

    /// Inserts or updates the model.
    public mutating func save(_ db: Database) async throws {
        fatalError("NOT_IMPLEMENTED: models.save")
    }

    /// Deletes the model row.
    public func delete(_ db: Database) async throws {
        fatalError("NOT_IMPLEMENTED: models.modelDelete")
    }

    /// The children of this model.
    public func hasMany<C: Model>(_ type: C.Type, foreignKey: String, _ db: Database) async throws -> [C] {
        fatalError("NOT_IMPLEMENTED: models.hasMany")
    }

    /// The parent of this model.
    public func belongsTo<P: Model>(_ type: P.Type, foreignKey: String, _ db: Database) async throws -> P? {
        fatalError("NOT_IMPLEMENTED: models.belongsTo")
    }

    /// The children of many parents in one query.
    public static func loadHasMany<C: Model>(_ type: C.Type, foreignKey: String, for parents: [Self], _ db: Database) async throws -> [Int: [C]] {
        fatalError("NOT_IMPLEMENTED: models.loadHasMany")
    }

    /// The parents of many children in one query.
    public static func loadBelongsTo<P: Model>(_ type: P.Type, foreignKey: String, for children: [Self], _ db: Database) async throws -> [Int: P] {
        fatalError("NOT_IMPLEMENTED: models.loadBelongsTo")
    }
}
