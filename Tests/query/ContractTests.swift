// Contract tests for query. The tests use a recording fake driver with scripted rows and counts.

import Foundation
import Testing
import LaraswiftClock
import LaraswiftDatabase
import LaraswiftHttp
import LaraswiftSql
@testable import LaraswiftQuery

// MARK: Fake driver

struct RecordedCall: Equatable {
    var kind: String
    var sql: String
    var bindings: [SQLValue]
}

final class RecordingDriver: DatabaseDriver, @unchecked Sendable {
    let dialect: SQLDialect
    private let lock = NSLock()
    private var recorded: [RecordedCall] = []
    private var queryScript: [[SQLRow]]
    private var executeScript: [Int]

    init(_ dialect: SQLDialect, rows: [[SQLRow]] = [], counts: [Int] = []) {
        self.dialect = dialect
        self.queryScript = rows
        self.executeScript = counts
    }

    var calls: [RecordedCall] {
        lock.lock(); defer { lock.unlock() }
        return recorded
    }

    func record(_ call: RecordedCall) {
        lock.lock(); defer { lock.unlock() }
        recorded.append(call)
    }

    func nextRows() -> [SQLRow] {
        lock.lock(); defer { lock.unlock() }
        return queryScript.isEmpty ? [] : queryScript.removeFirst()
    }

    func nextCount() -> Int {
        lock.lock(); defer { lock.unlock() }
        return executeScript.isEmpty ? 0 : executeScript.removeFirst()
    }

    func withConnection<T: Sendable>(_ body: @Sendable (any DatabaseConnection) async throws -> T) async throws -> T {
        try await body(RecordingConnection(driver: self))
    }

    func run() async throws {}
}

struct RecordingConnection: DatabaseConnection {
    let driver: RecordingDriver

    func query(_ sql: String, _ bindings: [SQLValue]) async throws -> [SQLRow] {
        driver.record(RecordedCall(kind: "query", sql: sql, bindings: bindings))
        return driver.nextRows()
    }

    func execute(_ sql: String, _ bindings: [SQLValue]) async throws -> Int {
        driver.record(RecordedCall(kind: "execute", sql: sql, bindings: bindings))
        return driver.nextCount()
    }
}

struct FixedClock: WallClock {
    func now() -> Date { Date(timeIntervalSince1970: 0) }
}

func makeDB(_ dialect: SQLDialect = .postgres, rows: [[SQLRow]] = [], counts: [Int] = []) -> (db: Database, driver: RecordingDriver) {
    let driver = RecordingDriver(dialect, rows: rows, counts: counts)
    return (Database(driver: driver, clock: FixedClock()), driver)
}

func row(_ pairs: KeyValuePairs<String, SQLValue>) -> SQLRow {
    SQLRow(columns: pairs.map { $0.key }, values: pairs.map { $0.value })
}

struct User: Codable, Equatable {
    var id: Int
    var name: String
}

func userRow(_ id: Int, _ name: String) -> SQLRow {
    row(["id": .int(id), "name": .string(name)])
}

func request(_ uri: String) -> Request {
    Request(method: .get, uri: uri, headers: [:], body: [], services: Services())
}

/// The SQL of a query in the `?` form on a dialect.
func text(_ build: (Query) -> Query, _ dialect: SQLDialect = .sqlite) -> SQLStatement {
    build(makeDB(dialect).db.table("users")).toSQL()
}

// MARK: Building

@Suite("query.table")
struct TableContract {
    @Test("returns a query that selects * from the table")
    func returnsAQueryThatSelectsFromTheTable() async throws {
        let statement = makeDB(.sqlite).db.table("users").toSQL()
        #expect(statement == SQLStatement(sql: "SELECT * FROM \"users\"", bindings: []))
    }
}

@Suite("query.select")
struct SelectContract {
    @Test("replaces the column list; each column is quoted with the dialect")
    func replacesTheColumnListEachColumnIsQuotedWithTheDialect() async throws {
        let statement = text { $0.select(["id", "name"]).select(["users.email", "id as user_id"]) }
        #expect(statement.sql == "SELECT \"users\".\"email\", \"id\" AS \"user_id\" FROM \"users\"")
    }
}

@Suite("query.selectRaw")
struct SelectRawContract {
    @Test("adds the expression unchanged after the other columns (for example \"count(*) as total\")")
    func addsTheExpressionUnchangedAfterTheOtherColumnsForExampleCoun() async throws {
        let statement = text { $0.select(["role"]).selectRaw("count(*) as total") }
        #expect(statement.sql == "SELECT \"role\", count(*) as total FROM \"users\"")
    }
}

@Suite("query.whereEquals")
struct WhereEqualsContract {
    @Test("adds \"column\" = ? joined with AND")
    func addsColumnJoinedWithAnd() async throws {
        let statement = text { $0.where("name", "Ann").where("age", 30) }
        #expect(statement.sql == "SELECT * FROM \"users\" WHERE \"name\" = ? AND \"age\" = ?")
        #expect(statement.bindings == [.string("Ann"), .int(30)])
    }

    @Test("adds \"column\" IS NULL when value is nil")
    func addsColumnIsNullWhenValueIsNil() async throws {
        let statement = text { $0.where("deleted_at", nil) }
        #expect(statement.sql == "SELECT * FROM \"users\" WHERE \"deleted_at\" IS NULL")
        #expect(statement.bindings.isEmpty)
    }
}

@Suite("query.whereOperator")
struct WhereOperatorContract {
    @Test("accepts the operators =, !=, <>, <, <=, >, >=, like and not like (any case)")
    func acceptsTheOperatorsLikeAndNotLikeAnyCase() async throws {
        let cases: [(String, String)] = [
            ("=", "="), ("!=", "!="), ("<>", "<>"), ("<", "<"), ("<=", "<="), (">", ">"), (">=", ">="),
            ("like", "LIKE"), ("LIKE", "LIKE"), ("Not Like", "NOT LIKE"), ("not like", "NOT LIKE"),
        ]
        for (given, written) in cases {
            let statement = text { $0.where("age", given, 5) }
            #expect(statement.sql == "SELECT * FROM \"users\" WHERE \"age\" \(written) ?", "operator \(given)")
            #expect(statement.bindings == [.int(5)])
        }
    }

    @Test("a nil value with = or != becomes IS NULL or IS NOT NULL")
    func nilValueWithEqualityOperators() async throws {
        #expect(text { $0.where("a", "=", nil) }.sql.hasSuffix("WHERE \"a\" IS NULL"))
        #expect(text { $0.where("a", "!=", nil) }.sql.hasSuffix("WHERE \"a\" IS NOT NULL"))
        #expect(text { $0.where("a", "<>", nil) }.sql.hasSuffix("WHERE \"a\" IS NOT NULL"))
    }

    @Test("an unknown operator makes the query throw DatabaseError (kind query) when it runs")
    func anUnknownOperatorMakesTheQueryThrowDatabaseerrorKindQueryWhe() async throws {
        let (db, driver) = makeDB(.sqlite)
        let bad = db.table("users").where("age", "; DROP TABLE users", 1)
        // Building does not throw.
        _ = bad.toSQL()
        await #expect(throws: DatabaseError.self) { _ = try await bad.get(User.self) }
        await #expect(throws: DatabaseError.self) { _ = try await bad.count() }
        await #expect(throws: DatabaseError.self) { _ = try await bad.delete() }
        do {
            _ = try await bad.rows()
            Issue.record("The query must throw.")
        } catch let error as DatabaseError {
            #expect(error.kind == .query)
        }
        #expect(driver.calls.isEmpty)
    }

    @Test("an unknown operator inside a group or a join also throws")
    func unknownOperatorInGroupAndJoin() async throws {
        let (db, driver) = makeDB(.sqlite)
        let group = db.table("users").where { $0.where("a", "~", 1) }
        let join = db.table("users").join("posts", "users.id", "??", "posts.user_id")
        await #expect(throws: DatabaseError.self) { _ = try await group.rows() }
        await #expect(throws: DatabaseError.self) { _ = try await join.rows() }
        #expect(driver.calls.isEmpty)
    }
}

@Suite("query.orWhereEquals")
struct OrWhereEqualsContract {
    @Test("joins the condition with OR")
    func joinsTheConditionWithOr() async throws {
        let statement = text { $0.where("a", 1).orWhere("b", 2).orWhere("c", nil) }
        #expect(statement.sql == "SELECT * FROM \"users\" WHERE \"a\" = ? OR \"b\" = ? OR \"c\" IS NULL")
        #expect(statement.bindings == [.int(1), .int(2)])
    }
}

@Suite("query.orWhereOperator")
struct OrWhereOperatorContract {
    @Test("joins the condition with OR")
    func joinsTheConditionWithOr() async throws {
        let statement = text { $0.where("a", 1).orWhere("b", ">=", 2) }
        #expect(statement.sql == "SELECT * FROM \"users\" WHERE \"a\" = ? OR \"b\" >= ?")
        #expect(statement.bindings == [.int(1), .int(2)])
    }
}

@Suite("query.whereGroup")
struct WhereGroupContract {
    @Test("puts the conditions that the closure adds in parentheses, joined with AND")
    func putsTheConditionsThatTheClosureAddsInParenthesesJoinedWithAnd() async throws {
        let statement = text {
            $0.where("active", true).where { $0.where("a", 1).orWhere("b", 2) }
        }
        #expect(statement.sql == "SELECT * FROM \"users\" WHERE \"active\" = ? AND (\"a\" = ? OR \"b\" = ?)")
        #expect(statement.bindings == [.bool(true), .int(1), .int(2)])
    }

    @Test("adds nothing when the closure adds no condition")
    func addsNothingWhenTheClosureAddsNoCondition() async throws {
        let statement = text { $0.where("a", 1).where { $0 } }
        #expect(statement.sql == "SELECT * FROM \"users\" WHERE \"a\" = ?")
    }

    @Test("groups nest")
    func groupsNest() async throws {
        let statement = text { $0.where { $0.where("a", 1).orWhere { $0.where("b", 2).where("c", 3) } } }
        #expect(statement.sql == "SELECT * FROM \"users\" WHERE (\"a\" = ? OR (\"b\" = ? AND \"c\" = ?))")
        #expect(statement.bindings == [.int(1), .int(2), .int(3)])
    }
}

@Suite("query.orWhereGroup")
struct OrWhereGroupContract {
    @Test("joins the group with OR")
    func joinsTheGroupWithOr() async throws {
        let statement = text { $0.where("a", 1).orWhere { $0.where("b", 2).where("c", 3) } }
        #expect(statement.sql == "SELECT * FROM \"users\" WHERE \"a\" = ? OR (\"b\" = ? AND \"c\" = ?)")
        #expect(statement.bindings == [.int(1), .int(2), .int(3)])
    }
}

@Suite("query.whereIn")
struct WhereInContract {
    @Test("adds one binding for each value")
    func addsOneBindingForEachValue() async throws {
        let statement = text { $0.whereIn("id", [1, 2, 3]) }
        #expect(statement.sql == "SELECT * FROM \"users\" WHERE \"id\" IN (?, ?, ?)")
        #expect(statement.bindings == [.int(1), .int(2), .int(3)])
    }

    @Test("an empty list matches no row (0 = 1)")
    func anEmptyListMatchesNoRow() async throws {
        let statement = text { $0.whereIn("id", []) }
        #expect(statement.sql == "SELECT * FROM \"users\" WHERE 0 = 1")
        #expect(statement.bindings.isEmpty)
    }
}

@Suite("query.whereNotIn")
struct WhereNotInContract {
    @Test("adds one binding for each value")
    func addsBindings() async throws {
        let statement = text { $0.whereNotIn("id", ["a", "b"]) }
        #expect(statement.sql == "SELECT * FROM \"users\" WHERE \"id\" NOT IN (?, ?)")
        #expect(statement.bindings == [.string("a"), .string("b")])
    }

    @Test("an empty list matches every row")
    func anEmptyListMatchesEveryRow() async throws {
        let statement = text { $0.whereNotIn("id", []) }
        #expect(statement.sql == "SELECT * FROM \"users\" WHERE 1 = 1")
    }
}

@Suite("query.whereNull")
struct WhereNullContract {
    @Test("joins with AND")
    func joinsWithAnd() async throws {
        let statement = text { $0.where("a", 1).whereNull("b") }
        #expect(statement.sql == "SELECT * FROM \"users\" WHERE \"a\" = ? AND \"b\" IS NULL")
    }
}

@Suite("query.whereNotNull")
struct WhereNotNullContract {
    @Test("joins with AND")
    func joinsWithAnd() async throws {
        let statement = text { $0.where("a", 1).whereNotNull("b") }
        #expect(statement.sql == "SELECT * FROM \"users\" WHERE \"a\" = ? AND \"b\" IS NOT NULL")
    }
}

@Suite("query.whereBetween")
struct WhereBetweenContract {
    @Test("includes both ends")
    func includesBothEnds() async throws {
        let statement = text { $0.whereBetween("age", 18, 65) }
        #expect(statement.sql == "SELECT * FROM \"users\" WHERE \"age\" BETWEEN ? AND ?")
        #expect(statement.bindings == [.int(18), .int(65)])
    }
}

@Suite("query.join")
struct JoinContract {
    @Test("adds INNER JOIN \"table\" ON \"first\" op \"second\"")
    func addsInnerJoin() async throws {
        let statement = text { $0.join("posts", "users.id", "=", "posts.user_id") }
        #expect(statement.sql == "SELECT * FROM \"users\" INNER JOIN \"posts\" ON \"users\".\"id\" = \"posts\".\"user_id\"")
    }

    @Test("accepts the same operators as where")
    func acceptsTheSameOperatorsAsWhere() async throws {
        let statement = text { $0.join("posts", "users.id", "<>", "posts.user_id") }
        #expect(statement.sql.hasSuffix("ON \"users\".\"id\" <> \"posts\".\"user_id\""))
    }
}

@Suite("query.leftJoin")
struct LeftJoinContract {
    @Test("adds LEFT JOIN \"table\" ON \"first\" op \"second\"")
    func addsLeftJoin() async throws {
        let statement = text { $0.leftJoin("posts", "users.id", "=", "posts.user_id") }
        #expect(statement.sql == "SELECT * FROM \"users\" LEFT JOIN \"posts\" ON \"users\".\"id\" = \"posts\".\"user_id\"")
    }
}

@Suite("query.orderBy")
struct OrderByContract {
    @Test("adds the columns in call order")
    func addsTheColumnsInCallOrder() async throws {
        let statement = text { $0.orderBy("name", .asc).orderBy("created_at", .desc) }
        #expect(statement.sql == "SELECT * FROM \"users\" ORDER BY \"name\" ASC, \"created_at\" DESC")
    }
}

@Suite("query.groupBy")
struct GroupByContract {
    @Test("adds the columns in call order")
    func addsTheColumnsInCallOrder() async throws {
        let statement = text { $0.groupBy(["role", "team"]).groupBy(["city"]) }
        #expect(statement.sql == "SELECT * FROM \"users\" GROUP BY \"role\", \"team\", \"city\"")
    }
}

@Suite("query.having")
struct HavingContract {
    @Test("joins HAVING conditions with AND")
    func joinsHavingConditionsWithAnd() async throws {
        let statement = text { $0.groupBy(["role"]).having("total", ">", 2).having("total", "<", 9) }
        #expect(statement.sql == "SELECT * FROM \"users\" GROUP BY \"role\" HAVING \"total\" > ? AND \"total\" < ?")
        #expect(statement.bindings == [.int(2), .int(9)])
    }
}

@Suite("query.limit")
struct LimitContract {
    @Test("replaces an earlier limit")
    func replacesAnEarlierLimit() async throws {
        let statement = text { $0.limit(10).limit(5) }
        #expect(statement.sql == "SELECT * FROM \"users\" LIMIT ?")
        #expect(statement.bindings == [.int(5)])
    }
}

@Suite("query.offset")
struct OffsetContract {
    @Test("replaces an earlier offset")
    func replacesAnEarlierOffset() async throws {
        let statement = text { $0.limit(5).offset(10).offset(20) }
        #expect(statement.sql == "SELECT * FROM \"users\" LIMIT ? OFFSET ?")
        #expect(statement.bindings == [.int(5), .int(20)])
    }

    @Test("SQLite gets LIMIT -1 for an offset without a limit; Postgres does not")
    func offsetWithoutLimit() async throws {
        #expect(text({ $0.offset(3) }, .sqlite).sql == "SELECT * FROM \"users\" LIMIT -1 OFFSET ?")
        #expect(text({ $0.offset(3) }, .postgres).sql == "SELECT * FROM \"users\" OFFSET ?")
    }
}

@Suite("query.toSQL")
struct ToSQLContract {
    @Test("writes SELECT columns FROM table, joins, WHERE, GROUP BY, HAVING, ORDER BY, LIMIT and OFFSET in this order")
    func writesTheClausesInOrder() async throws {
        // Call the builders in a scrambled order. The SQL order stays fixed.
        let statement = text {
            $0.offset(10).limit(5)
                .orderBy("total", .desc)
                .having("total", ">", 1)
                .groupBy(["role"])
                .where("active", true)
                .join("teams", "users.team_id", "=", "teams.id")
                .select(["role"]).selectRaw("count(*) as total")
        }
        #expect(statement.sql == "SELECT \"role\", count(*) as total FROM \"users\" INNER JOIN \"teams\" ON \"users\".\"team_id\" = \"teams\".\"id\" WHERE \"active\" = ? GROUP BY \"role\" HAVING \"total\" > ? ORDER BY \"total\" DESC LIMIT ? OFFSET ?")
        #expect(statement.bindings == [.bool(true), .int(1), .int(5), .int(10)])
    }

    @Test("quotes every name with the dialect and puts every value in bindings")
    func quotesEveryNameWithTheDialectAndPutsEveryValueInBindings() async throws {
        for dialect in [SQLDialect.postgres, .sqlite] {
            let statement = text({ $0.select(["a\"b"]).where("c", "x'; DROP TABLE users; --").orderBy("d", .asc) }, dialect)
            #expect(statement.sql == "SELECT \"a\"\"b\" FROM \"users\" WHERE \"c\" = ? ORDER BY \"d\" ASC")
            #expect(statement.bindings == [.string("x'; DROP TABLE users; --")])
        }
        let quoted = makeDB(.postgres).db.table("we\"ird").toSQL()
        #expect(quoted.sql == "SELECT * FROM \"we\"\"ird\"")
    }
}

// MARK: Reading

@Suite("query.get")
struct GetContract {
    @Test("returns the rows in result order")
    func returnsTheRowsInResultOrder() async throws {
        for dialect in [SQLDialect.postgres, .sqlite] {
            let (db, driver) = makeDB(dialect, rows: [[userRow(2, "Bob"), userRow(1, "Ann")]])
            let users = try await db.table("users").where("age", ">", 18).get(User.self)
            #expect(users == [User(id: 2, name: "Bob"), User(id: 1, name: "Ann")])
            let placeholder = dialect == .postgres ? "$1" : "?"
            #expect(driver.calls == [RecordedCall(kind: "query", sql: "SELECT * FROM \"users\" WHERE \"age\" > \(placeholder)", bindings: [.int(18)])])
        }
    }
}

@Suite("query.first")
struct FirstContract {
    @Test("runs the query with LIMIT 1 and returns the row")
    func runsWithLimitOne() async throws {
        let (db, driver) = makeDB(.postgres, rows: [[userRow(1, "Ann")]])
        let user = try await db.table("users").orderBy("id", .asc).first(User.self)
        #expect(user == User(id: 1, name: "Ann"))
        #expect(driver.calls == [RecordedCall(kind: "query", sql: "SELECT * FROM \"users\" ORDER BY \"id\" ASC LIMIT $1", bindings: [.int(1)])])
    }

    @Test("returns nil when there is no row")
    func returnsNilWhenThereIsNoRow() async throws {
        let (db, _) = makeDB(.sqlite, rows: [[]])
        #expect(try await db.table("users").first(User.self) == nil)
    }
}

@Suite("query.find")
struct FindContract {
    @Test("adds \"id\" = id and LIMIT 1")
    func addsIdAndLimitOne() async throws {
        for dialect in [SQLDialect.postgres, .sqlite] {
            let (db, driver) = makeDB(dialect, rows: [[userRow(7, "Gus")]])
            let user = try await db.table("users").find(User.self, 7)
            #expect(user == User(id: 7, name: "Gus"))
            let (first, second) = dialect == .postgres ? ("$1", "$2") : ("?", "?")
            #expect(driver.calls == [RecordedCall(kind: "query", sql: "SELECT * FROM \"users\" WHERE \"id\" = \(first) LIMIT \(second)", bindings: [.int(7), .int(1)])])
        }
    }

    @Test("returns nil for an unknown id")
    func returnsNilForAnUnknownId() async throws {
        let (db, _) = makeDB(.sqlite, rows: [[]])
        #expect(try await db.table("users").find(User.self, 99) == nil)
    }
}

@Suite("query.rowsQuery")
struct RowsQueryContract {
    @Test("returns the rows in result order")
    func returnsTheRowsInResultOrder() async throws {
        let scripted = [userRow(3, "C"), userRow(1, "A")]
        let (db, driver) = makeDB(.sqlite, rows: [scripted])
        let rows = try await db.table("users").rows()
        #expect(rows == scripted)
        #expect(driver.calls.map(\.sql) == ["SELECT * FROM \"users\""])
    }
}

@Suite("query.value")
struct ValueContract {
    @Test("returns the column of the first row")
    func returnsTheColumnOfTheFirstRow() async throws {
        let (db, driver) = makeDB(.postgres, rows: [[row(["name": .string("Ann")])]])
        let value = try await db.table("users").where("id", 1).value("name")
        #expect(value == .string("Ann"))
        #expect(driver.calls.first?.sql == "SELECT \"name\" FROM \"users\" WHERE \"id\" = $1 LIMIT $2")
    }

    @Test("returns nil when there is no row")
    func returnsNilWhenThereIsNoRow() async throws {
        let (db, _) = makeDB(.sqlite, rows: [[]])
        #expect(try await db.table("users").value("name") == nil)
    }
}

@Suite("query.pluck")
struct PluckContract {
    @Test("returns the values in result order")
    func returnsTheValuesInResultOrder() async throws {
        let (db, driver) = makeDB(.sqlite, rows: [[row(["name": .string("B")]), row(["name": .string("A")])]])
        let values = try await db.table("users").pluck("name")
        #expect(values == [.string("B"), .string("A")])
        #expect(driver.calls.first?.sql == "SELECT \"name\" FROM \"users\"")
    }
}

@Suite("query.count")
struct CountContract {
    @Test("runs SELECT count(*) with the same conditions and ignores the limit, offset and order")
    func runsSelectCount() async throws {
        for dialect in [SQLDialect.postgres, .sqlite] {
            let (db, driver) = makeDB(dialect, rows: [[row(["aggregate": .int(12)])]])
            let total = try await db.table("users").where("active", true)
                .orderBy("name", .asc).limit(5).offset(10).count()
            #expect(total == 12)
            let placeholder = dialect == .postgres ? "$1" : "?"
            let flag: SQLValue = dialect == .postgres ? .bool(true) : .int(1)
            #expect(driver.calls == [RecordedCall(kind: "query", sql: "SELECT count(*) AS \"aggregate\" FROM \"users\" WHERE \"active\" = \(placeholder)", bindings: [flag])])
        }
    }

    @Test("counts the groups of a grouped query in a subquery")
    func countsGroups() async throws {
        let (db, driver) = makeDB(.sqlite, rows: [[row(["aggregate": .int(3)])]])
        let total = try await db.table("users").groupBy(["role"]).having("total", ">", 1).count()
        #expect(total == 3)
        #expect(driver.calls.first?.sql == "SELECT count(*) AS \"aggregate\" FROM (SELECT 1 FROM \"users\" GROUP BY \"role\" HAVING \"total\" > ?) AS \"count_table\"")
    }
}

@Suite("query.exists")
struct ExistsContract {
    @Test("returns true when at least one row matches")
    func returnsTrueWhenAtLeastOneRowMatches() async throws {
        let (db, driver) = makeDB(.sqlite, rows: [[row(["1": .int(1)])], []])
        #expect(try await db.table("users").where("id", 1).exists() == true)
        #expect(try await db.table("users").where("id", 2).exists() == false)
        #expect(driver.calls.first?.sql == "SELECT 1 FROM \"users\" WHERE \"id\" = ? LIMIT ?")
    }
}

@Suite("query.min")
struct MinContract {
    @Test("returns the smallest value")
    func returnsTheSmallestValue() async throws {
        let (db, driver) = makeDB(.postgres, rows: [[row(["aggregate": .int(4)])]])
        #expect(try await db.table("users").where("active", true).min("age") == .int(4))
        #expect(driver.calls.first?.sql == "SELECT min(\"age\") AS \"aggregate\" FROM \"users\" WHERE \"active\" = $1")
    }

    @Test("returns nil when no row matches")
    func returnsNilWhenNoRowMatches() async throws {
        let (db, _) = makeDB(.sqlite, rows: [[row(["aggregate": .null])], []])
        #expect(try await db.table("users").min("age") == nil)
        #expect(try await db.table("users").min("age") == nil)
    }
}

@Suite("query.max")
struct MaxContract {
    @Test("returns the largest value")
    func returnsTheLargestValue() async throws {
        let (db, driver) = makeDB(.sqlite, rows: [[row(["aggregate": .int(90)])]])
        #expect(try await db.table("users").max("age") == .int(90))
        #expect(driver.calls.first?.sql == "SELECT max(\"age\") AS \"aggregate\" FROM \"users\"")
    }

    @Test("returns nil when no row matches")
    func returnsNilWhenNoRowMatches() async throws {
        let (db, _) = makeDB(.sqlite, rows: [[row(["aggregate": .null])]])
        #expect(try await db.table("users").max("age") == nil)
    }
}

@Suite("query.sum")
struct SumContract {
    @Test("returns the sum")
    func returnsTheSum() async throws {
        let (db, driver) = makeDB(.sqlite, rows: [[row(["aggregate": .int(100)])]])
        #expect(try await db.table("orders").sum("total") == .int(100))
        #expect(driver.calls.first?.sql == "SELECT sum(\"total\") AS \"aggregate\" FROM \"orders\"")
    }

    @Test("returns nil when no row matches")
    func returnsNilWhenNoRowMatches() async throws {
        let (db, _) = makeDB(.sqlite, rows: [[row(["aggregate": .null])]])
        #expect(try await db.table("orders").sum("total") == nil)
    }
}

@Suite("query.avg")
struct AvgContract {
    @Test("returns nil when no row matches")
    func returnsNilWhenNoRowMatches() async throws {
        let (db, _) = makeDB(.sqlite, rows: [[row(["aggregate": .null])]])
        #expect(try await db.table("users").avg("age") == nil)
    }

    @Test("converts an int or decimal result to Double")
    func convertsAnIntOrDecimalResultToDouble() async throws {
        let (db, driver) = makeDB(.postgres, rows: [
            [row(["aggregate": .int(3)])],
            [row(["aggregate": .decimal(Decimal(string: "2.5")!)])],
            [row(["aggregate": .double(1.25)])],
        ])
        #expect(try await db.table("users").avg("age") == 3.0)
        #expect(try await db.table("users").avg("age") == 2.5)
        #expect(try await db.table("users").avg("age") == 1.25)
        #expect(driver.calls.first?.sql == "SELECT avg(\"age\") AS \"aggregate\" FROM \"users\"")
    }
}

// MARK: Writing

@Suite("query.insert")
struct InsertContract {
    @Test("writes the columns in name order")
    func writesTheColumnsInNameOrder() async throws {
        for dialect in [SQLDialect.postgres, .sqlite] {
            let (db, driver) = makeDB(dialect, counts: [1])
            try await db.table("users").insert(["name": "Ann", "age": 30, "email": "a@x.io"])
            let marks = dialect == .postgres ? "$1, $2, $3" : "?, ?, ?"
            #expect(driver.calls == [RecordedCall(
                kind: "execute",
                sql: "INSERT INTO \"users\" (\"age\", \"email\", \"name\") VALUES (\(marks))",
                bindings: [.int(30), .string("a@x.io"), .string("Ann")]
            )])
        }
    }

    @Test("a nil value inserts NULL")
    func aNilValueInsertsNull() async throws {
        let (db, driver) = makeDB(.sqlite, counts: [1])
        try await db.table("users").insert(["name": "Ann", "bio": nil])
        #expect(driver.calls.first?.sql == "INSERT INTO \"users\" (\"bio\", \"name\") VALUES (?, ?)")
        #expect(driver.calls.first?.bindings == [.null, .string("Ann")])
    }

    @Test("an empty row inserts DEFAULT VALUES")
    func anEmptyRowInsertsDefaultValues() async throws {
        let (db, driver) = makeDB(.sqlite, counts: [1])
        try await db.table("users").insert([:])
        #expect(driver.calls.first?.sql == "INSERT INTO \"users\" DEFAULT VALUES")
    }
}

@Suite("query.insertRows")
struct InsertRowsContract {
    @Test("writes one INSERT with one VALUES group for each row")
    func writesOneInsertWithOneValuesGroupForEachRow() async throws {
        let (db, driver) = makeDB(.postgres, counts: [2])
        try await db.table("users").insert(rows: [["name": "Ann", "age": 1], ["name": "Bob", "age": 2]])
        #expect(driver.calls == [RecordedCall(
            kind: "execute",
            sql: "INSERT INTO \"users\" (\"age\", \"name\") VALUES ($1, $2), ($3, $4)",
            bindings: [.int(1), .string("Ann"), .int(2), .string("Bob")]
        )])
    }

    @Test("does nothing for an empty list")
    func doesNothingForAnEmptyList() async throws {
        let (db, driver) = makeDB(.sqlite)
        try await db.table("users").insert(rows: [])
        #expect(driver.calls.isEmpty)
    }

    @Test("throws DatabaseError (kind query) when the rows have different keys")
    func throwsWhenTheRowsHaveDifferentKeys() async throws {
        let (db, driver) = makeDB(.sqlite)
        do {
            try await db.table("users").insert(rows: [["name": "Ann"], ["email": "b@x.io"]])
            Issue.record("The insert must throw.")
        } catch let error as DatabaseError {
            #expect(error.kind == .query)
        }
        #expect(driver.calls.isEmpty)
    }
}

@Suite("query.insertGetId")
struct InsertGetIdContract {
    @Test("uses RETURNING \"id\" on both dialects")
    func usesReturningIdOnBothDialects() async throws {
        for dialect in [SQLDialect.postgres, .sqlite] {
            let (db, driver) = makeDB(dialect, rows: [[row(["id": .int(42)])]])
            let id = try await db.table("users").insertGetId(["name": "Ann"])
            #expect(id == 42)
            let mark = dialect == .postgres ? "$1" : "?"
            #expect(driver.calls == [RecordedCall(
                kind: "query",
                sql: "INSERT INTO \"users\" (\"name\") VALUES (\(mark)) RETURNING \"id\"",
                bindings: [.string("Ann")]
            )])
        }
    }

    @Test("throws DatabaseError (kind query) when no id comes back")
    func throwsWhenNoIdComesBack() async throws {
        let (db, _) = makeDB(.sqlite, rows: [[]])
        await #expect(throws: DatabaseError.self) { _ = try await db.table("users").insertGetId(["name": "Ann"]) }
    }
}

@Suite("query.update")
struct UpdateContract {
    @Test("applies the where conditions and returns the changed row count")
    func appliesTheWhereConditionsAndReturnsTheChangedRowCount() async throws {
        for dialect in [SQLDialect.postgres, .sqlite] {
            let (db, driver) = makeDB(dialect, counts: [3])
            let changed = try await db.table("users").where("role", "guest").update(["name": "X", "age": 5])
            #expect(changed == 3)
            let marks = dialect == .postgres ? ("$1", "$2", "$3") : ("?", "?", "?")
            #expect(driver.calls == [RecordedCall(
                kind: "execute",
                sql: "UPDATE \"users\" SET \"age\" = \(marks.0), \"name\" = \(marks.1) WHERE \"role\" = \(marks.2)",
                bindings: [.int(5), .string("X"), .string("guest")]
            )])
        }
    }

    @Test("a nil value sets NULL")
    func aNilValueSetsNull() async throws {
        let (db, driver) = makeDB(.sqlite, counts: [1])
        _ = try await db.table("users").where("id", 1).update(["bio": nil])
        #expect(driver.calls.first?.sql == "UPDATE \"users\" SET \"bio\" = ? WHERE \"id\" = ?")
        #expect(driver.calls.first?.bindings == [.null, .int(1)])
    }
}

@Suite("query.delete")
struct DeleteContract {
    @Test("applies the where conditions and returns the deleted row count")
    func appliesTheWhereConditionsAndReturnsTheDeletedRowCount() async throws {
        let (db, driver) = makeDB(.postgres, counts: [2])
        let deleted = try await db.table("users").where("active", false).delete()
        #expect(deleted == 2)
        #expect(driver.calls == [RecordedCall(kind: "execute", sql: "DELETE FROM \"users\" WHERE \"active\" = $1", bindings: [.bool(false)])])
    }

    @Test("without a condition deletes every row")
    func withoutAConditionDeletesEveryRow() async throws {
        let (db, driver) = makeDB(.sqlite, counts: [9])
        #expect(try await db.table("users").delete() == 9)
        #expect(driver.calls == [RecordedCall(kind: "execute", sql: "DELETE FROM \"users\"", bindings: [])])
    }
}

@Suite("query.upsert")
struct UpsertContract {
    @Test("writes INSERT … ON CONFLICT (uniqueBy) DO UPDATE SET column = excluded.column for each update column (the same SQL on both dialects)")
    func writesInsertOnConflict() async throws {
        for dialect in [SQLDialect.postgres, .sqlite] {
            let (db, driver) = makeDB(dialect, counts: [2])
            _ = try await db.table("users").upsert(
                [["email": "a@x.io", "name": "Ann"], ["email": "b@x.io", "name": "Bob"]],
                uniqueBy: ["email"],
                update: ["name"]
            )
            let marks = dialect == .postgres ? "($1, $2), ($3, $4)" : "(?, ?), (?, ?)"
            #expect(driver.calls == [RecordedCall(
                kind: "execute",
                sql: "INSERT INTO \"users\" (\"email\", \"name\") VALUES \(marks) ON CONFLICT (\"email\") DO UPDATE SET \"name\" = excluded.\"name\"",
                bindings: [.string("a@x.io"), .string("Ann"), .string("b@x.io"), .string("Bob")]
            )])
        }
    }

    @Test("writes one SET assignment for each update column and DO NOTHING for none")
    func multipleUpdateColumns() async throws {
        let (db, driver) = makeDB(.sqlite, counts: [1, 1])
        _ = try await db.table("t").upsert([["a": 1, "b": 2, "c": 3]], uniqueBy: ["a", "b"], update: ["c", "b"])
        _ = try await db.table("t").upsert([["a": 1]], uniqueBy: ["a"], update: [])
        #expect(driver.calls[0].sql.hasSuffix("ON CONFLICT (\"a\", \"b\") DO UPDATE SET \"c\" = excluded.\"c\", \"b\" = excluded.\"b\""))
        #expect(driver.calls[1].sql.hasSuffix("ON CONFLICT (\"a\") DO NOTHING"))
    }

    @Test("returns the affected row count")
    func returnsTheAffectedRowCount() async throws {
        let (db, _) = makeDB(.sqlite, counts: [5])
        let count = try await db.table("t").upsert([["a": 1]], uniqueBy: ["a"], update: [])
        #expect(count == 5)
        #expect(try await db.table("t").upsert([], uniqueBy: ["a"], update: []) == 0)
    }
}

@Suite("query.increment")
struct IncrementContract {
    @Test("sets column = column + amount on the matching rows and returns the changed row count")
    func setsColumnPlusAmount() async throws {
        let (db, driver) = makeDB(.postgres, counts: [4])
        let changed = try await db.table("posts").where("author_id", 3).increment("views", by: 2)
        #expect(changed == 4)
        #expect(driver.calls == [RecordedCall(
            kind: "execute",
            sql: "UPDATE \"posts\" SET \"views\" = \"views\" + $1 WHERE \"author_id\" = $2",
            bindings: [.int(2), .int(3)]
        )])
    }
}

@Suite("query.decrement")
struct DecrementContract {
    @Test("sets column = column - amount on the matching rows")
    func setsColumnMinusAmount() async throws {
        let (db, driver) = makeDB(.sqlite, counts: [1])
        _ = try await db.table("posts").where("id", 1).decrement("stock", by: 1)
        #expect(driver.calls == [RecordedCall(
            kind: "execute",
            sql: "UPDATE \"posts\" SET \"stock\" = \"stock\" - ? WHERE \"id\" = ?",
            bindings: [.int(1), .int(1)]
        )])
    }
}

// MARK: Pagination

@Suite("query.paginate")
struct PaginateContract {
    @Test("reads the page from the request's page query value; a missing, invalid or smaller value than 1 gives page 1")
    func readsThePage() async throws {
        let cases: [(String, Int)] = [
            ("/users", 1), ("/users?page=3", 3), ("/users?page=abc", 1), ("/users?page=0", 1),
            ("/users?page=-4", 1), ("/users?page=", 1), ("/users?page=2.5", 1),
        ]
        for (uri, expected) in cases {
            let (db, _) = makeDB(.sqlite, rows: [[row(["aggregate": .int(100)])], []])
            let result = try await db.table("users").paginate(User.self, perPage: 10, request: request(uri))
            #expect(result.page.currentPage == expected, "uri \(uri)")
        }
    }

    @Test("runs count() for the total and the query with LIMIT perPage and OFFSET (page - 1) * perPage")
    func runsCountAndLimitOffset() async throws {
        for dialect in [SQLDialect.postgres, .sqlite] {
            let (db, driver) = makeDB(dialect, rows: [[row(["aggregate": .int(25)])], [userRow(11, "K"), userRow(12, "L")]])
            let result = try await db.table("users").where("active", true).orderBy("id", .asc)
                .paginate(User.self, perPage: 10, request: request("/users?page=2"))
            #expect(result.items == [User(id: 11, name: "K"), User(id: 12, name: "L")])
            #expect(result.page.total == 25)
            let p = dialect == .postgres ? ["$1", "$2", "$3", "$4"] : ["?", "?", "?", "?"]
            let flag: SQLValue = dialect == .postgres ? .bool(true) : .int(1)
            #expect(driver.calls == [
                RecordedCall(kind: "query", sql: "SELECT count(*) AS \"aggregate\" FROM \"users\" WHERE \"active\" = \(p[0])", bindings: [flag]),
                RecordedCall(kind: "query", sql: "SELECT * FROM \"users\" WHERE \"active\" = \(p[0]) ORDER BY \"id\" ASC LIMIT \(p[1]) OFFSET \(p[2])", bindings: [flag, .int(10), .int(10)]),
            ])
        }
    }

    @Test("sets path to the request path and query to the other query values, and hasMorePages to page < last page")
    func setsPathQueryAndHasMorePages() async throws {
        let cases: [(page: Int, more: Bool)] = [(1, true), (2, true), (3, false), (4, false)]
        for (page, more) in cases {
            let (db, _) = makeDB(.sqlite, rows: [[row(["aggregate": .int(25)])], []])
            let result = try await db.table("users").paginate(User.self, perPage: 10, request: request("/admin/users?sort=name&page=\(page)&q=a%20b"))
            #expect(result.page == Pagination(currentPage: page, perPage: 10, total: 25, path: "/admin/users", query: ["sort": "name", "q": "a b"], hasMorePages: more))
        }
    }

    @Test("an empty table has one page and no more pages")
    func emptyTable() async throws {
        let (db, _) = makeDB(.sqlite, rows: [[row(["aggregate": .int(0)])], []])
        let result = try await db.table("users").paginate(User.self, perPage: 10, request: request("/users"))
        #expect(result.items.isEmpty)
        #expect(result.page.hasMorePages == false)
    }
}

@Suite("query.simplePaginate")
struct SimplePaginateContract {
    @Test("fetches perPage + 1 rows to set hasMorePages and returns at most perPage items")
    func fetchesOneExtraRow() async throws {
        let (db, driver) = makeDB(.postgres, rows: [[userRow(1, "A"), userRow(2, "B"), userRow(3, "C")], [userRow(3, "C")]])
        let first = try await db.table("users").simplePaginate(User.self, perPage: 2, request: request("/users"))
        #expect(first.items == [User(id: 1, name: "A"), User(id: 2, name: "B")])
        #expect(first.page.hasMorePages == true)
        let second = try await db.table("users").simplePaginate(User.self, perPage: 2, request: request("/users?page=2"))
        #expect(second.items == [User(id: 3, name: "C")])
        #expect(second.page.hasMorePages == false)
        #expect(driver.calls[0] == RecordedCall(kind: "query", sql: "SELECT * FROM \"users\" LIMIT $1 OFFSET $2", bindings: [.int(3), .int(0)]))
        #expect(driver.calls[1].bindings == [.int(3), .int(2)])
        #expect(driver.calls.count == 2)
    }

    @Test("sets total to nil")
    func setsTotalToNil() async throws {
        let (db, _) = makeDB(.sqlite, rows: [[]])
        let result = try await db.table("users").simplePaginate(User.self, perPage: 5, request: request("/u?x=1"))
        #expect(result.page == Pagination(currentPage: 1, perPage: 5, total: nil, path: "/u", query: ["x": "1"], hasMorePages: false))
    }
}

func linkLabels(_ json: JSONValue) -> [String] {
    guard case .object(let object) = json, case .array(let links)? = object["links"] else { return [] }
    return links.compactMap { link in
        if case .object(let fields) = link, case .string(let label)? = fields["label"] { return label }
        return nil
    }
}

@Suite("query.paginationJSON")
struct PaginationJSONContract {
    let users = [User(id: 3, name: "C"), User(id: 4, name: "D")]

    @Test("writes current_page, data, first_page_url, from, last_page, last_page_url, links, next_page_url, path, per_page, prev_page_url, to and total, as Laravel does")
    func writesLaravelKeys() async throws {
        let page = Pagination(currentPage: 2, perPage: 2, total: 5, path: "/users", query: [:], hasMorePages: true)
        let json = try page.json(users)
        let expected: JSONValue = [
            "current_page": 2,
            "data": [["id": 3, "name": "C"], ["id": 4, "name": "D"]],
            "first_page_url": "/users?page=1",
            "from": 3,
            "last_page": 3,
            "last_page_url": "/users?page=3",
            "links": [
                ["url": "/users?page=1", "label": "&laquo; Previous", "active": false],
                ["url": "/users?page=1", "label": "1", "active": false],
                ["url": "/users?page=2", "label": "2", "active": true],
                ["url": "/users?page=3", "label": "3", "active": false],
                ["url": "/users?page=3", "label": "Next &raquo;", "active": false],
            ],
            "next_page_url": "/users?page=3",
            "path": "/users",
            "per_page": 2,
            "prev_page_url": "/users?page=1",
            "to": 4,
            "total": 5,
        ]
        #expect(json == expected)
    }

    @Test("an empty page has null from and to; the first page has no previous url")
    func emptyPage() async throws {
        let page = Pagination(currentPage: 1, perPage: 10, total: 0, path: "/users", query: [:], hasMorePages: false)
        let json = try page.json([User]())
        guard case .object(let object) = json else { Issue.record("not an object"); return }
        #expect(object["from"] == .null)
        #expect(object["to"] == .null)
        #expect(object["prev_page_url"] == .null)
        #expect(object["next_page_url"] == .null)
        #expect(object["last_page"] == .int(1))
        #expect(object["total"] == .int(0))
        #expect(object["data"] == .array([]))
    }

    @Test("leaves out last_page, last_page_url and total when total is nil (simplePaginate)")
    func leavesOutLastPageWhenTotalIsNil() async throws {
        let page = Pagination(currentPage: 2, perPage: 2, total: nil, path: "/users", query: [:], hasMorePages: true)
        guard case .object(let object) = try page.json(users) else { Issue.record("not an object"); return }
        #expect(object["last_page"] == nil)
        #expect(object["last_page_url"] == nil)
        #expect(object["total"] == nil)
        #expect(object["next_page_url"] == .string("/users?page=3"))
        #expect(object["from"] == .int(3))
        #expect(object["to"] == .int(4))
        #expect(Set(object.keys) == ["current_page", "data", "first_page_url", "from", "links", "next_page_url", "path", "per_page", "prev_page_url", "to"])
    }

    @Test("writes the page URLs as path?page=n with the other query values kept in name order")
    func writesThePageUrls() async throws {
        let page = Pagination(currentPage: 2, perPage: 2, total: 6, path: "/users", query: ["sort": "name", "filter": "a b&c"], hasMorePages: true)
        guard case .object(let object) = try page.json(users) else { Issue.record("not an object"); return }
        // Laravel writes the other query values first and the page last.
        #expect(object["first_page_url"] == .string("/users?filter=a%20b%26c&sort=name&page=1"))
        #expect(object["next_page_url"] == .string("/users?filter=a%20b%26c&sort=name&page=3"))
        #expect(object["prev_page_url"] == .string("/users?filter=a%20b%26c&sort=name&page=1"))
        #expect(object["last_page_url"] == .string("/users?filter=a%20b%26c&sort=name&page=3"))
    }

    @Test("writes links as [{url, label, active}] with « Previous, the page numbers and Next »")
    func writesLinks() async throws {
        // The first page: the previous link has no url.
        let first = Pagination(currentPage: 1, perPage: 2, total: 4, path: "/p", query: [:], hasMorePages: true)
        guard case .object(let object) = try first.json(users), case .array(let links)? = object["links"] else { Issue.record("no links"); return }
        #expect(links.first == ["url": nil, "label": "&laquo; Previous", "active": false])
        #expect(links.last == ["url": "/p?page=2", "label": "Next &raquo;", "active": false])
        #expect(linkLabels(.object(object)) == ["&laquo; Previous", "1", "2", "Next &raquo;"])
    }

    @Test("long page lists use Laravel's window with gaps")
    func longLists() async throws {
        func labels(_ current: Int) throws -> [String] {
            let page = Pagination(currentPage: current, perPage: 10, total: 200, path: "/p", query: [:], hasMorePages: current < 20)
            return linkLabels(try page.json([User]()))
        }
        let start = (1...10).map(String.init) + ["...", "19", "20"]
        let middle = ["1", "2", "..."] + (7...13).map(String.init) + ["...", "19", "20"]
        let end = ["1", "2", "..."] + (11...20).map(String.init)
        #expect(try labels(1) == ["&laquo; Previous"] + start + ["Next &raquo;"])
        #expect(try labels(7) == ["&laquo; Previous"] + start + ["Next &raquo;"])
        #expect(try labels(10) == ["&laquo; Previous"] + middle + ["Next &raquo;"])
        #expect(try labels(20) == ["&laquo; Previous"] + end + ["Next &raquo;"])
    }

    @Test("a gap link has a null url and is not active")
    func gapLink() async throws {
        let page = Pagination(currentPage: 1, perPage: 10, total: 200, path: "/p", query: [:], hasMorePages: true)
        guard case .object(let object) = try page.json([User]()), case .array(let links)? = object["links"] else { Issue.record("no links"); return }
        #expect(links[11] == ["url": nil, "label": "...", "active": false])
    }
}

// MARK: Invariants

@Suite("query invariants")
struct Invariants {
    @Test("Every Query method that returns a Query returns a new value; the receiver does not change.")
    func everyQueryMethodReturnsANewValue() async throws {
        let base = makeDB(.sqlite).db.table("users")
        let original = base.toSQL()
        let derived: [Query] = [
            base.select(["id"]), base.selectRaw("1"), base.where("a", 1), base.where("a", ">", 1),
            base.orWhere("a", 1), base.orWhere("a", "<", 1), base.where { $0.where("a", 1) },
            base.orWhere { $0.where("a", 1) }, base.whereIn("a", [1]), base.whereNotIn("a", [1]),
            base.whereNull("a"), base.whereNotNull("a"), base.whereBetween("a", 1, 2),
            base.join("b", "a.x", "=", "b.y"), base.leftJoin("b", "a.x", "=", "b.y"),
            base.orderBy("a", .asc), base.groupBy(["a"]), base.having("a", ">", 1),
            base.limit(1), base.offset(1),
        ]
        for query in derived {
            #expect(query.toSQL() != original)
        }
        #expect(base.toSQL() == original)

        // A branch does not change its parent.
        let parent = base.where("a", 1)
        let before = parent.toSQL()
        _ = parent.where("b", 2).limit(3)
        #expect(parent.toSQL() == before)

        // A bad operator on a branch does not poison the parent.
        let (db, _) = makeDB(.sqlite, rows: [[]])
        let good = db.table("users")
        _ = good.where("a", "bad", 1)
        _ = try await good.rows()
    }

    @Test("Names are always quoted with the dialect and values are always bindings, so input can never change the SQL structure (except selectRaw, which is for developer text only).")
    func namesAreQuotedAndValuesAreBindings() async throws {
        let hostile = "1; DROP TABLE users; --"
        for dialect in [SQLDialect.postgres, .sqlite] {
            let (db, driver) = makeDB(dialect, rows: [[], [], []], counts: [0, 0, 0, 0, 0])
            let query = db.table("users").where("name", hostile).whereIn("id", [hostile]).whereBetween("age", hostile, hostile)
            _ = try await query.get(User.self)
            _ = try await query.update(["name": hostile])
            _ = try await query.delete()
            try await db.table("users").insert(["name": hostile])
            _ = try await db.table("users").upsert([["email": hostile]], uniqueBy: ["email"], update: ["email"])
            _ = try await db.table("users").increment("views", by: 1)
            for call in driver.calls {
                #expect(!call.sql.contains("DROP"))
                #expect(!call.sql.contains(hostile))
            }
            #expect(driver.calls.contains { $0.bindings.contains(.string(hostile)) })
        }
    }
}
