// Regression tests for R-001: update, delete, increment and decrement with limit, offset, orderBy or a join
// change only the rows that the same SELECT returns.

import Foundation
import Testing
import LaraswiftDatabase
import LaraswiftSql
@testable import LaraswiftQuery

@Suite("query.writeScope")
struct WriteScopeTests {
    @Test("delete with where, orderBy and limit selects the ids with the same SELECT")
    func deleteWithLimit() async throws {
        for dialect in [SQLDialect.postgres, .sqlite] {
            let (db, driver) = makeDB(dialect, counts: [1])
            let deleted = try await db.table("items").where("flag", 1).orderBy("id", .asc).limit(1).delete()
            #expect(deleted == 1)
            let marks = dialect == .postgres ? ("$1", "$2") : ("?", "?")
            #expect(driver.calls == [RecordedCall(
                kind: "execute",
                sql: "DELETE FROM \"items\" WHERE \"id\" IN (SELECT \"items\".\"id\" FROM \"items\" WHERE \"flag\" = \(marks.0) ORDER BY \"id\" ASC LIMIT \(marks.1))",
                bindings: [.int(1), .int(1)]
            )])
        }
    }

    @Test("delete with limit and offset binds both")
    func deleteWithLimitAndOffset() async throws {
        let (db, driver) = makeDB(.postgres, counts: [2])
        _ = try await db.table("items").limit(2).offset(4).delete()
        #expect(driver.calls == [RecordedCall(
            kind: "execute",
            sql: "DELETE FROM \"items\" WHERE \"id\" IN (SELECT \"items\".\"id\" FROM \"items\" LIMIT $1 OFFSET $2)",
            bindings: [.int(2), .int(4)]
        )])
    }

    @Test("an offset without a limit keeps the SQLite LIMIT -1")
    func offsetWithoutLimitOnSQLite() async throws {
        let (db, driver) = makeDB(.sqlite, counts: [0])
        _ = try await db.table("items").offset(3).delete()
        #expect(driver.calls.first?.sql == "DELETE FROM \"items\" WHERE \"id\" IN (SELECT \"items\".\"id\" FROM \"items\" LIMIT -1 OFFSET ?)")
        #expect(driver.calls.first?.bindings == [.int(3)])
    }

    @Test("delete with only an orderBy also uses the id subquery")
    func deleteWithOrderOnly() async throws {
        let (db, driver) = makeDB(.sqlite, counts: [5])
        _ = try await db.table("items").orderBy("id", .desc).delete()
        #expect(driver.calls.first?.sql == "DELETE FROM \"items\" WHERE \"id\" IN (SELECT \"items\".\"id\" FROM \"items\" ORDER BY \"id\" DESC)")
    }

    @Test("delete with a join selects the ids through the join")
    func deleteWithJoin() async throws {
        let (db, driver) = makeDB(.postgres, counts: [1])
        _ = try await db.table("items").join("owners", "owners.id", "=", "items.owner_id").where("owners.banned", true).delete()
        #expect(driver.calls == [RecordedCall(
            kind: "execute",
            sql: "DELETE FROM \"items\" WHERE \"id\" IN (SELECT \"items\".\"id\" FROM \"items\" INNER JOIN \"owners\" ON \"owners\".\"id\" = \"items\".\"owner_id\" WHERE \"owners\".\"banned\" = $1)",
            bindings: [.bool(true)]
        )])
    }

    @Test("update with limit puts the set bindings before the subquery bindings")
    func updateWithLimit() async throws {
        for dialect in [SQLDialect.postgres, .sqlite] {
            let (db, driver) = makeDB(dialect, counts: [1])
            let changed = try await db.table("items").where("flag", 1).orderBy("id", .asc).limit(1).update(["name": "x"])
            #expect(changed == 1)
            let marks = dialect == .postgres ? ("$1", "$2", "$3") : ("?", "?", "?")
            #expect(driver.calls == [RecordedCall(
                kind: "execute",
                sql: "UPDATE \"items\" SET \"name\" = \(marks.0) WHERE \"id\" IN (SELECT \"items\".\"id\" FROM \"items\" WHERE \"flag\" = \(marks.1) ORDER BY \"id\" ASC LIMIT \(marks.2))",
                bindings: [.string("x"), .int(1), .int(1)]
            )])
        }
    }

    @Test("increment and decrement with limit use the subquery")
    func adjustWithLimit() async throws {
        let (db, driver) = makeDB(.postgres, counts: [1, 1])
        _ = try await db.table("posts").orderBy("id", .asc).limit(2).increment("views", by: 3)
        _ = try await db.table("posts").where("a", 1).limit(1).decrement("stock", by: 1)
        #expect(driver.calls[0] == RecordedCall(
            kind: "execute",
            sql: "UPDATE \"posts\" SET \"views\" = \"views\" + $1 WHERE \"id\" IN (SELECT \"posts\".\"id\" FROM \"posts\" ORDER BY \"id\" ASC LIMIT $2)",
            bindings: [.int(3), .int(2)]
        ))
        #expect(driver.calls[1] == RecordedCall(
            kind: "execute",
            sql: "UPDATE \"posts\" SET \"stock\" = \"stock\" - $1 WHERE \"id\" IN (SELECT \"posts\".\"id\" FROM \"posts\" WHERE \"a\" = $2 LIMIT $3)",
            bindings: [.int(1), .int(1), .int(1)]
        ))
    }

    @Test("without these clauses the SQL does not change")
    func plainWritesKeepTheirSQL() async throws {
        let (db, driver) = makeDB(.sqlite, counts: [1, 1, 1])
        _ = try await db.table("items").where("id", 1).delete()
        _ = try await db.table("items").where("id", 1).update(["a": 1])
        _ = try await db.table("items").where("id", 1).increment("a", by: 1)
        #expect(driver.calls.map(\.sql) == [
            "DELETE FROM \"items\" WHERE \"id\" = ?",
            "UPDATE \"items\" SET \"a\" = ? WHERE \"id\" = ?",
            "UPDATE \"items\" SET \"a\" = \"a\" + ? WHERE \"id\" = ?",
        ])
    }
}
