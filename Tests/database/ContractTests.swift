// Contract tests for database. A recording fake driver stands in for a real database.

import Foundation
import HTTPTypes
import LaraswiftClock
import LaraswiftHttp
import LaraswiftSql
import Testing
@testable import LaraswiftDatabase

// MARK: - Recording fake driver

private enum Event: Equatable, Sendable {
    case sql(connection: Int, sql: String, bindings: [SQLValue])
    case note(String)
}

private final class Recorder: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [Event] = []
    private var leaseCount = 0
    private var active = 0

    var events: [Event] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    var leases: Int {
        lock.lock()
        defer { lock.unlock() }
        return leaseCount
    }

    var activeLeases: Int {
        lock.lock()
        defer { lock.unlock() }
        return active
    }

    func add(_ event: Event) {
        lock.lock()
        defer { lock.unlock() }
        recorded.append(event)
    }

    func lease() -> Int {
        lock.lock()
        defer { lock.unlock() }
        leaseCount += 1
        active += 1
        return leaseCount
    }

    func release() {
        lock.lock()
        defer { lock.unlock() }
        active -= 1
    }

    /// The SQL texts that one connection ran, in order.
    func sqls(on connection: Int) -> [String] {
        events.compactMap {
            if case .sql(let id, let sql, _) = $0, id == connection { return sql }
            return nil
        }
    }

    var allSQL: [String] {
        events.compactMap {
            if case .sql(_, let sql, _) = $0 { return sql }
            return nil
        }
    }
}

private final class FakeConnection: DatabaseConnection {
    let id: Int
    let driver: FakeDriver

    init(id: Int, driver: FakeDriver) {
        self.id = id
        self.driver = driver
    }

    func query(_ sql: String, _ bindings: [SQLValue]) async throws -> [SQLRow] {
        if driver.throwsWhenCancelled, Task.isCancelled { throw CancellationError() }
        driver.recorder.add(.sql(connection: id, sql: sql, bindings: bindings))
        return try driver.onQuery(sql, bindings)
    }

    func execute(_ sql: String, _ bindings: [SQLValue]) async throws -> Int {
        if driver.throwsWhenCancelled, Task.isCancelled { throw CancellationError() }
        // A statement that is in flight: it has started and it is not recorded yet.
        await driver.beforeExecute(sql)
        driver.recorder.add(.sql(connection: id, sql: sql, bindings: bindings))
        return try driver.onExecute(sql, bindings)
    }
}

private final class FakeDriver: DatabaseDriver, @unchecked Sendable {
    let dialect: SQLDialect
    let recorder = Recorder()
    /// Like SQLiteNIO: a statement in a cancelled task throws CancellationError and does not run.
    var throwsWhenCancelled = false
    var onQuery: @Sendable (String, [SQLValue]) throws -> [SQLRow] = { _, _ in [] }
    var onExecute: @Sendable (String, [SQLValue]) throws -> Int = { _, _ in 0 }
    var beforeExecute: @Sendable (String) async -> Void = { _ in }

    init(dialect: SQLDialect = .sqlite) {
        self.dialect = dialect
    }

    func withConnection<T: Sendable>(_ body: @Sendable (any DatabaseConnection) async throws -> T) async throws -> T {
        let id = recorder.lease()
        defer { recorder.release() }
        return try await body(FakeConnection(id: id, driver: self))
    }

    func run() async throws {}
}

private let fixedNow = Date(timeIntervalSince1970: 1_797_156_000)

private func makeDatabase(_ driver: FakeDriver) -> Database {
    Database(driver: driver, clock: TestClock(fixedNow))
}

private struct Boom: Error, Equatable {}

private struct User: Decodable, Equatable {
    var id: Int
    var userName: String
}

private func userRow(_ id: Int, _ name: String) -> SQLRow {
    SQLRow(columns: ["id", "user_name"], values: [.int(id), .string(name)])
}

/// Lets a number of tasks wait for each other, to prove that they run at the same time.
private actor Gate {
    private let size: Int
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(size: Int) {
        self.size = size
    }

    func arrive() async {
        if waiting.count + 1 >= size {
            let all = waiting
            waiting = []
            for continuation in all { continuation.resume() }
            return
        }
        await withCheckedContinuation { waiting.append($0) }
    }
}

// MARK: - Tests

@Suite("database.makeDatabase")
struct MakeDatabaseContract {
    @Test("does not connect; the driver connects on first use")
    func doesNotConnectTheDriverConnectsOnFirstUse() async throws {
        let driver = FakeDriver()
        let database = makeDatabase(driver)
        #expect(driver.recorder.leases == 0)
        #expect(driver.recorder.events.isEmpty)
        _ = try await database.rows("select 1", [])
        #expect(driver.recorder.leases == 1)
    }
}

@Suite("database.dialect")
struct DialectContract {
    @Test("returns driver.dialect")
    func returnsDriverDialect() async throws {
        #expect(makeDatabase(FakeDriver(dialect: .sqlite)).dialect == .sqlite)
        #expect(makeDatabase(FakeDriver(dialect: .postgres)).dialect == .postgres)
    }
}

@Suite("database.clock")
struct ClockContract {
    @Test("returns the clock given to init (models use it for created_at and updated_at)")
    func returnsTheClockGivenToInitModelsUseItForCreatedAtAndUpdatedA() async throws {
        let clock = TestClock(fixedNow)
        let database = Database(driver: FakeDriver(), clock: clock)
        #expect(database.clock.now() == fixedNow)
        clock.advance(by: 60)
        #expect(database.clock.now() == fixedNow.addingTimeInterval(60))
    }
}

@Suite("database.select")
struct SelectContract {
    @Test("compiles the SQL with the dialect and decodes each row with SQLRow.decode")
    func compilesTheSqlWithTheDialectAndDecodesEachRowWithSqlrowDecod() async throws {
        let postgres = FakeDriver(dialect: .postgres)
        postgres.onQuery = { _, _ in [userRow(1, "ann"), userRow(2, "bob")] }
        let users = try await makeDatabase(postgres).select(
            User.self, "select * from users where id > ? and name <> ?", [0, "x"])
        #expect(users == [User(id: 1, userName: "ann"), User(id: 2, userName: "bob")])
        #expect(postgres.recorder.events == [
            .sql(connection: 1, sql: "select * from users where id > $1 and name <> $2", bindings: [.int(0), .string("x")])
        ])

        let sqlite = FakeDriver(dialect: .sqlite)
        let when = Date(timeIntervalSince1970: 1_797_156_000)
        _ = try await makeDatabase(sqlite).select(User.self, "select * from users where at = ? and ok = ?", [when, true])
        #expect(sqlite.recorder.events == [
            .sql(
                connection: 1, sql: "select * from users where at = ? and ok = ?",
                bindings: [.string("2026-12-13T10:00:00.000000Z"), .int(1)])
        ])
    }

    @Test("throws SQLError.bindingCount before it calls the driver when the number of ? and bindings differ")
    func throwsSqlerrorBindingcountBeforeItCallsTheDriverWhenTheNumbe() async throws {
        let driver = FakeDriver()
        let database = makeDatabase(driver)
        await #expect(throws: SQLError.bindingCount(expected: 2, actual: 1)) {
            _ = try await database.select(User.self, "select * from users where a = ? and b = ?", [1])
        }
        await #expect(throws: SQLError.bindingCount(expected: 0, actual: 1)) {
            _ = try await database.rows("select 1", [1])
        }
        await #expect(throws: SQLError.bindingCount(expected: 1, actual: 0)) {
            _ = try await database.execute("delete from t where a = ?", [])
        }
        #expect(driver.recorder.leases == 0)
        #expect(driver.recorder.events.isEmpty)
    }

    @Test("throws the DatabaseError of the driver unchanged")
    func throwsTheDatabaseerrorOfTheDriverUnchanged() async throws {
        let failure = DatabaseError(kind: .constraint, message: "UNIQUE failed", sql: "insert into users")
        let driver = FakeDriver()
        driver.onQuery = { _, _ in throw failure }
        driver.onExecute = { _, _ in throw failure }
        let database = makeDatabase(driver)
        await #expect(throws: failure) { _ = try await database.select(User.self, "select 1", []) }
        await #expect(throws: failure) { _ = try await database.execute("insert into users", []) }
    }

    @Test("a row that does not decode throws SQLError.decoding")
    func decodeFailureIsASQLError() async throws {
        let driver = FakeDriver()
        driver.onQuery = { _, _ in [SQLRow(columns: ["id"], values: [.string("x")])] }
        await #expect(throws: SQLError.self) { _ = try await makeDatabase(driver).select(User.self, "select 1", []) }
    }
}

@Suite("database.selectOne")
struct SelectOneContract {
    @Test("returns nil when there is no row")
    func returnsNilWhenThereIsNoRow() async throws {
        let driver = FakeDriver()
        let user = try await makeDatabase(driver).selectOne(User.self, "select * from users where id = ?", [9])
        #expect(user == nil)
    }

    @Test("decodes only the first row when there are more")
    func decodesOnlyTheFirstRowWhenThereAreMore() async throws {
        let driver = FakeDriver()
        // The second row cannot decode: selectOne must not touch it.
        driver.onQuery = { _, _ in [userRow(1, "ann"), SQLRow(columns: ["id"], values: [.string("bad")])] }
        let user = try await makeDatabase(driver).selectOne(User.self, "select * from users", [])
        #expect(user == User(id: 1, userName: "ann"))
    }
}

@Suite("database.rows")
struct RowsContract {
    @Test("returns the rows in result order")
    func returnsTheRowsInResultOrder() async throws {
        let driver = FakeDriver()
        let expected = [userRow(3, "c"), userRow(1, "a"), userRow(2, "b")]
        driver.onQuery = { _, _ in expected }
        let rows = try await makeDatabase(driver).rows("select * from users", [])
        #expect(rows == expected)
    }
}

@Suite("database.scalar")
struct ScalarContract {
    @Test("returns nil when there is no row")
    func returnsNilWhenThereIsNoRow() async throws {
        let driver = FakeDriver()
        #expect(try await makeDatabase(driver).scalar("select count(*) from t where 1 = 0", []) == nil)
    }

    @Test("returns the first column of the first row")
    func returnsTheFirstColumnOfTheFirstRow() async throws {
        let driver = FakeDriver()
        driver.onQuery = { _, _ in
            [SQLRow(columns: ["total", "other"], values: [.int(42), .int(7)]), SQLRow(columns: ["total"], values: [.int(1)])]
        }
        #expect(try await makeDatabase(driver).scalar("select count(*), 7 from t", []) == .int(42))
    }
}

@Suite("database.execute")
struct ExecuteContract {
    @Test("returns the affected row count of an INSERT, UPDATE or DELETE")
    func returnsTheAffectedRowCountOfAnInsertUpdateOrDelete() async throws {
        let driver = FakeDriver()
        driver.onExecute = { sql, _ in sql.hasPrefix("insert") ? 1 : 5 }
        let database = makeDatabase(driver)
        #expect(try await database.execute("insert into t values (?)", [1]) == 1)
        #expect(try await database.execute("update t set a = ?", [2]) == 5)
        #expect(try await database.execute("delete from t", []) == 5)
    }

    @Test("returns 0 for a DDL statement")
    func returns0ForADdlStatement() async throws {
        let driver = FakeDriver()
        #expect(try await makeDatabase(driver).execute("create table t (id integer)", []) == 0)
    }
}

@Suite("database.transaction")
struct TransactionContract {
    @Test("runs dialect.beginTransaction, the body and COMMIT on one connection, and returns the value of the body")
    func runsDialectBegintransactionTheBodyAndCommitOnOneConnectionAn() async throws {
        for dialect in [SQLDialect.sqlite, SQLDialect.postgres] {
            let driver = FakeDriver(dialect: dialect)
            let database = makeDatabase(driver)
            let value = try await database.transaction { tx in
                _ = try await tx.execute("insert into t values (1)", [])
                _ = try await tx.rows("select * from t", [])
                return "done"
            }
            #expect(value == "done")
            #expect(driver.recorder.leases == 1)
            #expect(driver.recorder.sqls(on: 1) == [dialect.beginTransaction, "insert into t values (1)", "select * from t", "COMMIT"])
        }
    }

    @Test("runs ROLLBACK and rethrows the error when the body throws")
    func runsRollbackAndRethrowsTheErrorWhenTheBodyThrows() async throws {
        let driver = FakeDriver()
        let database = makeDatabase(driver)
        await #expect(throws: Boom()) {
            try await database.transaction { tx -> Int in
                _ = try await tx.execute("insert into t values (1)", [])
                throw Boom()
            }
        }
        #expect(driver.recorder.sqls(on: 1) == ["BEGIN IMMEDIATE", "insert into t values (1)", "ROLLBACK"])
        #expect(!database.inTransaction)
    }

    @Test("a failing ROLLBACK does not hide the error of the body")
    func aFailingRollbackDoesNotHideTheBodyError() async throws {
        let driver = FakeDriver()
        driver.onExecute = { sql, _ in
            if sql == "ROLLBACK" { throw DatabaseError(kind: .connection, message: "gone") }
            return 0
        }
        await #expect(throws: Boom()) {
            try await makeDatabase(driver).transaction { _ -> Int in throw Boom() }
        }
    }

    @Test("a nested call runs SAVEPOINT sp1 and RELEASE SAVEPOINT sp1 (a new N for each savepoint of the transaction: sp1, sp2, sp3), and ROLLBACK TO SAVEPOINT when its body throws; the outer transaction continues")
    func aNestedCallRunsSavepointSp1AndReleaseSavepointSp1Sp2ForTheNe() async throws {
        let driver = FakeDriver()
        let database = makeDatabase(driver)
        try await database.transaction { tx in
            _ = try await tx.execute("a", [])
            try await tx.transaction { level1 in
                _ = try await level1.execute("b", [])
                try await level1.transaction { level2 in
                    _ = try await level2.execute("c", [])
                }
            }
            // The next nested call gets a new number (sp3) and fails.
            await #expect(throws: Boom()) {
                try await tx.transaction { inner -> Int in
                    _ = try await inner.execute("d", [])
                    throw Boom()
                }
            }
            _ = try await tx.execute("e", [])
        }
        #expect(driver.recorder.leases == 1)
        #expect(driver.recorder.sqls(on: 1) == [
            "BEGIN IMMEDIATE", "a",
            "SAVEPOINT sp1", "b", "SAVEPOINT sp2", "c", "RELEASE SAVEPOINT sp2", "RELEASE SAVEPOINT sp1",
            "SAVEPOINT sp3", "d", "ROLLBACK TO SAVEPOINT sp3",
            "e", "COMMIT",
        ])
    }

    @Test("the outer transaction can roll back after a nested call released its savepoint")
    func outerRollbackAfterNestedRelease() async throws {
        let driver = FakeDriver()
        await #expect(throws: Boom()) {
            try await makeDatabase(driver).transaction { tx -> Int in
                _ = try await tx.transaction { _ in 1 }
                throw Boom()
            }
        }
        #expect(driver.recorder.sqls(on: 1) == [
            "BEGIN IMMEDIATE", "SAVEPOINT sp1", "RELEASE SAVEPOINT sp1", "ROLLBACK",
        ])
    }

    @Test("a failed COMMIT throws and closes the transaction")
    func aFailedCommitThrows() async throws {
        let driver = FakeDriver()
        let failure = DatabaseError(kind: .transaction, message: "busy")
        driver.onExecute = { sql, _ in
            if sql == "COMMIT" { throw failure }
            return 0
        }
        await #expect(throws: failure) { try await makeDatabase(driver).transaction { _ in 1 } }
        #expect(driver.recorder.sqls(on: 1) == ["BEGIN IMMEDIATE", "COMMIT", "ROLLBACK"])
    }

    @Test("inside the body, every Database over the same driver (also request.db) uses the transaction connection (task-local), so it sees the uncommitted rows and cannot wait for a second connection")
    func insideTheBodyEveryDatabaseOverTheSameDriverAlsoRequestDbUses() async throws {
        let driver = FakeDriver()
        let database = makeDatabase(driver)
        let other = Database(driver: driver, clock: TestClock(fixedNow))  // a second Database value, same driver
        var services = Services()
        services.set(other)
        let request = Request(method: .get, uri: "/", headers: [:], body: [], services: services)

        try await database.transaction { tx in
            _ = try await tx.execute("one", [])
            _ = try await other.execute("two", [])
            _ = try await request.db.rows("three", [])
            _ = try await other.scalar("four", [])
            // A child task inherits the scope.
            let value = try await Task { try await other.execute("five", []) }.value
            #expect(value == 0)
        }
        #expect(driver.recorder.leases == 1)
        #expect(driver.recorder.sqls(on: 1) == ["BEGIN IMMEDIATE", "one", "two", "three", "four", "five", "COMMIT"])

        // After the transaction, calls lease their own connection again.
        _ = try await other.execute("six", [])
        #expect(driver.recorder.leases == 2)
        #expect(driver.recorder.sqls(on: 2) == ["six"])
    }

    @Test("a task that the transaction did not start does not use its connection")
    func aDetachedTaskDoesNotUseItsConnection() async throws {
        let driver = FakeDriver()
        let database = makeDatabase(driver)
        try await database.transaction { tx in
            _ = try await Task.detached { try await database.execute("detached", []) }.value
        }
        #expect(driver.recorder.sqls(on: 1) == ["BEGIN IMMEDIATE", "COMMIT"])
        #expect(driver.recorder.sqls(on: 2) == ["detached"])
    }

    @Test("two transactions on different tasks do not share a scope")
    func twoTransactionsOnDifferentTasksDoNotShareAScope() async throws {
        let driver = FakeDriver()
        let database = makeDatabase(driver)
        let gate = Gate(size: 2)
        try await withThrowingTaskGroup(of: Void.self) { group in
            for name in ["x", "y"] {
                group.addTask {
                    try await database.transaction { tx in
                        _ = try await tx.execute("before \(name)", [])
                        // Both transactions are open at the same time here.
                        await gate.arrive()
                        #expect(tx.inTransaction)
                        _ = try await tx.execute("after \(name)", [])
                        await tx.afterCommit { driver.recorder.add(.note("commit \(name)")) }
                    }
                }
            }
            try await group.waitForAll()
        }
        #expect(driver.recorder.leases == 2)
        for connection in [1, 2] {
            let sqls = driver.recorder.sqls(on: connection)
            #expect(sqls.count == 4)
            #expect(sqls.first == "BEGIN IMMEDIATE")
            #expect(sqls.last == "COMMIT")
            // Both statements on this connection come from the same task.
            let name = String(sqls[1].dropFirst("before ".count))
            #expect(sqls[2] == "after \(name)")
        }
        let notes = driver.recorder.events.compactMap { event -> String? in
            if case .note(let text) = event { return text }
            return nil
        }
        #expect(Set(notes) == ["commit x", "commit y"])
    }
}

@Suite("database.afterCommit")
struct AfterCommitContract {
    @Test("inside a transaction, runs the callback after the outermost COMMIT, in registration order")
    func insideATransactionRunsTheCallbackAfterTheOutermostCommitInRe() async throws {
        let driver = FakeDriver()
        let database = makeDatabase(driver)
        let recorder = driver.recorder
        try await database.transaction { tx in
            await tx.afterCommit { recorder.add(.note("first")) }
            try await tx.transaction { inner in
                await inner.afterCommit { recorder.add(.note("second")) }
            }
            await tx.afterCommit { recorder.add(.note("third")) }
            #expect(recorder.events.allSatisfy { if case .note = $0 { return false } else { return true } })
        }
        #expect(recorder.events.last(where: { if case .sql = $0 { return true } else { return false } })
            == .sql(connection: 1, sql: "COMMIT", bindings: []))
        let notes = recorder.events.suffix(3)
        #expect(Array(notes) == [.note("first"), .note("second"), .note("third")])
        // A callback runs after the connection went back to the driver, so it can use the database.
        let again = driver.recorder.leases
        try await database.transaction { tx in
            await tx.afterCommit {
                recorder.add(.note("active \(recorder.activeLeases)"))
                _ = try? await database.execute("from callback", [])
            }
        }
        #expect(recorder.events.contains(.note("active 0")))
        #expect(recorder.sqls(on: again + 2) == ["from callback"])
    }

    @Test("drops the callback when the outermost transaction rolls back, or when the savepoint in which it was registered rolls back")
    func dropsTheCallbackWhenTheOutermostTransactionRollsBackOrWhenTh() async throws {
        let driver = FakeDriver()
        let database = makeDatabase(driver)
        let recorder = driver.recorder

        await #expect(throws: Boom()) {
            try await database.transaction { tx -> Int in
                await tx.afterCommit { recorder.add(.note("outer rolled back")) }
                throw Boom()
            }
        }

        try await database.transaction { tx in
            await tx.afterCommit { recorder.add(.note("kept before")) }
            await #expect(throws: Boom()) {
                try await tx.transaction { inner -> Int in
                    await inner.afterCommit { recorder.add(.note("dropped in savepoint")) }
                    try await inner.transaction { deeper in
                        await deeper.afterCommit { recorder.add(.note("dropped deeper")) }
                    }
                    throw Boom()
                }
            }
            await tx.afterCommit { recorder.add(.note("kept after")) }
        }
        let notes = recorder.events.compactMap { event -> String? in
            if case .note(let text) = event { return text }
            return nil
        }
        #expect(notes == ["kept before", "kept after"])
    }

    @Test("outside a transaction, runs the callback at once")
    func outsideATransactionRunsTheCallbackAtOnce() async throws {
        let driver = FakeDriver()
        let recorder = driver.recorder
        await makeDatabase(driver).afterCommit { recorder.add(.note("now")) }
        #expect(recorder.events == [.note("now")])
    }
}

@Suite("database.inTransaction")
struct InTransactionContract {
    @Test("is true only inside a transaction body")
    func isTrueOnlyInsideATransactionBody() async throws {
        let driver = FakeDriver()
        let database = makeDatabase(driver)
        #expect(!database.inTransaction)
        try await database.transaction { tx in
            #expect(tx.inTransaction)
            #expect(database.inTransaction)
            try await tx.transaction { inner in
                #expect(inner.inTransaction)
            }
            #expect(tx.inTransaction)
        }
        #expect(!database.inTransaction)
        await #expect(throws: Boom()) {
            try await database.transaction { _ -> Int in throw Boom() }
        }
        #expect(!database.inTransaction)
    }
}

@Suite("database.requestDB")
struct RequestDBContract {
    @Test("returns the Database from request.services")
    func returnsTheDatabaseFromRequestServices() async throws {
        let driver = FakeDriver(dialect: .postgres)
        driver.onQuery = { _, _ in [userRow(1, "ann")] }
        var services = Services()
        services.set(makeDatabase(driver))
        let request = Request(method: .get, uri: "/users", headers: [:], body: [], services: services)
        #expect(request.db.dialect == .postgres)
        let users = try await request.db.select(User.self, "select * from users where id = ?", [1])
        #expect(users == [User(id: 1, userName: "ann")])
        #expect(driver.recorder.allSQL == ["select * from users where id = $1"])
    }

    @Test("stops the process with \"Database is not registered. Add DatabasePackage to Options.packages.\" when the service is missing")
    func stopsTheProcessWithDatabaseIsNotRegisteredAddDatabasepackage() async throws {
        let result = try await #require(
            processExitsWith: .failure, observing: [\.standardErrorContent]
        ) {
            let request = Request(method: .get, uri: "/", headers: [:], body: [], services: Services())
            _ = request.db
        }
        let stderr = String(decoding: result.standardErrorContent, as: UTF8.self)
        #expect(stderr.contains("Database is not registered. Add DatabasePackage to Options.packages."))
    }
}

@Suite("database.errorDescription")
struct ErrorDescriptionContract {
    @Test("returns the message, and \" (SQL: …)\" when sql is set")
    func returnsTheMessageAndSqlWhenSqlIsSet() async throws {
        #expect(DatabaseError(kind: .query, message: "bad").description == "bad")
        #expect(DatabaseError(kind: .query, message: "bad", sql: "select 1").description == "bad (SQL: select 1)")
        #expect("\(DatabaseError(kind: .constraint, message: "dup", sql: "x"))" == "dup (SQL: x)")
    }
}

@Suite("database invariants")
struct Invariants {
    @Test("Values are always bindings; Database never writes a value into the SQL text.")
    func valuesAreAlwaysBindingsDatabaseNeverWritesAValueIntoTheSqlTe() async throws {
        let hostile = "x'; DROP TABLE users; --"
        for dialect in [SQLDialect.sqlite, SQLDialect.postgres] {
            let driver = FakeDriver(dialect: dialect)
            let database = makeDatabase(driver)
            let marker = dialect.placeholder(1)
            _ = try await database.rows("select * from t where a = ?", [hostile])
            _ = try await database.execute("update t set a = ?", [hostile])
            try await database.transaction { tx in _ = try await tx.scalar("select ?", [hostile]) }
            let statements = driver.recorder.events.compactMap { event -> (String, [SQLValue])? in
                if case .sql(_, let sql, let bindings) = event, bindings.isEmpty == false { return (sql, bindings) }
                return nil
            }
            #expect(statements.count == 3)
            for (sql, bindings) in statements {
                #expect(!sql.contains("DROP"))
                #expect(sql.contains(marker))
                #expect(bindings == [.string(hostile)])
            }
        }
    }

    @Test("Two Database values over different drivers never share a transaction.")
    func twoDatabaseValuesOverDifferentDriversNeverShareATransaction() async throws {
        let first = FakeDriver()
        let second = FakeDriver()
        let one = makeDatabase(first)
        let two = makeDatabase(second)
        try await one.transaction { tx in
            #expect(tx.inTransaction)
            #expect(!two.inTransaction)
            _ = try await tx.execute("in first", [])
            _ = try await two.execute("in second", [])
            // A transaction on the second driver is a new outer transaction, not a savepoint.
            try await two.transaction { inner in
                #expect(one.inTransaction)
                #expect(inner.inTransaction)
                _ = try await inner.execute("in second tx", [])
            }
            await two.afterCommit { second.recorder.add(.note("second callback at once")) }
        }
        #expect(first.recorder.sqls(on: 1) == ["BEGIN IMMEDIATE", "in first", "COMMIT"])
        #expect(second.recorder.allSQL == ["in second", "BEGIN IMMEDIATE", "in second tx", "COMMIT"])
        #expect(second.recorder.events.last == .note("second callback at once"))
        #expect(second.recorder.leases == 2)
    }
}

@Suite("database.driver")
struct DriverContract {
    @Test("returns the driver given to init")
    func returnsTheDriverGivenToInit() async throws {
        let driver = FakeDriver()
        #expect(makeDatabase(driver).driver === driver)
    }
}

// MARK: - Review fixes (R-004, R-005, R-006, R-010)

private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    func set() { lock.withLock { value = true } }
    var isSet: Bool { lock.withLock { value } }
}

private final class TaskBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Task<Void, Never>?
    var task: Task<Void, Never>? {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}

private func cancelCurrentTask() {
    withUnsafeCurrentTask { $0?.cancel() }
}

private final class OneShot<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Never>?

    init(_ continuation: CheckedContinuation<T, Never>) {
        self.continuation = continuation
    }

    func finish(_ value: T) {
        let taken = lock.withLock { () -> CheckedContinuation<T, Never>? in
            defer { continuation = nil }
            return continuation
        }
        taken?.resume(returning: value)
    }
}

/// Runs the work and gives up after the deadline (nil), so a regression that hangs fails the test
/// and does not stop the test run. The work of a hung test stays behind in its own task.
private func within<T: Sendable>(
    _ seconds: Double,
    _ work: @escaping @Sendable () async throws -> T
) async -> Result<T, any Error>? {
    await withCheckedContinuation { (continuation: CheckedContinuation<Result<T, any Error>?, Never>) in
        let once = OneShot(continuation)
        Task {
            do { once.finish(.success(try await work())) } catch { once.finish(.failure(error)) }
        }
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            once.finish(nil)
        }
    }
}

@Suite("database.reviewFixes.cancellation")
struct CancellationReviewFixes {
    @Test("COMMIT runs when the task is cancelled in the middle of the body")
    func commitInACancelledTask() async throws {
        let driver = FakeDriver()
        driver.throwsWhenCancelled = true
        try await makeDatabase(driver).transaction { tx in
            _ = try await tx.execute("a", [])
            cancelCurrentTask()
        }
        #expect(driver.recorder.sqls(on: 1) == ["BEGIN IMMEDIATE", "a", "COMMIT"])
    }

    @Test("ROLLBACK runs when the body throws in a cancelled task")
    func rollbackInACancelledTask() async throws {
        let driver = FakeDriver()
        driver.throwsWhenCancelled = true
        await #expect(throws: CancellationError.self) {
            try await makeDatabase(driver).transaction { tx -> Int in
                _ = try await tx.execute("a", [])
                cancelCurrentTask()
                try Task.checkCancellation()
                return 1
            }
        }
        #expect(driver.recorder.sqls(on: 1) == ["BEGIN IMMEDIATE", "a", "ROLLBACK"])
    }

    @Test("ROLLBACK TO SAVEPOINT and RELEASE SAVEPOINT run in a cancelled task")
    func savepointInACancelledTask() async throws {
        let driver = FakeDriver()
        driver.throwsWhenCancelled = true
        await #expect(throws: CancellationError.self) {
            try await makeDatabase(driver).transaction { tx -> Int in
                try await tx.transaction { inner in
                    _ = try await inner.execute("kept", [])
                    cancelCurrentTask()
                }
                _ = try await tx.transaction { inner -> Int in
                    try Task.checkCancellation()
                    return 1
                }
                return 1
            }
        }
        #expect(driver.recorder.sqls(on: 1) == ["BEGIN IMMEDIATE", "SAVEPOINT sp1", "kept", "RELEASE SAVEPOINT sp1", "ROLLBACK"])
    }

    @Test("a real cancelled task leaves no open transaction")
    func cancelledTaskInTheMiddle() async throws {
        let driver = FakeDriver()
        driver.throwsWhenCancelled = true
        let database = makeDatabase(driver)
        let started = Flag()
        let task = Task {
            try await database.transaction { tx in
                _ = try await tx.execute("a", [])
                started.set()
                try await Task.sleep(for: .seconds(30))
            }
        }
        while !started.isSet { await Task.yield() }
        task.cancel()
        _ = await task.result
        #expect(driver.recorder.sqls(on: 1) == ["BEGIN IMMEDIATE", "a", "ROLLBACK"])
    }
}

@Suite("database.reviewFixes.closedScope")
struct ClosedScopeReviewFixes {
    @Test("a task that outlives the transaction uses a new connection and is outside the transaction")
    func lateTaskLeavesTheClosedScope() async throws {
        let driver = FakeDriver()
        let database = makeDatabase(driver)
        let (go, goContinuation) = AsyncStream<Void>.makeStream()
        let seen = TaskBox()
        let inside = Flag()
        try await database.transaction { tx in
            seen.task = Task {
                for await _ in go { break }
                _ = try? await tx.execute("late", [])
                if tx.inTransaction { inside.set() }
            }
        }
        goContinuation.yield()
        await seen.task?.value
        #expect(!inside.isSet)
        #expect(driver.recorder.sqls(on: 1) == ["BEGIN IMMEDIATE", "COMMIT"])
        #expect(driver.recorder.sqls(on: 2) == ["late"])
    }

    @Test("a task that outlives the transaction can start a new transaction of its own")
    func lateTaskStartsANewTransaction() async throws {
        let driver = FakeDriver()
        let database = makeDatabase(driver)
        let (go, goContinuation) = AsyncStream<Void>.makeStream()
        let seen = TaskBox()
        try await database.transaction { tx in
            seen.task = Task {
                for await _ in go { break }
                try? await tx.transaction { inner in _ = try await inner.execute("late", []) }
            }
        }
        goContinuation.yield()
        await seen.task?.value
        #expect(driver.recorder.sqls(on: 2) == ["BEGIN IMMEDIATE", "late", "COMMIT"])
    }

    @Test("afterCommit from a task that outlives the transaction runs at once")
    func lateAfterCommitRuns() async throws {
        let driver = FakeDriver()
        let database = makeDatabase(driver)
        let (go, goContinuation) = AsyncStream<Void>.makeStream()
        let seen = TaskBox()
        let ran = Flag()
        try await database.transaction { tx in
            seen.task = Task {
                for await _ in go { break }
                await tx.afterCommit { ran.set() }
            }
        }
        goContinuation.yield()
        await seen.task?.value
        #expect(ran.isSet)
    }

    @Test("the scope is also closed after a rollback")
    func closedAfterRollback() async throws {
        let driver = FakeDriver()
        let database = makeDatabase(driver)
        let (go, goContinuation) = AsyncStream<Void>.makeStream()
        let seen = TaskBox()
        let inside = Flag()
        await #expect(throws: Boom()) {
            try await database.transaction { tx -> Int in
                seen.task = Task {
                    for await _ in go { break }
                    if tx.inTransaction { inside.set() }
                    _ = try? await tx.execute("late", [])
                }
                throw Boom()
            }
        }
        goContinuation.yield()
        await seen.task?.value
        #expect(!inside.isSet)
        #expect(driver.recorder.sqls(on: 2) == ["late"])
    }
}

@Suite("database.reviewFixes.inFlight")
struct InFlightReviewFixes {
    /// A statement "slow" that waits for the gate. It tells when it has started.
    private func holdSlowStatement(_ driver: FakeDriver) -> (entered: AsyncStream<Void>, open: @Sendable () -> Void) {
        let (entered, enteredContinuation) = AsyncStream<Void>.makeStream()
        let (gate, gateContinuation) = AsyncStream<Void>.makeStream()
        driver.beforeExecute = { sql in
            guard sql == "slow" else { return }
            enteredContinuation.yield()
            for await _ in gate { break }
        }
        return (entered, { gateContinuation.yield() })
    }

    @Test("R-022: COMMIT waits for a statement of a late task that is running, and a late afterCommit is queued until the commit has ended")
    func commitWaitsForTheStatement() async throws {
        let driver = FakeDriver()
        let slow = holdSlowStatement(driver)
        let database = makeDatabase(driver)
        let recorder = driver.recorder
        let sawQueued = Flag()
        let outcome = await within(20) {
            try await database.transaction { tx in
                let statement = Task { _ = try? await tx.execute("slow", []) }
                for await _ in slow.entered { break }
                // The body ends while the statement runs. This task is late: it adds a callback
                // after the scope is closed for work and before COMMIT has run.
                Task {
                    while tx.inTransaction { await Task.yield() }
                    await tx.afterCommit { recorder.add(.note("late callback")) }
                    if !recorder.events.contains(.note("late callback")) { sawQueued.set() }
                    slow.open()
                    await statement.value
                }
            }
        }
        guard case .success? = outcome else {
            Issue.record("the transaction did not end in 20 s, or failed: \(String(describing: outcome))")
            slow.open()
            return
        }
        #expect(sawQueued.isSet, "the late callback ran at once, before the commit")
        #expect(recorder.events == [
            .sql(connection: 1, sql: "BEGIN IMMEDIATE", bindings: []),
            .sql(connection: 1, sql: "slow", bindings: []),
            .sql(connection: 1, sql: "COMMIT", bindings: []),
            .note("late callback"),
        ])
    }

    @Test("R-022: ROLLBACK waits for a statement that is running, and the late callback is dropped")
    func rollbackWaitsForTheStatement() async throws {
        let driver = FakeDriver()
        let slow = holdSlowStatement(driver)
        let database = makeDatabase(driver)
        let recorder = driver.recorder
        let outcome = await within(20) {
            try await database.transaction { tx -> Int in
                Task {
                    _ = try? await tx.execute("slow", [])
                }
                for await _ in slow.entered { break }
                Task {
                    while tx.inTransaction { await Task.yield() }
                    await tx.afterCommit { recorder.add(.note("late callback")) }
                    slow.open()
                }
                throw Boom()
            }
        }
        guard case .failure(let error)? = outcome, error is Boom else {
            Issue.record("expected Boom in 20 s, got \(String(describing: outcome))")
            slow.open()
            return
        }
        #expect(recorder.sqls(on: 1) == ["BEGIN IMMEDIATE", "slow", "ROLLBACK"])
        #expect(!recorder.events.contains(.note("late callback")))
    }

    @Test("R-022: no statement of a late task runs on the transaction connection after COMMIT, and none is lost")
    func noStatementAfterCommit() async throws {
        for _ in 0..<200 {
            let driver = FakeDriver()
            let database = makeDatabase(driver)
            let tasks = try await database.transaction { tx -> [Task<Void, Never>] in
                (0..<16).map { _ in
                    Task {
                        _ = try? await tx.execute("late", [])
                    }
                }
            }
            for task in tasks { await task.value }
            // COMMIT is the last statement of the transaction connection.
            #expect(driver.recorder.sqls(on: 1).last == "COMMIT")
            #expect(driver.recorder.allSQL.filter { $0 == "late" }.count == 16)
        }
    }

    @Test("a statement that runs in a nested transaction also ends before COMMIT")
    func nestedStatementsEndBeforeCommit() async throws {
        let driver = FakeDriver()
        let slow = holdSlowStatement(driver)
        let database = makeDatabase(driver)
        let outcome = await within(20) {
            try await database.transaction { tx in
                try await tx.transaction { inner in
                    Task {
                        _ = try? await inner.execute("slow", [])
                    }
                    for await _ in slow.entered { break }
                    Task {
                        while tx.inTransaction { await Task.yield() }
                        slow.open()
                    }
                }
            }
        }
        guard case .success? = outcome else {
            Issue.record("the transaction did not end in 20 s, or failed: \(String(describing: outcome))")
            slow.open()
            return
        }
        let sqls = driver.recorder.sqls(on: 1)
        #expect(sqls.last == "COMMIT")
        #expect(sqls.contains("slow"))
    }
}

@Suite("database.reviewFixes.savepoints")
struct SavepointReviewFixes {
    @Test("nested transactions one after another get different savepoints")
    func sequentialSiblings() async throws {
        let driver = FakeDriver()
        try await makeDatabase(driver).transaction { tx in
            for name in ["a", "b", "c"] {
                try await tx.transaction { inner in
                    _ = try await inner.execute("work \(name)", [])
                }
            }
        }
        #expect(driver.recorder.sqls(on: 1) == [
            "BEGIN IMMEDIATE",
            "SAVEPOINT sp1", "work a", "RELEASE SAVEPOINT sp1",
            "SAVEPOINT sp2", "work b", "RELEASE SAVEPOINT sp2",
            "SAVEPOINT sp3", "work c", "RELEASE SAVEPOINT sp3",
            "COMMIT",
        ])
    }

    @Test("R-023: a nested transaction that starts while a sibling nested transaction is open throws and never waits")
    func concurrentNestedThrows() async throws {
        let driver = FakeDriver()
        let database = makeDatabase(driver)
        let outcome = await within(10) {
            try await database.transaction { tx in
                let (open, openContinuation) = AsyncStream<Void>.makeStream()
                let (release, releaseContinuation) = AsyncStream<Void>.makeStream()
                async let sibling: Void = {
                    try await tx.transaction { _ in
                        openContinuation.yield()
                        for await _ in release { break }
                    }
                }()
                for await _ in open { break }
                var caught: DatabaseError?
                do {
                    try await tx.transaction { _ in }
                } catch let error as DatabaseError {
                    caught = error
                }
                releaseContinuation.yield()
                try await sibling
                return caught
            }
        }
        guard case .success(let caught)? = outcome else {
            Issue.record("the transaction did not end in 10 s, or failed: \(String(describing: outcome))")
            return
        }
        #expect(caught == DatabaseError(kind: .transaction, message: "Concurrent nested transactions in one transaction are not supported."))
        // The first nested transaction is not affected; the second one never ran a statement.
        #expect(driver.recorder.sqls(on: 1) == ["BEGIN IMMEDIATE", "SAVEPOINT sp1", "RELEASE SAVEPOINT sp1", "COMMIT"])
    }

    @Test("R-023: a nested transaction that waits for a sibling nested transaction ends with the error and does not hang")
    func siblingHandshakeEnds() async throws {
        let driver = FakeDriver()
        let database = makeDatabase(driver)
        let outcome = await within(10) {
            try await database.transaction { tx in
                let later = Task {
                    try await Task.sleep(for: .milliseconds(20))
                    try await tx.transaction { inner in _ = try await inner.execute("late sibling", []) }
                }
                try await tx.transaction { _ in try await later.value }
            }
        }
        guard let outcome else {
            Issue.record("deadlock: no result in 10 s")
            return
        }
        guard case .failure(let error) = outcome else {
            Issue.record("expected the error, got \(outcome)")
            return
        }
        #expect((error as? DatabaseError)?.message == "Concurrent nested transactions in one transaction are not supported.")
        #expect(driver.recorder.sqls(on: 1).last == "ROLLBACK")
    }

    @Test("R-023: a statement of the parent level while a nested transaction is open throws, so no write is undone by the other task")
    func parentStatementDuringNestedThrows() async throws {
        let driver = FakeDriver()
        let database = makeDatabase(driver)
        let outcome = await within(10) {
            try await database.transaction { tx in
                let (open, openContinuation) = AsyncStream<Void>.makeStream()
                let (release, releaseContinuation) = AsyncStream<Void>.makeStream()
                async let nested: Void = {
                    try await tx.transaction { _ in
                        openContinuation.yield()
                        for await _ in release { break }
                    }
                }()
                for await _ in open { break }
                var caught: DatabaseError?
                do {
                    _ = try await tx.execute("INSERT parent", [])
                } catch let error as DatabaseError {
                    caught = error
                }
                releaseContinuation.yield()
                try await nested
                return caught
            }
        }
        guard case .success(let caught)? = outcome else {
            Issue.record("the transaction did not end in 10 s, or failed: \(String(describing: outcome))")
            return
        }
        #expect(caught?.kind == .transaction)
        #expect(!driver.recorder.sqls(on: 1).contains("INSERT parent"))
    }

    @Test("a failing nested transaction does not undo a sibling that ran before it, and drops only its own callbacks")
    func failingSiblingKeepsTheOther() async throws {
        struct Failure: Error {}
        let driver = FakeDriver()
        let database = makeDatabase(driver)
        let recorder = driver.recorder
        try await database.transaction { tx in
            try await tx.transaction { inner in
                await inner.afterCommit { recorder.add(.note("good callback")) }
                _ = try await inner.execute("good", [])
            }
            do {
                try await tx.transaction { inner in
                    await inner.afterCommit { recorder.add(.note("failing callback")) }
                    _ = try await inner.execute("bad", [])
                    throw Failure()
                }
            } catch is Failure {}
        }
        #expect(recorder.sqls(on: 1) == [
            "BEGIN IMMEDIATE",
            "SAVEPOINT sp1", "good", "RELEASE SAVEPOINT sp1",
            "SAVEPOINT sp2", "bad", "ROLLBACK TO SAVEPOINT sp2",
            "COMMIT",
        ])
        let notes = recorder.events.compactMap { event -> String? in
            if case .note(let text) = event { return text }
            return nil
        }
        #expect(notes == ["good callback"])
    }

    @Test("a callback that a late task adds to a rolled back savepoint is dropped")
    func lateCallbackOfARolledBackSavepoint() async throws {
        struct Failure: Error {}
        let driver = FakeDriver()
        let database = makeDatabase(driver)
        let recorder = driver.recorder
        let (go, goContinuation) = AsyncStream<Void>.makeStream()
        let seen = TaskBox()
        try await database.transaction { tx in
            do {
                try await tx.transaction { inner in
                    seen.task = Task {
                        for await _ in go { break }
                        await inner.afterCommit { recorder.add(.note("late")) }
                    }
                    throw Failure()
                }
            } catch is Failure {}
            goContinuation.yield()
            await seen.task?.value
        }
        #expect(!recorder.events.contains(.note("late")))
    }

    @Test("a nested transaction in a nested transaction keeps its own numbers and the outer ones")
    func deepNesting() async throws {
        let driver = FakeDriver()
        try await makeDatabase(driver).transaction { tx in
            try await tx.transaction { one in
                try await one.transaction { _ in }
                try await one.transaction { _ in }
            }
            try await tx.transaction { _ in }
        }
        #expect(driver.recorder.sqls(on: 1) == [
            "BEGIN IMMEDIATE",
            "SAVEPOINT sp1", "SAVEPOINT sp2", "RELEASE SAVEPOINT sp2", "SAVEPOINT sp3", "RELEASE SAVEPOINT sp3", "RELEASE SAVEPOINT sp1",
            "SAVEPOINT sp4", "RELEASE SAVEPOINT sp4",
            "COMMIT",
        ])
    }
}
