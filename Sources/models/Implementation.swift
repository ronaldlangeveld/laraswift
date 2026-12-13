import Foundation
import LaraswiftClock
import LaraswiftDatabase
import LaraswiftHttp
import LaraswiftQuery
import LaraswiftSql

extension Model {

    /// The default table name.
    public static var table: String {
        tableName(forType: String(describing: Self.self))
    }

    /// A query on the model table.
    public static func query(_ db: Database) -> Query {
        db.table(table)
    }

    /// Every row, in id order.
    public static func all(_ db: Database) async throws -> [Self] {
        try await query(db).orderBy("id", .asc).get(Self.self)
    }

    /// Finds a model by id.
    public static func find(_ db: Database, _ id: Int) async throws -> Self? {
        try await query(db).find(Self.self, id)
    }

    /// Finds a model by id or fails with 404.
    public static func findOrFail(_ db: Database, _ id: Int) async throws -> Self {
        guard let model = try await find(db, id) else {
            let name = String(describing: Self.self)
            throw HTTPError(status: .notFound, message: "No query results for model \(name) \(id).")
        }
        return model
    }

    /// Saves a new model and returns it with its id.
    public static func create(_ db: Database, _ model: Self) async throws -> Self {
        var copy = model
        try await copy.save(db)
        return copy
    }

    /// Inserts or updates the model.
    public mutating func save(_ db: Database) async throws {
        stampTimestamps(now: db.clock.now(), isInsert: id == nil)
        var columns = try encodeColumns(self)
        columns["id"] = nil
        let values: [String: (any SQLConvertible)?] = columns.mapValues { $0 }

        guard let id else {
            self.id = try await Self.query(db).insertGetId(values)
            return
        }
        guard !values.isEmpty else { return }
        let changed = try await Self.query(db).where("id", id).update(values)
        if changed == 0 {
            throw DatabaseError(kind: .query, message: "No row with id \(id) in \(Self.table).")
        }
    }

    /// Deletes the model row.
    public func delete(_ db: Database) async throws {
        guard let id else { return }
        _ = try await Self.query(db).where("id", id).delete()
    }

    /// The children of this model.
    public func hasMany<C: Model>(_ type: C.Type, foreignKey: String, _ db: Database) async throws -> [C] {
        guard let id else { return [] }
        return try await C.query(db).where(foreignKey, id).orderBy("id", .asc).get(C.self)
    }

    /// The parent of this model.
    public func belongsTo<P: Model>(_ type: P.Type, foreignKey: String, _ db: Database) async throws -> P? {
        guard let key = try foreignKeyValue(of: self, foreignKey) else { return nil }
        return try await P.find(db, key)
    }

    /// The children of many parents, with one query for each 10,000 parent ids.
    public static func loadHasMany<C: Model>(_ type: C.Type, foreignKey: String, for parents: [Self], _ db: Database) async throws -> [Int: [C]] {
        var ids: [Int] = []
        var seen = Set<Int>()
        for parent in parents {
            if let id = parent.id, seen.insert(id).inserted { ids.append(id) }
        }
        guard !ids.isEmpty else { return [:] }

        var result: [Int: [C]] = [:]
        for id in ids { result[id] = [] }
        // Each chunk is one query, so that a statement never passes the 65,535 bind limit of Postgres.
        // Every child has one foreign key, so it is in one chunk only, and its parent keeps the id order.
        var children: [C] = []
        for chunk in chunks(of: ids) {
            children.append(contentsOf: try await C.query(db).whereIn(foreignKey, chunk).orderBy("id", .asc).get(C.self))
        }
        for child in children {
            if let key = try foreignKeyValue(of: child, foreignKey), result[key] != nil {
                result[key]?.append(child)
            }
        }
        return result
    }

    /// The parents of many children, with one query for each 10,000 foreign keys.
    public static func loadBelongsTo<P: Model>(_ type: P.Type, foreignKey: String, for children: [Self], _ db: Database) async throws -> [Int: P] {
        var keys: [Int] = []
        var seen = Set<Int>()
        for child in children {
            if let key = try foreignKeyValue(of: child, foreignKey), seen.insert(key).inserted { keys.append(key) }
        }
        guard !keys.isEmpty else { return [:] }

        var result: [Int: P] = [:]
        for chunk in chunks(of: keys) {
            for parent in try await P.query(db).whereIn("id", chunk).get(P.self) {
                if let id = parent.id { result[id] = parent }
            }
        }
        return result
    }
}
