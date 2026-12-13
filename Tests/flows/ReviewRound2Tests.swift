// Regression tests for the findings of review round 2 that need a real Postgres:
// R-025 (unique and exists with a number on Postgres) and R-026 (untyped string bindings).
// The Postgres tests run in the serialized suite PostgresFlows, because migrate:fresh of the other
// flows drops every table of the shared database. They run only when DATABASE_TEST_URL is set.

import Foundation
import LaraswiftClock
import LaraswiftDatabase
import LaraswiftDatabaseValidation
import LaraswiftHttp
import LaraswiftPostgresDriver
import LaraswiftQuery
import LaraswiftSql
import LaraswiftValidation
import Logging
import Testing

private struct ZeroClock: WallClock {
    func now() -> Date { Date(timeIntervalSince1970: 0) }
}

private let quietLogger = Logger(label: "laraswift.flows.review-round-2", factory: { _ in SwiftLogNoOpLogHandler() })

/// Runs the body with a Database over a pool of the Postgres of DATABASE_TEST_URL.
private func withPostgres<T: Sendable>(_ body: (Database) async throws -> T) async throws -> T {
    let url = try #require(ProcessInfo.processInfo.environment["DATABASE_TEST_URL"])
    let driver = try PostgresDriver(url: url, poolSize: 2, logger: quietLogger)
    let runner = Task { try await driver.run() }
    let result: T
    do {
        result = try await body(Database(driver: driver, clock: ZeroClock()))
    } catch {
        runner.cancel()
        try? await runner.value
        throw error
    }
    runner.cancel()
    try await runner.value
    return result
}

/// The messages of one field that is checked with one rule against the database.
private func messages(_ value: JSONValue, _ rule: Rule, _ database: Database) async throws -> [String] {
    var services = Services()
    services.set(database)
    let errors = try await validate(["f": value], rules: ["f": [rule]], services: services)
    return errors["f"] ?? []
}

// MARK: - R-026 without a database

@Test("R-026: the query builder writes ? only after a column operator, in IN and BETWEEN lists, and after LIMIT and OFFSET")
func builderWritesOnlyInferablePlaceholders() throws {
    // The driver does not connect when it is made.
    let driver = try PostgresDriver(url: "postgres://u:p@127.0.0.1:1/db", poolSize: 1, logger: quietLogger)
    let db = Database(driver: driver, clock: ZeroClock())
    let queries: [Query] = [
        db.table("t").where("a", "x").where("b", ">=", 3).orWhere("c", "like", "%y%").orWhere("d", "!=", "z"),
        db.table("t").where("a", nil).where("b", "!=", nil).orWhere("c", nil).whereNull("d").whereNotNull("e"),
        db.table("t").whereIn("a", ["1", "2"]).whereNotIn("b", [3, 4]).whereIn("c", []),
        db.table("t").whereBetween("a", "1", "9").where { $0.where("b", "x").orWhere("c", "y") },
        db.table("t").groupBy(["a"]).having("a", ">", 1).orderBy("a", .desc).limit(5).offset(10),
        db.table("t").join("u", "t.id", "=", "u.t_id").leftJoin("v", "t.id", "=", "v.t_id").where("t.a", "x").limit(1),
    ]
    // These contexts give the server a type for the parameter. Nothing else may keep a ?.
    let inferable = [
        #"(=|!=|<>|<|>|<=|>=|LIKE|NOT LIKE) \?"#,
        #"BETWEEN \? AND \?"#,
        #"IN \(\?(, \?)*\)"#,
        #"(LIMIT|OFFSET) \?"#,
    ]
    for query in queries {
        var rest = query.toSQL().sql
        for pattern in inferable {
            rest = rest.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        }
        #expect(!rest.contains("?"), "A placeholder in a place that Postgres cannot infer: \(query.toSQL().sql)")
    }
    // whereNull and whereNotNull write no placeholder, also for a nil value of where.
    #expect(!db.table("t").whereNull("a").whereNotNull("b").where("c", nil).toSQL().sql.contains("?"))
}

// MARK: - Postgres

extension PostgresFlows {
    @Test("R-025: unique and exists bind a JSON number as text and a bool as a bool on Postgres")
    func validationWithNumbers() async throws {
        try await withPostgres { db in
            _ = try await db.execute("DROP TABLE IF EXISTS r2_users", [])
            _ = try await db.execute("CREATE TABLE r2_users (id BIGSERIAL PRIMARY KEY, email TEXT, score INTEGER, ratio NUMERIC, active BOOLEAN)", [])
            _ = try await db.execute("INSERT INTO r2_users (email, score, ratio, active) VALUES ('7', 5, 1.5, true), ('a@example.com', 6, 2, false)", [])
            let taken = "The f has already been taken."
            let invalid = "The selected f is invalid."

            // pgExistsWithFormStringId: a form sends every value as a string.
            #expect(try await messages("1", .exists("r2_users", "id"), db).isEmpty)
            #expect(try await messages("999", .exists("r2_users", "id"), db) == [invalid])
            // A JSON number on an integer column.
            #expect(try await messages(.int(1), .exists("r2_users", "id"), db).isEmpty)
            #expect(try await messages(.int(5), .exists("r2_users", "score"), db).isEmpty)
            #expect(try await messages(.int(55), .exists("r2_users", "score"), db) == [invalid])
            // A whole double has no fraction, so an integer column still matches.
            #expect(try await messages(.double(5.0), .exists("r2_users", "score"), db).isEmpty)
            // A fractional number on a numeric column.
            #expect(try await messages(.double(1.5), .exists("r2_users", "ratio"), db).isEmpty)

            // pgUniqueWithJSONNumber: a JSON number on a text column.
            #expect(try await messages(.int(5), .unique("r2_users", "email"), db).isEmpty)
            #expect(try await messages(.int(7), .unique("r2_users", "email"), db) == [taken])
            #expect(try await messages(.int(6), .unique("r2_users", "score"), db) == [taken])
            #expect(try await messages(.int(60), .unique("r2_users", "score"), db).isEmpty)
            #expect(try await messages(.int(7), .unique("r2_users", "email", ignoring: 1), db).isEmpty)

            // A bool stays a bool.
            #expect(try await messages(.bool(true), .exists("r2_users", "active"), db).isEmpty)
            #expect(try await messages(.bool(true), .unique("r2_users", "active"), db) == [taken])
            _ = try await db.execute("DROP TABLE r2_users", [])
        }
    }

    @Test("R-026: a string ? needs a cast where Postgres cannot infer the type: SELECT ?::text IS NULL works")
    func castRuleForUntypedPlaceholders() async throws {
        try await withPostgres { db in
            // With a cast the type is known.
            #expect(try await db.scalar("SELECT ?::text IS NULL", ["x"]) == .bool(false))
            #expect(try await db.scalar("SELECT ?::text IS NULL", [SQLValue.null]) == .bool(true))
            #expect(try await db.scalar("SELECT concat(?::text, 'a')", ["b"]) == .string("ba"))
            #expect(try await db.scalar("SELECT json_build_object('k', ?::text)->>'k'", ["v"]) == .string("v"))

            // Without a cast the server cannot infer the type of the parameter. This is the documented rule.
            for sql in ["SELECT ? IS NULL", "SELECT concat(?, 'a')", "SELECT json_build_object('k', ?)"] {
                let error = await #expect(throws: DatabaseError.self) { _ = try await db.rows(sql, ["x"]) }
                #expect(error?.kind == .query)
                #expect(error?.message.contains("could not determine data type of parameter") == true, "\(sql): \(String(describing: error))")
            }

            // Where the type comes from a column or an operand, no cast is needed.
            _ = try await db.execute("DROP TABLE IF EXISTS r2_items", [])
            _ = try await db.execute("CREATE TABLE r2_items (id BIGINT PRIMARY KEY, name TEXT, price NUMERIC, at TIMESTAMPTZ)", [])
            _ = try await db.execute("INSERT INTO r2_items VALUES (1, 'Ab', 1.5, '2024-01-01T00:00:00Z')", [])
            #expect(try await db.scalar("SELECT count(*) FROM r2_items WHERE ?::text IS NULL OR name = ?", ["x", "Ab"]) == .int(1))
            #expect(try await db.scalar("SELECT count(*) FROM r2_items WHERE id = ?", ["1"]) == .int(1))
            #expect(try await db.scalar("SELECT count(*) FROM r2_items WHERE price = ?", ["1.50"]) == .int(1))
            #expect(try await db.scalar("SELECT count(*) FROM r2_items WHERE at = ?", ["2024-01-01 00:00:00+00"]) == .int(1))
            _ = try await db.execute("DROP TABLE r2_items", [])
        }
    }

    @Test("R-026: every statement of the query builder runs on Postgres with string bindings")
    func builderStatementsRunWithStringBindings() async throws {
        try await withPostgres { db in
            _ = try await db.execute("DROP TABLE IF EXISTS r2_rows", [])
            _ = try await db.execute("CREATE TABLE r2_rows (id BIGINT PRIMARY KEY, name TEXT, qty INTEGER, price NUMERIC, at TIMESTAMPTZ)", [])
            let table = db.table("r2_rows")

            try await table.insert(["id": "1", "name": "one", "qty": "10", "price": "1.50", "at": "2024-01-01 00:00:00+00"])
            try await table.insert(rows: [
                ["id": "2", "name": "two", "qty": "20", "price": "2.50", "at": "2024-01-02 00:00:00+00"],
                ["id": "3", "name": "three", "qty": "30", "price": "3.50", "at": "2024-01-03 00:00:00+00"],
            ])
            #expect(try await table.upsert([["id": "3", "name": "THREE", "qty": "31", "price": "3.75", "at": "2024-01-03 00:00:00+00"]], uniqueBy: ["id"], update: ["name", "qty"]) == 1)
            #expect(try await table.where("id", "3").value("name") == .string("THREE"))

            #expect(try await table.where("id", "1").count() == 1)
            #expect(try await table.where("qty", ">", "15").orWhere("name", "one").count() == 3)
            #expect(try await table.where("name", "like", "t%").count() == 1)
            #expect(try await table.whereIn("id", ["1", "2"]).count() == 2)
            #expect(try await table.whereNotIn("id", ["1", "2"]).count() == 1)
            #expect(try await table.whereBetween("price", "1.00", "2.60").count() == 2)
            #expect(try await table.whereBetween("at", "2024-01-01 00:00:00+00", "2024-01-02 12:00:00+00").count() == 2)
            #expect(try await table.where("name", nil).count() == 0)
            #expect(try await table.whereNull("name").count() == 0)
            #expect(try await table.whereNotNull("name").count() == 3)
            #expect(try await table.where { $0.where("id", "1").orWhere("id", "2") }.count() == 2)
            #expect(try await table.select(["name"]).groupBy(["name"]).having("name", "=", "one").rows().count == 1)
            #expect(try await table.orderBy("id", .asc).limit(2).offset(1).pluck("id") == [.int(2), .int(3)])

            #expect(try await table.where("id", "1").update(["name": "uno", "qty": "11"]) == 1)
            #expect(try await table.where("id", "1").increment("qty", by: 5) == 1)
            #expect(try await table.where("id", "1").value("qty") == .int(16))
            #expect(try await table.where("id", "1").decrement("qty", by: 1) == 1)
            #expect(try await table.orderBy("id", .asc).limit(1).update(["name": "first"]) == 1)
            #expect(try await table.where("id", "2").delete() == 1)
            #expect(try await table.count() == 2)
            _ = try await db.execute("DROP TABLE r2_rows", [])
        }
    }
}
