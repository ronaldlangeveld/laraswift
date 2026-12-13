import Foundation
import LaraswiftDatabase
import LaraswiftHttp
import LaraswiftSql

extension Database {

    /// A query on a table.
    public func table(_ name: String) -> Query {
        Query(db: self, table: name)
    }
}

/// An immutable Laravel-style query on one table.
public struct Query: Sendable {
    let db: Database
    let table: String
    var columns: [SelectItem] = []
    var joins: [String] = []
    var wheres: [Condition] = []
    var groups: [String] = []
    var havings: [Condition] = []
    var orders: [String] = []
    var limitCount: Int?
    var offsetCount: Int?
    /// The first unknown operator. The query throws it when it runs.
    var invalidOperator: String?

    enum SelectItem: Sendable {
        case column(String)
        case raw(String)
    }

    /// One condition: SQL text with ? placeholders, its bindings and the word that joins it.
    struct Condition: Sendable {
        var isOr: Bool
        var sql: String
        var bindings: [SQLValue]
    }

    init(db: Database, table: String) {
        self.db = db
        self.table = table
    }

    // MARK: Select

    /// Sets the columns.
    public func select(_ columns: [String]) -> Query {
        var copy = self
        copy.columns = columns.map { .column($0) }
        return copy
    }

    /// Adds a raw select expression.
    public func selectRaw(_ expression: String) -> Query {
        var copy = self
        copy.columns.append(.raw(expression))
        return copy
    }

    // MARK: Where

    /// Adds column = value.
    public func `where`(_ column: String, _ value: (any SQLConvertible)?) -> Query {
        comparison(column, "=", value, isOr: false)
    }

    /// Adds column op value.
    public func `where`(_ column: String, _ op: String, _ value: (any SQLConvertible)?) -> Query {
        comparison(column, op, value, isOr: false)
    }

    /// Adds OR column = value.
    public func orWhere(_ column: String, _ value: (any SQLConvertible)?) -> Query {
        comparison(column, "=", value, isOr: true)
    }

    /// Adds OR column op value.
    public func orWhere(_ column: String, _ op: String, _ value: (any SQLConvertible)?) -> Query {
        comparison(column, op, value, isOr: true)
    }

    /// Adds a nested group of conditions.
    public func `where`(_ group: @Sendable (Query) -> Query) -> Query {
        nested(group, isOr: false)
    }

    /// Adds OR a nested group.
    public func orWhere(_ group: @Sendable (Query) -> Query) -> Query {
        nested(group, isOr: true)
    }

    /// Adds column IN (…).
    public func whereIn(_ column: String, _ values: [any SQLConvertible]) -> Query {
        if values.isEmpty {
            return adding(Condition(isOr: false, sql: "0 = 1", bindings: []))
        }
        let marks = values.map { _ in "?" }.joined(separator: ", ")
        return adding(Condition(isOr: false, sql: "\(quote(column)) IN (\(marks))", bindings: values.map { $0.sqlValue }))
    }

    /// Adds column NOT IN (…).
    public func whereNotIn(_ column: String, _ values: [any SQLConvertible]) -> Query {
        if values.isEmpty {
            return adding(Condition(isOr: false, sql: "1 = 1", bindings: []))
        }
        let marks = values.map { _ in "?" }.joined(separator: ", ")
        return adding(Condition(isOr: false, sql: "\(quote(column)) NOT IN (\(marks))", bindings: values.map { $0.sqlValue }))
    }

    /// Adds column IS NULL.
    public func whereNull(_ column: String) -> Query {
        adding(Condition(isOr: false, sql: "\(quote(column)) IS NULL", bindings: []))
    }

    /// Adds column IS NOT NULL.
    public func whereNotNull(_ column: String) -> Query {
        adding(Condition(isOr: false, sql: "\(quote(column)) IS NOT NULL", bindings: []))
    }

    /// Adds column BETWEEN low AND high.
    public func whereBetween(_ column: String, _ low: any SQLConvertible, _ high: any SQLConvertible) -> Query {
        adding(Condition(isOr: false, sql: "\(quote(column)) BETWEEN ? AND ?", bindings: [low.sqlValue, high.sqlValue]))
    }

    // MARK: Join, order, group, limit

    /// Adds an INNER JOIN.
    public func join(_ table: String, _ first: String, _ op: String, _ second: String) -> Query {
        joined("INNER JOIN", table, first, op, second)
    }

    /// Adds a LEFT JOIN.
    public func leftJoin(_ table: String, _ first: String, _ op: String, _ second: String) -> Query {
        joined("LEFT JOIN", table, first, op, second)
    }

    /// Adds a sort column.
    public func orderBy(_ column: String, _ direction: SortDirection) -> Query {
        var copy = self
        copy.orders.append("\(quote(column)) \(direction == .asc ? "ASC" : "DESC")")
        return copy
    }

    /// Adds GROUP BY.
    public func groupBy(_ columns: [String]) -> Query {
        var copy = self
        copy.groups.append(contentsOf: columns.map { quote($0) })
        return copy
    }

    /// Adds a HAVING condition.
    public func having(_ column: String, _ op: String, _ value: any SQLConvertible) -> Query {
        var copy = self
        guard let normalized = Query.normalize(op) else {
            copy.markInvalid(op)
            return copy
        }
        copy.havings.append(Condition(isOr: false, sql: "\(quote(column)) \(normalized) ?", bindings: [value.sqlValue]))
        return copy
    }

    /// Sets LIMIT.
    public func limit(_ count: Int) -> Query {
        var copy = self
        copy.limitCount = Swift.max(0, count)
        return copy
    }

    /// Sets OFFSET.
    public func offset(_ count: Int) -> Query {
        var copy = self
        copy.offsetCount = Swift.max(0, count)
        return copy
    }

    // MARK: SQL

    /// The SELECT statement with ? placeholders.
    public func toSQL() -> SQLStatement {
        let list: String
        if columns.isEmpty {
            list = "*"
        } else {
            list = columns.map { item -> String in
                switch item {
                case .column(let name): return quote(name)
                case .raw(let expression): return expression
                }
            }.joined(separator: ", ")
        }
        return selectStatement(list: list, includeOrder: true, includeLimit: true)
    }

    // MARK: Read

    /// Runs the query and decodes the rows.
    public func get<T: Decodable>(_ type: T.Type) async throws -> [T] {
        try ensureValid()
        let statement = toSQL()
        return try await db.select(type, statement.sql, statement.bindings)
    }

    /// Runs the query with LIMIT 1.
    public func first<T: Decodable>(_ type: T.Type) async throws -> T? {
        try await limit(1).get(type).first
    }

    /// Finds a row by its id column.
    public func find<T: Decodable>(_ type: T.Type, _ id: any SQLConvertible) async throws -> T? {
        try await self.where("id", id).first(type)
    }

    /// Runs the query and returns raw rows.
    public func rows() async throws -> [SQLRow] {
        try ensureValid()
        let statement = toSQL()
        return try await db.rows(statement.sql, statement.bindings)
    }

    /// The column of the first row.
    public func value(_ column: String) async throws -> SQLValue? {
        let result = try await select([column]).limit(1).rows()
        guard let row = result.first, let name = row.columns.first else { return nil }
        return row.value(name) ?? .null
    }

    /// One column of every row.
    public func pluck(_ column: String) async throws -> [SQLValue] {
        let result = try await select([column]).rows()
        return result.compactMap { row in
            guard let name = row.columns.first else { return nil }
            return row.value(name) ?? .null
        }
    }

    /// Counts the rows.
    public func count() async throws -> Int {
        try ensureValid()
        let aggregate = db.dialect.quote("aggregate")
        let statement: SQLStatement
        if groups.isEmpty {
            statement = selectStatement(list: "count(*) AS \(aggregate)", includeOrder: false, includeLimit: false)
        } else {
            let inner = selectStatement(list: "1", includeOrder: false, includeLimit: false)
            statement = SQLStatement(
                sql: "SELECT count(*) AS \(aggregate) FROM (\(inner.sql)) AS \(db.dialect.quote("count_table"))",
                bindings: inner.bindings
            )
        }
        let result = try await db.rows(statement.sql, statement.bindings)
        guard let value = Query.firstValue(of: result) else { return 0 }
        return Query.intValue(value) ?? 0
    }

    /// Tells if a row matches.
    public func exists() async throws -> Bool {
        try ensureValid()
        var copy = self
        copy.limitCount = 1
        copy.offsetCount = nil
        let statement = copy.selectStatement(list: "1", includeOrder: false, includeLimit: true)
        return try await !db.rows(statement.sql, statement.bindings).isEmpty
    }

    /// The smallest value.
    public func min(_ column: String) async throws -> SQLValue? {
        try await aggregate("min", column)
    }

    /// The largest value.
    public func max(_ column: String) async throws -> SQLValue? {
        try await aggregate("max", column)
    }

    /// The sum.
    public func sum(_ column: String) async throws -> SQLValue? {
        try await aggregate("sum", column)
    }

    /// The average.
    public func avg(_ column: String) async throws -> Double? {
        guard let value = try await aggregate("avg", column) else { return nil }
        return Query.doubleValue(value)
    }

    // MARK: Write

    /// Inserts one row.
    public func insert(_ values: [String: (any SQLConvertible)?]) async throws {
        try ensureValid()
        let statement = insertStatement(values)
        _ = try await db.execute(statement.sql, statement.bindings)
    }

    /// Inserts rows in one statement.
    public func insert(rows: [[String: (any SQLConvertible)?]]) async throws {
        try ensureValid()
        guard !rows.isEmpty else { return }
        let statement = try multiInsertStatement(rows)
        _ = try await db.execute(statement.sql, statement.bindings)
    }

    /// Inserts one row and returns its id.
    public func insertGetId(_ values: [String: (any SQLConvertible)?]) async throws -> Int {
        try ensureValid()
        let statement = insertStatement(values)
        let sql = statement.sql + " RETURNING " + db.dialect.quote("id")
        let result = try await db.rows(sql, statement.bindings)
        guard let row = result.first,
              let value = row.value("id") ?? row.columns.first.flatMap({ row.value($0) }),
              let id = Query.intValue(value)
        else {
            throw DatabaseError(kind: .query, message: "The insert did not return an id.", sql: sql)
        }
        return id
    }

    /// Updates the matching rows.
    public func update(_ values: [String: (any SQLConvertible)?]) async throws -> Int {
        try ensureValid()
        guard !values.isEmpty else {
            throw DatabaseError(kind: .query, message: "An update needs at least one column.")
        }
        let names = values.keys.sorted()
        let assignments = names.map { "\(quote($0)) = ?" }.joined(separator: ", ")
        var bindings = names.map { values[$0]??.sqlValue ?? SQLValue.null }
        let (whereSQL, whereBindings) = writeWhereClause()
        bindings.append(contentsOf: whereBindings)
        return try await db.execute("UPDATE \(quote(table)) SET \(assignments)\(whereSQL)", bindings)
    }

    /// Deletes the matching rows.
    public func delete() async throws -> Int {
        try ensureValid()
        let (whereSQL, bindings) = writeWhereClause()
        return try await db.execute("DELETE FROM \(quote(table))\(whereSQL)", bindings)
    }

    /// Inserts rows or updates them on a conflict.
    public func upsert(_ rows: [[String: (any SQLConvertible)?]], uniqueBy: [String], update: [String]) async throws -> Int {
        try ensureValid()
        guard !rows.isEmpty else { return 0 }
        guard !uniqueBy.isEmpty else {
            throw DatabaseError(kind: .query, message: "An upsert needs at least one unique column.")
        }
        let insert = try multiInsertStatement(rows)
        let target = uniqueBy.map { quote($0) }.joined(separator: ", ")
        let action: String
        if update.isEmpty {
            action = "DO NOTHING"
        } else {
            let sets = update.map { "\(quote($0)) = excluded.\(quote($0))" }.joined(separator: ", ")
            action = "DO UPDATE SET \(sets)"
        }
        return try await db.execute("\(insert.sql) ON CONFLICT (\(target)) \(action)", insert.bindings)
    }

    /// Adds to a column.
    public func increment(_ column: String, by amount: Int) async throws -> Int {
        try await adjust(column, "+", amount)
    }

    /// Subtracts from a column.
    public func decrement(_ column: String, by amount: Int) async throws -> Int {
        try await adjust(column, "-", amount)
    }

    // MARK: Pagination

    /// One page of rows, with the total.
    public func paginate<T: Decodable>(_ type: T.Type, perPage: Int, request: Request) async throws -> (items: [T], page: Pagination) {
        let size = Swift.max(1, perPage)
        let parts = PageRequest(request)
        let total = try await count()
        let items = try await limit(size).offset(Query.offset(page: parts.page, perPage: size)).get(type)
        let lastPage = Swift.max(1, (total + size - 1) / size)
        let page = Pagination(
            currentPage: parts.page,
            perPage: size,
            total: total,
            path: parts.path,
            query: parts.query,
            hasMorePages: parts.page < lastPage
        )
        return (items, page)
    }

    /// One page of rows, without a count.
    public func simplePaginate<T: Decodable>(_ type: T.Type, perPage: Int, request: Request) async throws -> (items: [T], page: Pagination) {
        let size = Swift.max(1, perPage)
        let parts = PageRequest(request)
        let fetched = try await limit(size + 1).offset(Query.offset(page: parts.page, perPage: size)).get(type)
        let page = Pagination(
            currentPage: parts.page,
            perPage: size,
            total: nil,
            path: parts.path,
            query: parts.query,
            hasMorePages: fetched.count > size
        )
        return (Array(fetched.prefix(size)), page)
    }
}

extension Pagination {

    /// Laravel's pagination JSON for these items.
    public func json<T: Encodable>(_ items: [T]) throws -> JSONValue {
        try paginationJSON(self, items)
    }
}
