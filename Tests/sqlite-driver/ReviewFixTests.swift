// Regression tests for the review findings R-004, R-005, R-006, R-010 and R-011 on a real SQLite connection.

import Foundation
import LaraswiftClock
import LaraswiftDatabase
import LaraswiftSql
import Testing
@testable import LaraswiftSqliteDriver

private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    func set() { lock.withLock { value = true } }
    var isSet: Bool { lock.withLock { value } }
}

private final class Box<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: T?
    var value: T? {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}

private func withDatabase<T: Sendable>(_ body: (SQLiteDriver, Database) async throws -> T) async throws -> T {
    let driver = try SQLiteDriver(url: "sqlite::memory:")
    let runner = Task { try await driver.run() }
    let result: T
    do {
        result = try await body(driver, Database(driver: driver, clock: TestClock(Date(timeIntervalSince1970: 0))))
    } catch {
        runner.cancel()
        try? await runner.value
        throw error
    }
    runner.cancel()
    try await runner.value
    return result
}

@Suite("sqlite.reviewFixes.cancellation")
struct SQLiteCancellationReviewFixes {
    @Test("R-004: a task that is cancelled in the middle of a transaction rolls back and frees the connection")
    func cancelInTheMiddleOfATransaction() async throws {
        try await withDatabase { _, db in
            _ = try await db.execute("CREATE TABLE t (n INTEGER)", [])
            let started = Flag()
            let task = Task {
                try await db.transaction { tx in
                    _ = try await tx.execute("INSERT INTO t (n) VALUES (1)", [])
                    started.set()
                    try await Task.sleep(for: .seconds(30))
                }
            }
            while !started.isSet { await Task.yield() }
            task.cancel()
            _ = await task.result
            #expect(try await db.scalar("SELECT count(*) FROM t", []) == .int(0))
            // The next transaction can start: the connection is not inside the old one.
            try await db.transaction { tx in _ = try await tx.execute("INSERT INTO t (n) VALUES (2)", []) }
            #expect(try await db.scalar("SELECT count(*) FROM t", []) == .int(1))
        }
    }

    @Test("R-004: a body that finishes in a cancelled task still commits")
    func cancelledTaskCommits() async throws {
        try await withDatabase { _, db in
            _ = try await db.execute("CREATE TABLE t (n INTEGER)", [])
            let task = Task {
                try await db.transaction { tx in
                    _ = try await tx.execute("INSERT INTO t (n) VALUES (1)", [])
                    withUnsafeCurrentTask { $0?.cancel() }
                }
            }
            try await task.value
            #expect(try await db.scalar("SELECT count(*) FROM t", []) == .int(1))
            try await db.transaction { tx in _ = try await tx.execute("INSERT INTO t (n) VALUES (2)", []) }
            #expect(try await db.scalar("SELECT count(*) FROM t", []) == .int(2))
        }
    }

    @Test("R-004: a cancelled nested transaction rolls back its savepoint")
    func cancelledNestedTransaction() async throws {
        try await withDatabase { _, db in
            _ = try await db.execute("CREATE TABLE t (n INTEGER)", [])
            let task = Task {
                try await db.transaction { tx in
                    _ = try await tx.execute("INSERT INTO t (n) VALUES (1)", [])
                    try await tx.transaction { inner in
                        _ = try await inner.execute("INSERT INTO t (n) VALUES (2)", [])
                        withUnsafeCurrentTask { $0?.cancel() }
                        try Task.checkCancellation()
                    }
                }
            }
            _ = await task.result
            #expect(try await db.scalar("SELECT count(*) FROM t", []) == .int(0))
            try await db.transaction { tx in _ = try await tx.execute("INSERT INTO t (n) VALUES (3)", []) }
            #expect(try await db.scalar("SELECT count(*) FROM t", []) == .int(1))
        }
    }

    @Test("R-004: the driver rolls back a transaction that a body leaves open, before it releases the gate")
    func driverRollsBackAnOpenTransaction() async throws {
        try await withDatabase { driver, db in
            _ = try await db.execute("CREATE TABLE t (n INTEGER)", [])
            try await driver.withConnection { connection in
                _ = try await connection.execute("BEGIN IMMEDIATE", [])
                _ = try await connection.execute("INSERT INTO t (n) VALUES (1)", [])
                // The body ends here with the transaction open.
            }
            #expect(try await db.scalar("SELECT count(*) FROM t", []) == .int(0))
            try await db.transaction { tx in _ = try await tx.execute("INSERT INTO t (n) VALUES (2)", []) }
            #expect(try await db.scalar("SELECT count(*) FROM t", []) == .int(1))
        }
    }

    @Test("R-004: the driver rolls back an open transaction when the body throws, also in a cancelled task")
    func driverRollsBackAfterAThrowInACancelledTask() async throws {
        try await withDatabase { driver, db in
            _ = try await db.execute("CREATE TABLE t (n INTEGER)", [])
            let started = Flag()
            let task = Task {
                try await driver.withConnection { connection in
                    _ = try await connection.execute("BEGIN IMMEDIATE", [])
                    _ = try await connection.execute("INSERT INTO t (n) VALUES (1)", [])
                    started.set()
                    try await Task.sleep(for: .seconds(30))
                }
            }
            while !started.isSet { await Task.yield() }
            task.cancel()
            _ = await task.result
            #expect(try await db.scalar("SELECT count(*) FROM t", []) == .int(0))
            try await db.transaction { tx in _ = try await tx.execute("INSERT INTO t (n) VALUES (2)", []) }
        }
    }

    @Test("a body that closes its own transaction is not rolled back twice or changed")
    func committedBodyStays() async throws {
        try await withDatabase { driver, db in
            _ = try await db.execute("CREATE TABLE t (n INTEGER)", [])
            try await driver.withConnection { connection in
                _ = try await connection.execute("BEGIN IMMEDIATE", [])
                _ = try await connection.execute("INSERT INTO t (n) VALUES (1)", [])
                _ = try await connection.execute("SAVEPOINT a", [])
                _ = try await connection.execute("ROLLBACK TO SAVEPOINT a", [])
                _ = try await connection.execute("COMMIT", [])
            }
            #expect(try await db.scalar("SELECT count(*) FROM t", []) == .int(1))
        }
    }
}

@Suite("sqlite.reviewFixes.closedScope")
struct SQLiteClosedScopeReviewFixes {
    @Test("R-005: a task that outlives the transaction does not write into the transaction of another caller")
    func lateTaskDoesNotWriteIntoAForeignTransaction() async throws {
        try await withDatabase { driver, db in
            _ = try await db.execute("CREATE TABLE t (n INTEGER)", [])
            let (go, goContinuation) = AsyncStream<Void>.makeStream()
            let late = Box<Task<Void, Error>>()
            try await db.transaction { tx in
                late.value = Task {
                    for await _ in go { break }
                    _ = try await tx.execute("INSERT INTO t (n) VALUES (1)", [])
                }
            }
            // Another caller holds the gate in its own transaction, then rolls back. The late insert
            // must wait for the gate: it must not run inside that transaction.
            try await driver.withConnection { connection in
                _ = try await connection.execute("BEGIN IMMEDIATE", [])
                goContinuation.yield()
                try await Task.sleep(for: .milliseconds(100))
                _ = try await connection.execute("ROLLBACK", [])
            }
            try await late.value!.value
            #expect(try await db.scalar("SELECT count(*) FROM t", []) == .int(1))
        }
    }

    @Test("R-006: afterCommit from a task that outlives the transaction runs, and inTransaction is false")
    func lateAfterCommitRuns() async throws {
        try await withDatabase { _, db in
            let ran = Flag()
            let inside = Flag()
            let (go, goContinuation) = AsyncStream<Void>.makeStream()
            let late = Box<Task<Void, Never>>()
            try await db.transaction { tx in
                late.value = Task {
                    for await _ in go { break }
                    if tx.inTransaction { inside.set() }
                    await tx.afterCommit { ran.set() }
                }
            }
            goContinuation.yield()
            await late.value!.value
            #expect(ran.isSet)
            #expect(!inside.isSet)
        }
    }
}

@Suite("sqlite.reviewFixes.concurrency")
struct SQLiteConcurrencyReviewFixes {
    @Test("R-011: concurrent execute calls in one transaction return their own changed-row counts")
    func concurrentCounts() async throws {
        try await withDatabase { _, db in
            _ = try await db.execute("CREATE TABLE t (n INTEGER)", [])
            _ = try await db.execute("CREATE TABLE u (n INTEGER)", [])
            _ = try await db.execute("INSERT INTO u (n) VALUES (1), (2), (3), (4), (5)", [])
            for _ in 0..<100 {
                let counts = try await db.transaction { tx in
                    async let three = tx.execute("INSERT INTO t (n) VALUES (1), (2), (3)", [])
                    async let one = tx.execute("INSERT INTO t (n) VALUES (4)", [])
                    async let two = tx.execute("UPDATE u SET n = n", [])
                    return try await [three, one, two]
                }
                #expect(counts == [3, 1, 5])
            }
        }
    }

    @Test("R-010: two nested transactions one after another: a failing one does not undo the other")
    func sequentialSavepoints() async throws {
        struct Boom: Error {}
        try await withDatabase { _, db in
            _ = try await db.execute("CREATE TABLE t (n INTEGER)", [])
            try await db.transaction { tx in
                try await tx.transaction { inner in
                    _ = try await inner.execute("INSERT INTO t (n) VALUES (7)", [])
                    _ = try await inner.execute("INSERT INTO t (n) VALUES (8)", [])
                }
                do {
                    try await tx.transaction { inner in
                        _ = try await inner.execute("INSERT INTO t (n) VALUES (1)", [])
                        throw Boom()
                    }
                } catch is Boom {}
            }
            #expect(try await db.scalar("SELECT group_concat(n) FROM (SELECT n FROM t ORDER BY n)", []) == .string("7,8"))
        }
    }

    @Test("R-023: two nested transactions in child tasks at the same time end with the error and do not hang")
    func concurrentSavepoints() async throws {
        struct Boom: Error {}
        let outcome = await within(30) {
            try await withDatabase { _, db in
                _ = try await db.execute("CREATE TABLE t (n INTEGER)", [])
                let (aIn, aInContinuation) = AsyncStream<Void>.makeStream()
                let (bDone, bDoneContinuation) = AsyncStream<Void>.makeStream()
                var outcome = ""
                do {
                    try await db.transaction { db in
                        try await withThrowingTaskGroup(of: Void.self) { group in
                            group.addTask {
                                do {
                                    try await db.transaction { db in
                                        aInContinuation.yield()
                                        for await _ in bDone { break }
                                        throw Boom()
                                    }
                                } catch is Boom {}
                            }
                            group.addTask {
                                for await _ in aIn { break }
                                defer { bDoneContinuation.yield() }
                                try await db.transaction { db in
                                    _ = try await db.execute("INSERT INTO t (n) VALUES (7)", [])
                                }
                            }
                            try await group.waitForAll()
                        }
                    }
                    outcome = "committed"
                } catch let error as DatabaseError {
                    outcome = error.message
                }
                // The whole transaction was rolled back.
                #expect(try await db.scalar("SELECT count(*) FROM t", []) == .int(0))
                return outcome
            }
        }
        guard case .success(let message)? = outcome else {
            Issue.record("no result in 30 s, or failed: \(String(describing: outcome))")
            return
        }
        #expect(message == "Concurrent nested transactions in one transaction are not supported.")
    }

    @Test("R-023: a nested transaction that waits for a sibling nested transaction ends with the error and does not hang")
    func siblingHandshake() async throws {
        let outcome = await within(30) {
            try await withDatabase { _, db in
                _ = try await db.execute("CREATE TABLE t (n INTEGER)", [])
                do {
                    try await db.transaction { db in
                        let later = Task {
                            try await Task.sleep(for: .milliseconds(20))
                            try await db.transaction { db in _ = try await db.execute("INSERT INTO t VALUES (1)", []) }
                        }
                        try await db.transaction { _ in try await later.value }
                    }
                    return "committed"
                } catch let error as DatabaseError {
                    return error.message
                }
            }
        }
        guard case .success(let message)? = outcome else {
            Issue.record("deadlock: no result in 30 s, or failed: \(String(describing: outcome))")
            return
        }
        #expect(message == "Concurrent nested transactions in one transaction are not supported.")
    }

    @Test("R-023: a plain statement of a child task is not undone silently by a sibling nested transaction that rolls back")
    func plainStatementDuringNested() async throws {
        struct Boom: Error {}
        let outcome = await within(30) {
            try await withDatabase { _, db in
                _ = try await db.execute("CREATE TABLE t (n INTEGER)", [])
                let (aIn, aInContinuation) = AsyncStream<Void>.makeStream()
                let (bDone, bDoneContinuation) = AsyncStream<Void>.makeStream()
                var outcome = ""
                do {
                    try await db.transaction { db in
                        try await withThrowingTaskGroup(of: Void.self) { group in
                            group.addTask {
                                do {
                                    try await db.transaction { _ in
                                        aInContinuation.yield()
                                        for await _ in bDone { break }
                                        throw Boom()
                                    }
                                } catch is Boom {}
                            }
                            group.addTask {
                                for await _ in aIn { break }
                                defer { bDoneContinuation.yield() }
                                _ = try await db.execute("INSERT INTO t (n) VALUES (7)", [])
                            }
                            try await group.waitForAll()
                        }
                    }
                    outcome = "committed"
                } catch let error as DatabaseError {
                    outcome = error.message
                }
                let count = try await db.scalar("SELECT count(*) FROM t", [])
                // Either the statement throws and nothing is stored, or it is kept; it is never lost with a success.
                #expect(outcome != "committed" || count == .int(1))
                return outcome
            }
        }
        guard case .success(let message)? = outcome else {
            Issue.record("no result in 30 s, or failed: \(String(describing: outcome))")
            return
        }
        #expect(message == "Concurrent use of one transaction by child tasks is not supported.")
    }

    @Test("R-022: an insert of a late task that reports success is never lost (stress)")
    func lateTaskStress() async throws {
        let outcome = await within(240) {
            try await withDatabase { driver, db in
                _ = try await db.execute("CREATE TABLE late (n INTEGER)", [])
                let succeeded = Box<[Int]>()
                succeeded.value = []
                let lock = NSLock()
                var all: [Task<Void, Never>] = []
                var next = 0
                for _ in 0..<300 {
                    let base = next
                    next += 16
                    let batch = try await db.transaction { db -> [Task<Void, Never>] in
                        (0..<16).map { offset in
                            let n = base + offset
                            return Task {
                                if (try? await db.execute("INSERT INTO late (n) VALUES (?)", [n])) != nil {
                                    lock.withLock { succeeded.value = (succeeded.value ?? []) + [n] }
                                }
                            }
                        }
                    }
                    // Another caller uses the connection of the pool in its own transaction and rolls it back.
                    try await driver.withConnection { connection in
                        _ = try? await connection.execute("BEGIN", [])
                        _ = try? await connection.execute("SELECT 1", [])
                        _ = try? await connection.execute("ROLLBACK", [])
                    }
                    all += batch
                }
                for task in all { await task.value }
                let stored = try await db.rows("SELECT n FROM late", []).compactMap { row -> Int? in
                    if case .int(let value)? = row.value("n") { return value }
                    return nil
                }
                return (succeeded.value ?? [], stored)
            }
        }
        guard case .success(let (succeeded, stored))? = outcome else {
            Issue.record("no result in 240 s, or failed: \(String(describing: outcome))")
            return
        }
        let lost = Set(succeeded).subtracting(stored)
        #expect(lost.isEmpty, "\(lost.count) of \(succeeded.count) inserts reported success and are lost")
        #expect(succeeded.count == 4_800)
    }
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
