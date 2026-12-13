import LaraswiftDatabase
import LaraswiftHttp
import LaraswiftQuery
import LaraswiftValidation

extension Rule {

    /// The value must not exist in table.column.
    public static func unique(_ table: String, _ column: String) -> Rule {
        uniqueRule(table, column, ignoring: nil)
    }

    /// unique, but ignores the row with this id (for update forms).
    public static func unique(_ table: String, _ column: String, ignoring id: Int) -> Rule {
        uniqueRule(table, column, ignoring: id)
    }

    /// The value must exist in table.column.
    public static func exists(_ table: String, _ column: String) -> Rule {
        Rule.check("The selected :attribute is invalid.") { value, services in
            let database = try requireDatabase(services)
            // An array, an object or null cannot match a column.
            return try await rowExists(database, table, column, value, ignoring: nil) ?? false
        }
    }
}

private func uniqueRule(_ table: String, _ column: String, ignoring id: Int?) -> Rule {
    Rule.check("The :attribute has already been taken.") { value, services in
        let database = try requireDatabase(services)
        switch value {
        case .null:
            // A null value cannot be taken by another row.
            return true
        case .array, .object:
            return false
        default:
            let taken = try await rowExists(database, table, column, value, ignoring: id) ?? false
            return !taken
        }
    }
}

/// Finds the Database in the services, or throws a configuration error.
private func requireDatabase(_ services: Services) throws -> Database {
    guard let database = services.get(Database.self) else {
        throw DatabaseError(
            kind: .configuration,
            message: "No database is configured. Add DatabasePackage to the app packages."
        )
    }
    return database
}

/// Tells if a row has the value in the column. Returns nil when the value has no SQL binding
/// (null, array or object).
private func rowExists(
    _ database: Database,
    _ table: String,
    _ column: String,
    _ value: JSONValue,
    ignoring id: Int?
) async throws -> Bool? {
    let base = database.table(table)
    var query: Query
    switch value {
    case .string(let text): query = base.where(column, text)
    // A number is bound as text. Postgres gives an untyped text binding the type of the column
    // (text or integer), and SQLite applies the affinity of the column. A typed int8 binding fails
    // against a text column ("operator does not exist: text = bigint").
    case .int(let number): query = base.where(column, String(number))
    case .double(let number): query = base.where(column, numberText(number))
    case .bool(let flag): query = base.where(column, flag)
    case .null, .array, .object: return nil
    }
    if let id {
        query = query.where("id", "!=", id)
    }
    return try await query.exists()
}

/// The text of a JSON number: a whole number has no fraction ("5", not "5.0"), so it also matches an integer column.
private func numberText(_ number: Double) -> String {
    if number.isFinite, number == number.rounded(), let whole = Int(exactly: number) {
        return String(whole)
    }
    return String(number)
}
