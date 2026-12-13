// Contract tests for sqlite-driver. Turn each disabled ("todo") test into a real one before you implement.

import Testing
@testable import LaraswiftSqliteDriver

@Suite("sqlite-driver.makeSQLite")
struct MakeSQLiteContract {
    @Test("accepts sqlite::memory: (an in-memory database), sqlite:<path> and sqlite://<path>, with a relative or absolute file path", .disabled("todo"))
    func acceptsSqliteMemoryAnInMemoryDatabaseSqlitePathAndSqlitePath() async throws {}

    @Test("throws DatabaseError (kind configuration) for another scheme or an empty path", .disabled("todo"))
    func throwsDatabaseerrorKindConfigurationForAnotherSchemeOrAnEmpt() async throws {}

    @Test("does not open the database", .disabled("todo"))
    func doesNotOpenTheDatabase() async throws {}
}

@Suite("sqlite-driver.sqliteDialect")
struct SqliteDialectContract {
    @Test("returns .sqlite", .disabled("todo"))
    func returnsSqlite() async throws {}
}

@Suite("sqlite-driver.sqliteRun")
struct SqliteRunContract {
    @Test("returns after it closes the connection when the task is cancelled", .disabled("todo"))
    func returnsAfterItClosesTheConnectionWhenTheTaskIsCancelled() async throws {}
}

@Suite("sqlite-driver.sqliteWithConnection")
struct SqliteWithConnectionContract {
    @Test("opens the database on first use, then sets PRAGMA foreign_keys = ON, busy_timeout = 5000 and (for a file) journal_mode = WAL", .disabled("todo"))
    func opensTheDatabaseOnFirstUseThenSetsPragmaForeignKeysOnBusyTim() async throws {}

    @Test("runs one body at a time: a second caller waits until the first body returns, in FIFO order", .disabled("todo"))
    func runsOneBodyAtATimeASecondCallerWaitsUntilTheFirstBodyReturns() async throws {}

    @Test("reads integer as .int, float as .double, text as .string, blob as .bytes and null as .null", .disabled("todo"))
    func readsIntegerAsIntFloatAsDoubleTextAsStringBlobAsBytesAndNull() async throws {}

    @Test("execute returns the number of rows that the statement changed", .disabled("todo"))
    func executeReturnsTheNumberOfRowsThatTheStatementChanged() async throws {}

    @Test("throws DatabaseError with kind constraint for SQLITE_CONSTRAINT errors and query for other errors, with the SQLite message and the SQL", .disabled("todo"))
    func throwsDatabaseerrorWithKindConstraintForSqliteConstraintErro() async throws {}
}
