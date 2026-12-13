import Foundation
import LaraswiftDatabase
import LaraswiftSql

// Private helpers of Query: SQL text, conditions and value conversion.
extension Query {

    func quote(_ name: String) -> String {
        db.dialect.quote(name)
    }

    func adding(_ condition: Condition) -> Query {
        var copy = self
        copy.wheres.append(condition)
        return copy
    }

    mutating func markInvalid(_ op: String) {
        if invalidOperator == nil { invalidOperator = op }
    }

    func ensureValid() throws {
        if let op = invalidOperator {
            throw DatabaseError(kind: .query, message: "Invalid operator: \(op)")
        }
    }

    /// Returns the SQL form of an allowed operator, or nil.
    static func normalize(_ op: String) -> String? {
        let words = op.split(separator: " ", omittingEmptySubsequences: true).map { $0.lowercased() }
        switch words.joined(separator: " ") {
        case "=": return "="
        case "!=": return "!="
        case "<>": return "<>"
        case "<": return "<"
        case "<=": return "<="
        case ">": return ">"
        case ">=": return ">="
        case "like": return "LIKE"
        case "not like": return "NOT LIKE"
        default: return nil
        }
    }

    func comparison(_ column: String, _ op: String, _ value: (any SQLConvertible)?, isOr: Bool) -> Query {
        guard let normalized = Query.normalize(op) else {
            var copy = self
            copy.markInvalid(op)
            return copy
        }
        let name = quote(column)
        let bound = value?.sqlValue ?? SQLValue.null
        if bound == .null, normalized == "=" {
            return adding(Condition(isOr: isOr, sql: "\(name) IS NULL", bindings: []))
        }
        if bound == .null, normalized == "!=" || normalized == "<>" {
            return adding(Condition(isOr: isOr, sql: "\(name) IS NOT NULL", bindings: []))
        }
        return adding(Condition(isOr: isOr, sql: "\(name) \(normalized) ?", bindings: [bound]))
    }

    func nested(_ build: @Sendable (Query) -> Query, isOr: Bool) -> Query {
        let inner = build(Query(db: db, table: table))
        var copy = self
        if let op = inner.invalidOperator { copy.markInvalid(op) }
        guard !inner.wheres.isEmpty else { return copy }
        let (sql, bindings) = Query.render(inner.wheres)
        copy.wheres.append(Condition(isOr: isOr, sql: "(\(sql))", bindings: bindings))
        return copy
    }

    func joined(_ kind: String, _ other: String, _ first: String, _ op: String, _ second: String) -> Query {
        var copy = self
        guard let normalized = Query.normalize(op) else {
            copy.markInvalid(op)
            return copy
        }
        copy.joins.append("\(kind) \(quote(other)) ON \(quote(first)) \(normalized) \(quote(second))")
        return copy
    }

    /// Joins conditions with their AND or OR words. The first word is dropped.
    static func render(_ conditions: [Condition]) -> (sql: String, bindings: [SQLValue]) {
        var sql = ""
        var bindings: [SQLValue] = []
        for (index, condition) in conditions.enumerated() {
            if index > 0 { sql += condition.isOr ? " OR " : " AND " }
            sql += condition.sql
            bindings.append(contentsOf: condition.bindings)
        }
        return (sql, bindings)
    }

    func whereClause() -> (sql: String, bindings: [SQLValue]) {
        guard !wheres.isEmpty else { return ("", []) }
        let (sql, bindings) = Query.render(wheres)
        return (" WHERE " + sql, bindings)
    }

    /// The WHERE clause of an UPDATE or DELETE. With a limit, an offset, an order or a join, it selects the rows
    /// by id with the same SELECT, so that a write changes only the rows that a read returns.
    func writeWhereClause() -> (sql: String, bindings: [SQLValue]) {
        guard limitCount != nil || offsetCount != nil || !orders.isEmpty || !joins.isEmpty else {
            return whereClause()
        }
        let inner = selectStatement(list: quote("\(table).id"), includeOrder: true, includeLimit: true)
        return (" WHERE \(quote("id")) IN (\(inner.sql))", inner.bindings)
    }

    func selectStatement(list: String, includeOrder: Bool, includeLimit: Bool) -> SQLStatement {
        var sql = "SELECT \(list) FROM \(quote(table))"
        for join in joins { sql += " " + join }
        let (whereSQL, whereBindings) = whereClause()
        sql += whereSQL
        var bindings = whereBindings
        if !groups.isEmpty { sql += " GROUP BY " + groups.joined(separator: ", ") }
        if !havings.isEmpty {
            let (havingSQL, havingBindings) = Query.render(havings)
            sql += " HAVING " + havingSQL
            bindings.append(contentsOf: havingBindings)
        }
        if includeOrder, !orders.isEmpty { sql += " ORDER BY " + orders.joined(separator: ", ") }
        if includeLimit {
            if let limitCount {
                sql += " LIMIT ?"
                bindings.append(.int(limitCount))
            } else if offsetCount != nil, db.dialect == .sqlite {
                // SQLite needs a LIMIT before an OFFSET.
                sql += " LIMIT -1"
            }
            if let offsetCount {
                sql += " OFFSET ?"
                bindings.append(.int(offsetCount))
            }
        }
        return SQLStatement(sql: sql, bindings: bindings)
    }

    func aggregate(_ function: String, _ column: String) async throws -> SQLValue? {
        try ensureValid()
        let statement = selectStatement(
            list: "\(function)(\(quote(column))) AS \(quote("aggregate"))",
            includeOrder: false,
            includeLimit: false
        )
        let result = try await db.rows(statement.sql, statement.bindings)
        guard let value = Query.firstValue(of: result), value != .null else { return nil }
        return value
    }

    func insertStatement(_ values: [String: (any SQLConvertible)?]) -> SQLStatement {
        let names = values.keys.sorted()
        guard !names.isEmpty else {
            return SQLStatement(sql: "INSERT INTO \(quote(table)) DEFAULT VALUES", bindings: [])
        }
        let columnList = names.map { quote($0) }.joined(separator: ", ")
        let marks = names.map { _ in "?" }.joined(separator: ", ")
        return SQLStatement(
            sql: "INSERT INTO \(quote(table)) (\(columnList)) VALUES (\(marks))",
            bindings: names.map { values[$0]??.sqlValue ?? SQLValue.null }
        )
    }

    func multiInsertStatement(_ rows: [[String: (any SQLConvertible)?]]) throws -> SQLStatement {
        let names = rows[0].keys.sorted()
        guard !names.isEmpty else {
            throw DatabaseError(kind: .query, message: "An insert of rows needs at least one column.")
        }
        for row in rows where row.keys.sorted() != names {
            throw DatabaseError(kind: .query, message: "All rows must have the same columns.")
        }
        let columnList = names.map { quote($0) }.joined(separator: ", ")
        let group = "(" + names.map { _ in "?" }.joined(separator: ", ") + ")"
        let groups = rows.map { _ in group }.joined(separator: ", ")
        var bindings: [SQLValue] = []
        for row in rows {
            for name in names { bindings.append(row[name]??.sqlValue ?? SQLValue.null) }
        }
        return SQLStatement(sql: "INSERT INTO \(quote(table)) (\(columnList)) VALUES \(groups)", bindings: bindings)
    }

    func adjust(_ column: String, _ sign: String, _ amount: Int) async throws -> Int {
        try ensureValid()
        let name = quote(column)
        let (whereSQL, whereBindings) = writeWhereClause()
        return try await db.execute(
            "UPDATE \(quote(table)) SET \(name) = \(name) \(sign) ?\(whereSQL)",
            [SQLValue.int(amount)] + whereBindings
        )
    }

    // MARK: Value conversion

    static func firstValue(of rows: [SQLRow]) -> SQLValue? {
        guard let row = rows.first, let name = row.columns.first else { return nil }
        return row.value(name)
    }

    static func intValue(_ value: SQLValue) -> Int? {
        switch value {
        case .int(let number): return number
        case .double(let number): return Int(exactly: number)
        case .decimal(let number): return Int(exactly: NSDecimalNumber(decimal: number).doubleValue)
        case .string(let text): return Int(text)
        case .bool(let flag): return flag ? 1 : 0
        default: return nil
        }
    }

    static func doubleValue(_ value: SQLValue) -> Double? {
        switch value {
        case .int(let number): return Double(number)
        case .double(let number): return number
        case .decimal(let number): return NSDecimalNumber(decimal: number).doubleValue
        case .string(let text): return Double(text)
        default: return nil
        }
    }

    /// The row offset of a page. It stops at Int.max instead of overflowing.
    static func offset(page: Int, perPage: Int) -> Int {
        let (product, overflow) = (page - 1).multipliedReportingOverflow(by: perPage)
        return overflow ? Int.max : product
    }
}
