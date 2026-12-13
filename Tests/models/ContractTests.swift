// Contract tests for models. The tests use a recording fake driver with scripted rows and counts.

import Foundation
import Testing
import LaraswiftClock
import LaraswiftDatabase
import LaraswiftHttp
import LaraswiftQuery
import LaraswiftSql
@testable import LaraswiftModels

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

let fixedNow = Date(timeIntervalSince1970: 1_700_000_000)

func makeDB(_ dialect: SQLDialect = .postgres, rows: [[SQLRow]] = [], counts: [Int] = []) -> (db: Database, driver: RecordingDriver) {
    let driver = RecordingDriver(dialect, rows: rows, counts: counts)
    return (Database(driver: driver, clock: TestClock(fixedNow)), driver)
}

func row(_ pairs: KeyValuePairs<String, SQLValue>) -> SQLRow {
    SQLRow(columns: pairs.map { $0.key }, values: pairs.map { $0.value })
}

// MARK: Models

struct User: Model, Equatable {
    var id: Int?
    var name: String
}

struct Post: Model, Equatable {
    var id: Int?
    var userId: Int?
    var title: String
}

struct Stamped: Timestamped, Equatable {
    var id: Int?
    var title: String
    var createdAt: Date?
    var updatedAt: Date?
}

struct BlogPost: Model { var id: Int? }
struct Category: Model { var id: Int? }
struct Box: Model { var id: Int? }
struct Person: Model { var id: Int? }
struct Day: Model { var id: Int? }
struct Address: Model { var id: Int? }
struct HTTPLog: Model { var id: Int? }
struct Invoice2024Item: Model { var id: Int? }
struct Legacy: Model {
    var id: Int?
    static var table: String { "legacy_things" }
}

func userRow(_ id: Int, _ name: String) -> SQLRow {
    row(["id": .int(id), "name": .string(name)])
}

func postRow(_ id: Int, userId: Int?, _ title: String) -> SQLRow {
    row(["id": .int(id), "user_id": userId.map { SQLValue.int($0) } ?? .null, "title": .string(title)])
}

// MARK: Tests

@Suite("models.table")
struct TableContract {
    @Test("returns the plural snake_case of the type name: User → users, BlogPost → blog_posts, Category → categories, Box → boxes")
    func returnsThePluralSnakeCaseOfTheTypeName() async throws {
        #expect(User.table == "users")
        #expect(BlogPost.table == "blog_posts")
        #expect(Category.table == "categories")
        #expect(Box.table == "boxes")
        #expect(Person.table == "people")
        #expect(Day.table == "days")
        #expect(Address.table == "addresses")
        #expect(HTTPLog.table == "http_logs")
        #expect(Invoice2024Item.table == "invoice2024_items")
    }

    @Test("a model can declare its own static table")
    func aModelCanDeclareItsOwnStaticTable() async throws {
        #expect(Legacy.table == "legacy_things")
        let (db, _) = makeDB()
        #expect(Legacy.query(db).toSQL().sql == "SELECT * FROM \"legacy_things\"")
    }
}

@Suite("models.modelQuery")
struct ModelQueryContract {
    @Test("returns db.table(table)")
    func returnsDbTableTable() async throws {
        let (db, driver) = makeDB(.sqlite)
        #expect(User.query(db).toSQL() == db.table("users").toSQL())
        #expect(User.query(db).where("name", "Ann").toSQL().sql == "SELECT * FROM \"users\" WHERE \"name\" = ?")
        #expect(driver.calls.isEmpty)
    }
}

@Suite("models.all")
struct AllContract {
    @Test("returns the rows in id order")
    func returnsTheRowsInIdOrder() async throws {
        let (db, driver) = makeDB(.postgres, rows: [[userRow(1, "Ann"), userRow(2, "Bob")]])
        let users = try await User.all(db)
        #expect(users == [User(id: 1, name: "Ann"), User(id: 2, name: "Bob")])
        #expect(driver.calls == [RecordedCall(kind: "query", sql: "SELECT * FROM \"users\" ORDER BY \"id\" ASC", bindings: [])])
    }

    @Test("returns an empty list for an empty table")
    func returnsAnEmptyListForAnEmptyTable() async throws {
        let (db, _) = makeDB(.sqlite, rows: [[]])
        #expect(try await User.all(db).isEmpty)
    }
}

@Suite("models.find")
struct FindContract {
    @Test("finds a model by id")
    func findsAModelById() async throws {
        for dialect in [SQLDialect.postgres, .sqlite] {
            let (db, driver) = makeDB(dialect, rows: [[userRow(7, "Gus")]])
            #expect(try await User.find(db, 7) == User(id: 7, name: "Gus"))
            let (first, second) = dialect == .postgres ? ("$1", "$2") : ("?", "?")
            #expect(driver.calls == [RecordedCall(kind: "query", sql: "SELECT * FROM \"users\" WHERE \"id\" = \(first) LIMIT \(second)", bindings: [.int(7), .int(1)])])
        }
    }

    @Test("returns nil for an unknown id")
    func returnsNilForAnUnknownId() async throws {
        let (db, _) = makeDB(.sqlite, rows: [[]])
        #expect(try await User.find(db, 99) == nil)
    }
}

@Suite("models.findOrFail")
struct FindOrFailContract {
    @Test("returns the model when it exists")
    func returnsTheModel() async throws {
        let (db, _) = makeDB(.sqlite, rows: [[userRow(7, "Gus")]])
        #expect(try await User.findOrFail(db, 7) == User(id: 7, name: "Gus"))
    }

    @Test("throws HTTPError 404 with \"No query results for model User 7.\" (the type name and the id) for an unknown id")
    func throwsHTTPError404() async throws {
        let (db, _) = makeDB(.sqlite, rows: [[]])
        do {
            _ = try await User.findOrFail(db, 7)
            Issue.record("findOrFail must throw.")
        } catch let error as HTTPError {
            #expect(error.status == .notFound)
            #expect(error.message == "No query results for model User 7.")
        }
    }
}

@Suite("models.create")
struct CreateContract {
    @Test("works as save on a copy and returns the copy")
    func worksAsSaveOnACopyAndReturnsTheCopy() async throws {
        let (db, driver) = makeDB(.postgres, rows: [[row(["id": .int(5)])]])
        let original = User(id: nil, name: "Ann")
        let created = try await User.create(db, original)
        #expect(created == User(id: 5, name: "Ann"))
        #expect(original.id == nil)
        #expect(driver.calls == [RecordedCall(kind: "query", sql: "INSERT INTO \"users\" (\"name\") VALUES ($1) RETURNING \"id\"", bindings: [.string("Ann")])])
    }
}

@Suite("models.save")
struct SaveContract {
    @Test("inserts every column except id when id is nil, and sets id from RETURNING \"id\"")
    func insertsEveryColumnExceptId() async throws {
        for dialect in [SQLDialect.postgres, .sqlite] {
            let (db, driver) = makeDB(dialect, rows: [[row(["id": .int(11)])]])
            var post = Post(id: nil, userId: 3, title: "Hi")
            try await post.save(db)
            #expect(post.id == 11)
            let (first, second) = dialect == .postgres ? ("$1", "$2") : ("?", "?")
            #expect(driver.calls == [RecordedCall(
                kind: "query",
                sql: "INSERT INTO \"posts\" (\"title\", \"user_id\") VALUES (\(first), \(second)) RETURNING \"id\"",
                bindings: [.string("Hi"), .int(3)]
            )])
        }
    }

    @Test("a nil column inserts NULL")
    func aNilColumnInsertsNull() async throws {
        let (db, driver) = makeDB(.sqlite, rows: [[row(["id": .int(1)])]])
        var post = Post(id: nil, userId: nil, title: "Hi")
        try await post.save(db)
        #expect(driver.calls.first?.bindings == [.string("Hi"), .null])
    }

    @Test("updates every column except id by id when id is set")
    func updatesEveryColumnExceptIdById() async throws {
        for dialect in [SQLDialect.postgres, .sqlite] {
            let (db, driver) = makeDB(dialect, counts: [1])
            var post = Post(id: 7, userId: 2, title: "New")
            try await post.save(db)
            #expect(post.id == 7)
            let marks = dialect == .postgres ? ("$1", "$2", "$3") : ("?", "?", "?")
            #expect(driver.calls == [RecordedCall(
                kind: "execute",
                sql: "UPDATE \"posts\" SET \"title\" = \(marks.0), \"user_id\" = \(marks.1) WHERE \"id\" = \(marks.2)",
                bindings: [.string("New"), .int(2), .int(7)]
            )])
        }
    }

    @Test("for a Timestamped model sets updatedAt to db.clock.now(), and createdAt too on insert when it is nil")
    func timestampsAreSet() async throws {
        let (db, driver) = makeDB(.postgres, rows: [[row(["id": .int(1)])]], counts: [1])
        var item = Stamped(id: nil, title: "A", createdAt: nil, updatedAt: nil)
        try await item.save(db)
        #expect(item.createdAt == fixedNow)
        #expect(item.updatedAt == fixedNow)
        #expect(driver.calls[0].sql == "INSERT INTO \"stampeds\" (\"created_at\", \"title\", \"updated_at\") VALUES ($1, $2, $3) RETURNING \"id\"")
        #expect(driver.calls[0].bindings == [.date(fixedNow), .string("A"), .date(fixedNow)])

        // An insert keeps a createdAt that is set. An update keeps createdAt and moves updatedAt.
        let early = Date(timeIntervalSince1970: 1_000)
        var kept = Stamped(id: nil, title: "B", createdAt: early, updatedAt: early)
        let (db2, _) = makeDB(.postgres, rows: [[row(["id": .int(2)])]])
        try await kept.save(db2)
        #expect(kept.createdAt == early)
        #expect(kept.updatedAt == fixedNow)

        var existing = Stamped(id: 2, title: "C", createdAt: early, updatedAt: early)
        let (db3, driver3) = makeDB(.postgres, counts: [1])
        try await existing.save(db3)
        #expect(existing.createdAt == early)
        #expect(existing.updatedAt == fixedNow)
        #expect(driver3.calls[0].sql == "UPDATE \"stampeds\" SET \"created_at\" = $1, \"title\" = $2, \"updated_at\" = $3 WHERE \"id\" = $4")
        #expect(driver3.calls[0].bindings == [.date(early), .string("C"), .date(fixedNow), .int(2)])
    }

    @Test("a model that is not Timestamped keeps its columns")
    func nonTimestampedHasNoDates() async throws {
        let (db, driver) = makeDB(.sqlite, rows: [[row(["id": .int(1)])]])
        var user = User(id: nil, name: "A")
        try await user.save(db)
        #expect(driver.calls[0].sql == "INSERT INTO \"users\" (\"name\") VALUES (?) RETURNING \"id\"")
    }

    @Test("throws DatabaseError (kind query, \"No row with id 7 in users.\") when an update changes no row")
    func throwsWhenAnUpdateChangesNoRow() async throws {
        let (db, _) = makeDB(.sqlite, counts: [0])
        var user = User(id: 7, name: "Ann")
        do {
            try await user.save(db)
            Issue.record("save must throw.")
        } catch let error as DatabaseError {
            #expect(error == DatabaseError(kind: .query, message: "No row with id 7 in users."))
        }
    }
}

@Suite("models.modelDelete")
struct ModelDeleteContract {
    @Test("deletes the row with this id")
    func deletesTheRowWithThisId() async throws {
        let (db, driver) = makeDB(.postgres, counts: [1])
        try await User(id: 4, name: "Ann").delete(db)
        #expect(driver.calls == [RecordedCall(kind: "execute", sql: "DELETE FROM \"users\" WHERE \"id\" = $1", bindings: [.int(4)])])
    }

    @Test("does nothing when id is nil")
    func doesNothingWhenIdIsNil() async throws {
        let (db, driver) = makeDB(.sqlite)
        try await User(id: nil, name: "Ann").delete(db)
        #expect(driver.calls.isEmpty)
    }
}

@Suite("models.hasMany")
struct HasManyContract {
    @Test("returns the C rows whose foreignKey equals id, in id order")
    func returnsTheChildRows() async throws {
        for dialect in [SQLDialect.postgres, .sqlite] {
            let (db, driver) = makeDB(dialect, rows: [[postRow(1, userId: 5, "A"), postRow(2, userId: 5, "B")]])
            let posts = try await User(id: 5, name: "Ann").hasMany(Post.self, foreignKey: "user_id", db)
            #expect(posts == [Post(id: 1, userId: 5, title: "A"), Post(id: 2, userId: 5, title: "B")])
            let (first) = dialect == .postgres ? "$1" : "?"
            #expect(driver.calls == [RecordedCall(kind: "query", sql: "SELECT * FROM \"posts\" WHERE \"user_id\" = \(first) ORDER BY \"id\" ASC", bindings: [.int(5)])])
        }
    }

    @Test("returns an empty list when id is nil, without a query")
    func returnsAnEmptyListWhenIdIsNil() async throws {
        let (db, driver) = makeDB(.sqlite)
        let posts = try await User(id: nil, name: "Ann").hasMany(Post.self, foreignKey: "user_id", db)
        #expect(posts.isEmpty)
        #expect(driver.calls.isEmpty)
    }
}

@Suite("models.belongsTo")
struct BelongsToContract {
    @Test("reads the foreignKey column of this model and finds the P with that id")
    func readsTheForeignKeyAndFindsTheParent() async throws {
        let (db, driver) = makeDB(.postgres, rows: [[userRow(5, "Ann")]])
        let user = try await Post(id: 1, userId: 5, title: "A").belongsTo(User.self, foreignKey: "user_id", db)
        #expect(user == User(id: 5, name: "Ann"))
        #expect(driver.calls == [RecordedCall(kind: "query", sql: "SELECT * FROM \"users\" WHERE \"id\" = $1 LIMIT $2", bindings: [.int(5), .int(1)])])
    }

    @Test("returns nil without a query when the foreign key is null")
    func returnsNilWithoutAQueryWhenTheForeignKeyIsNull() async throws {
        let (db, driver) = makeDB(.sqlite)
        let user = try await Post(id: 1, userId: nil, title: "A").belongsTo(User.self, foreignKey: "user_id", db)
        #expect(user == nil)
        #expect(driver.calls.isEmpty)
    }

    @Test("returns nil when the parent row does not exist")
    func returnsNilForAMissingParent() async throws {
        let (db, driver) = makeDB(.sqlite, rows: [[]])
        let user = try await Post(id: 1, userId: 9, title: "A").belongsTo(User.self, foreignKey: "user_id", db)
        #expect(user == nil)
        #expect(driver.calls.count == 1)
    }
}

@Suite("models.loadHasMany")
struct LoadHasManyContract {
    @Test("runs one query with whereIn on the parent ids")
    func runsOneQueryWithWhereIn() async throws {
        for dialect in [SQLDialect.postgres, .sqlite] {
            let (db, driver) = makeDB(dialect, rows: [[
                postRow(1, userId: 2, "A"), postRow(2, userId: 1, "B"), postRow(3, userId: 2, "C"),
            ]])
            let parents = [User(id: 1, name: "Ann"), User(id: 2, name: "Bob"), User(id: 1, name: "Ann again")]
            let grouped = try await User.loadHasMany(Post.self, foreignKey: "user_id", for: parents, db)
            #expect(driver.calls.count == 1)
            let marks = dialect == .postgres ? "$1, $2" : "?, ?"
            #expect(driver.calls[0] == RecordedCall(
                kind: "query",
                sql: "SELECT * FROM \"posts\" WHERE \"user_id\" IN (\(marks)) ORDER BY \"id\" ASC",
                bindings: [.int(1), .int(2)]
            ))
            #expect(grouped[1] == [Post(id: 2, userId: 1, title: "B")])
            #expect(grouped[2] == [Post(id: 1, userId: 2, title: "A"), Post(id: 3, userId: 2, title: "C")])
        }
    }

    @Test("returns an entry for every parent id; it is empty when the parent has no child")
    func returnsAnEntryForEveryParentId() async throws {
        let (db, _) = makeDB(.sqlite, rows: [[postRow(1, userId: 1, "A")]])
        let grouped = try await User.loadHasMany(Post.self, foreignKey: "user_id", for: [User(id: 1, name: "A"), User(id: 2, name: "B"), User(id: nil, name: "New")], db)
        #expect(Set(grouped.keys) == [1, 2])
        #expect(grouped[2] == [])
    }

    @Test("runs no query for an empty list")
    func runsNoQueryForAnEmptyList() async throws {
        let (db, driver) = makeDB(.sqlite)
        #expect(try await User.loadHasMany(Post.self, foreignKey: "user_id", for: [], db).isEmpty)
        #expect(try await User.loadHasMany(Post.self, foreignKey: "user_id", for: [User(id: nil, name: "New")], db).isEmpty)
        #expect(driver.calls.isEmpty)
    }
}

@Suite("models.loadBelongsTo")
struct LoadBelongsToContract {
    @Test("runs one query with whereIn on the distinct foreign keys and returns the parents by id")
    func runsOneQueryWithWhereInOnTheDistinctKeys() async throws {
        for dialect in [SQLDialect.postgres, .sqlite] {
            let (db, driver) = makeDB(dialect, rows: [[userRow(2, "Bob"), userRow(1, "Ann")]])
            let posts = [
                Post(id: 1, userId: 2, title: "A"), Post(id: 2, userId: 1, title: "B"),
                Post(id: 3, userId: 2, title: "C"), Post(id: 4, userId: nil, title: "D"),
            ]
            let parents = try await Post.loadBelongsTo(User.self, foreignKey: "user_id", for: posts, db)
            #expect(driver.calls.count == 1)
            let marks = dialect == .postgres ? "$1, $2" : "?, ?"
            #expect(driver.calls[0] == RecordedCall(
                kind: "query",
                sql: "SELECT * FROM \"users\" WHERE \"id\" IN (\(marks))",
                bindings: [.int(2), .int(1)]
            ))
            #expect(parents == [1: User(id: 1, name: "Ann"), 2: User(id: 2, name: "Bob")])
        }
    }

    @Test("runs no query when no child has a foreign key")
    func runsNoQueryWhenNoChildHasAForeignKey() async throws {
        let (db, driver) = makeDB(.sqlite)
        let none = try await Post.loadBelongsTo(User.self, foreignKey: "user_id", for: [Post(id: 1, userId: nil, title: "A")], db)
        #expect(none.isEmpty)
        #expect(try await Post.loadBelongsTo(User.self, foreignKey: "user_id", for: [], db).isEmpty)
        #expect(driver.calls.isEmpty)
    }
}

@Suite("models invariants")
struct Invariants {
    @Test("Relations are never loaded by a hidden query: only hasMany, belongsTo, loadHasMany and loadBelongsTo run relation queries.")
    func relationsAreNeverLoadedByAHiddenQuery() async throws {
        // Each plain operation runs exactly its own statement and no query on another table.
        let (db, driver) = makeDB(.postgres, rows: [
            [postRow(1, userId: 5, "A")], [postRow(1, userId: 5, "A")], [row(["id": .int(2)])], [],
        ], counts: [1, 1])
        _ = try await Post.find(db, 1)
        _ = try await Post.all(db)
        var post = Post(id: nil, userId: 5, title: "New")
        try await post.save(db)
        post.title = "Changed"
        try await post.save(db)
        try await post.delete(db)
        #expect(driver.calls.count == 5)
        #expect(driver.calls.allSatisfy { $0.sql.contains("\"posts\"") && !$0.sql.contains("\"users\"") })
    }
}
