import LaraswiftDatabase
import LaraswiftHttp
import LaraswiftSql

extension Database {

    /// A query on a table.
    public func table(_ name: String) -> Query {
        fatalError("NOT_IMPLEMENTED: query.table")
    }
}

/// An immutable Laravel-style query on one table.
public struct Query: Sendable {
    // stored properties

    /// Sets the columns.
    public func select(_ columns: [String]) -> Query {
        fatalError("NOT_IMPLEMENTED: query.select")
    }

    /// Adds a raw select expression.
    public func selectRaw(_ expression: String) -> Query {
        fatalError("NOT_IMPLEMENTED: query.selectRaw")
    }

    /// Adds column = value.
    public func `where`(_ column: String, _ value: (any SQLConvertible)?) -> Query {
        fatalError("NOT_IMPLEMENTED: query.whereEquals")
    }

    /// Adds column op value.
    public func `where`(_ column: String, _ op: String, _ value: (any SQLConvertible)?) -> Query {
        fatalError("NOT_IMPLEMENTED: query.whereOperator")
    }

    /// Adds OR column = value.
    public func orWhere(_ column: String, _ value: (any SQLConvertible)?) -> Query {
        fatalError("NOT_IMPLEMENTED: query.orWhereEquals")
    }

    /// Adds OR column op value.
    public func orWhere(_ column: String, _ op: String, _ value: (any SQLConvertible)?) -> Query {
        fatalError("NOT_IMPLEMENTED: query.orWhereOperator")
    }

    /// Adds a nested group of conditions.
    public func `where`(_ group: @Sendable (Query) -> Query) -> Query {
        fatalError("NOT_IMPLEMENTED: query.whereGroup")
    }

    /// Adds OR a nested group.
    public func orWhere(_ group: @Sendable (Query) -> Query) -> Query {
        fatalError("NOT_IMPLEMENTED: query.orWhereGroup")
    }

    /// Adds column IN (…).
    public func whereIn(_ column: String, _ values: [any SQLConvertible]) -> Query {
        fatalError("NOT_IMPLEMENTED: query.whereIn")
    }

    /// Adds column NOT IN (…).
    public func whereNotIn(_ column: String, _ values: [any SQLConvertible]) -> Query {
        fatalError("NOT_IMPLEMENTED: query.whereNotIn")
    }

    /// Adds column IS NULL.
    public func whereNull(_ column: String) -> Query {
        fatalError("NOT_IMPLEMENTED: query.whereNull")
    }

    /// Adds column IS NOT NULL.
    public func whereNotNull(_ column: String) -> Query {
        fatalError("NOT_IMPLEMENTED: query.whereNotNull")
    }

    /// Adds column BETWEEN low AND high.
    public func whereBetween(_ column: String, _ low: any SQLConvertible, _ high: any SQLConvertible) -> Query {
        fatalError("NOT_IMPLEMENTED: query.whereBetween")
    }

    /// Adds an INNER JOIN.
    public func join(_ table: String, _ first: String, _ op: String, _ second: String) -> Query {
        fatalError("NOT_IMPLEMENTED: query.join")
    }

    /// Adds a LEFT JOIN.
    public func leftJoin(_ table: String, _ first: String, _ op: String, _ second: String) -> Query {
        fatalError("NOT_IMPLEMENTED: query.leftJoin")
    }

    /// Adds a sort column.
    public func orderBy(_ column: String, _ direction: SortDirection) -> Query {
        fatalError("NOT_IMPLEMENTED: query.orderBy")
    }

    /// Adds GROUP BY.
    public func groupBy(_ columns: [String]) -> Query {
        fatalError("NOT_IMPLEMENTED: query.groupBy")
    }

    /// Adds a HAVING condition.
    public func having(_ column: String, _ op: String, _ value: any SQLConvertible) -> Query {
        fatalError("NOT_IMPLEMENTED: query.having")
    }

    /// Sets LIMIT.
    public func limit(_ count: Int) -> Query {
        fatalError("NOT_IMPLEMENTED: query.limit")
    }

    /// Sets OFFSET.
    public func offset(_ count: Int) -> Query {
        fatalError("NOT_IMPLEMENTED: query.offset")
    }

    /// The SELECT statement with ? placeholders.
    public func toSQL() -> SQLStatement {
        fatalError("NOT_IMPLEMENTED: query.toSQL")
    }

    /// Runs the query and decodes the rows.
    public func get<T: Decodable>(_ type: T.Type) async throws -> [T] {
        fatalError("NOT_IMPLEMENTED: query.get")
    }

    /// Runs the query with LIMIT 1.
    public func first<T: Decodable>(_ type: T.Type) async throws -> T? {
        fatalError("NOT_IMPLEMENTED: query.first")
    }

    /// Finds a row by its id column.
    public func find<T: Decodable>(_ type: T.Type, _ id: any SQLConvertible) async throws -> T? {
        fatalError("NOT_IMPLEMENTED: query.find")
    }

    /// Runs the query and returns raw rows.
    public func rows() async throws -> [SQLRow] {
        fatalError("NOT_IMPLEMENTED: query.rowsQuery")
    }

    /// The column of the first row.
    public func value(_ column: String) async throws -> SQLValue? {
        fatalError("NOT_IMPLEMENTED: query.value")
    }

    /// One column of every row.
    public func pluck(_ column: String) async throws -> [SQLValue] {
        fatalError("NOT_IMPLEMENTED: query.pluck")
    }

    /// Counts the rows.
    public func count() async throws -> Int {
        fatalError("NOT_IMPLEMENTED: query.count")
    }

    /// Tells if a row matches.
    public func exists() async throws -> Bool {
        fatalError("NOT_IMPLEMENTED: query.exists")
    }

    /// The smallest value.
    public func min(_ column: String) async throws -> SQLValue? {
        fatalError("NOT_IMPLEMENTED: query.min")
    }

    /// The largest value.
    public func max(_ column: String) async throws -> SQLValue? {
        fatalError("NOT_IMPLEMENTED: query.max")
    }

    /// The sum.
    public func sum(_ column: String) async throws -> SQLValue? {
        fatalError("NOT_IMPLEMENTED: query.sum")
    }

    /// The average.
    public func avg(_ column: String) async throws -> Double? {
        fatalError("NOT_IMPLEMENTED: query.avg")
    }

    /// Inserts one row.
    public func insert(_ values: [String: (any SQLConvertible)?]) async throws {
        fatalError("NOT_IMPLEMENTED: query.insert")
    }

    /// Inserts rows in one statement.
    public func insert(rows: [[String: (any SQLConvertible)?]]) async throws {
        fatalError("NOT_IMPLEMENTED: query.insertRows")
    }

    /// Inserts one row and returns its id.
    public func insertGetId(_ values: [String: (any SQLConvertible)?]) async throws -> Int {
        fatalError("NOT_IMPLEMENTED: query.insertGetId")
    }

    /// Updates the matching rows.
    public func update(_ values: [String: (any SQLConvertible)?]) async throws -> Int {
        fatalError("NOT_IMPLEMENTED: query.update")
    }

    /// Deletes the matching rows.
    public func delete() async throws -> Int {
        fatalError("NOT_IMPLEMENTED: query.delete")
    }

    /// Inserts rows or updates them on a conflict.
    public func upsert(_ rows: [[String: (any SQLConvertible)?]], uniqueBy: [String], update: [String]) async throws -> Int {
        fatalError("NOT_IMPLEMENTED: query.upsert")
    }

    /// Adds to a column.
    public func increment(_ column: String, by amount: Int) async throws -> Int {
        fatalError("NOT_IMPLEMENTED: query.increment")
    }

    /// Subtracts from a column.
    public func decrement(_ column: String, by amount: Int) async throws -> Int {
        fatalError("NOT_IMPLEMENTED: query.decrement")
    }

    /// One page of rows, with the total.
    public func paginate<T: Decodable>(_ type: T.Type, perPage: Int, request: Request) async throws -> (items: [T], page: Pagination) {
        fatalError("NOT_IMPLEMENTED: query.paginate")
    }

    /// One page of rows, without a count.
    public func simplePaginate<T: Decodable>(_ type: T.Type, perPage: Int, request: Request) async throws -> (items: [T], page: Pagination) {
        fatalError("NOT_IMPLEMENTED: query.simplePaginate")
    }
}

extension Pagination {

    /// Laravel's pagination JSON for these items.
    public func json<T: Encodable>(_ items: [T]) throws -> JSONValue {
        fatalError("NOT_IMPLEMENTED: query.paginationJSON")
    }
}
