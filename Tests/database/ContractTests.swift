// Contract tests for database. Turn each disabled ("todo") test into a real one before you implement.

import Testing
@testable import LaraswiftDatabase

@Suite("database.makeDatabase")
struct MakeDatabaseContract {
    @Test("does not connect; the driver connects on first use", .disabled("todo"))
    func doesNotConnectTheDriverConnectsOnFirstUse() async throws {}
}

@Suite("database.dialect")
struct DialectContract {
    @Test("returns driver.dialect", .disabled("todo"))
    func returnsDriverDialect() async throws {}
}

@Suite("database.clock")
struct ClockContract {
    @Test("returns the clock given to init (models use it for created_at and updated_at)", .disabled("todo"))
    func returnsTheClockGivenToInitModelsUseItForCreatedAtAndUpdatedA() async throws {}
}

@Suite("database.select")
struct SelectContract {
    @Test("compiles the SQL with the dialect and decodes each row with SQLRow.decode", .disabled("todo"))
    func compilesTheSqlWithTheDialectAndDecodesEachRowWithSqlrowDecod() async throws {}

    @Test("throws SQLError.bindingCount before it calls the driver when the number of ? and bindings differ", .disabled("todo"))
    func throwsSqlerrorBindingcountBeforeItCallsTheDriverWhenTheNumbe() async throws {}

    @Test("throws the DatabaseError of the driver unchanged", .disabled("todo"))
    func throwsTheDatabaseerrorOfTheDriverUnchanged() async throws {}
}

@Suite("database.selectOne")
struct SelectOneContract {
    @Test("returns nil when there is no row", .disabled("todo"))
    func returnsNilWhenThereIsNoRow() async throws {}

    @Test("decodes only the first row when there are more", .disabled("todo"))
    func decodesOnlyTheFirstRowWhenThereAreMore() async throws {}
}

@Suite("database.rows")
struct RowsContract {
    @Test("returns the rows in result order", .disabled("todo"))
    func returnsTheRowsInResultOrder() async throws {}
}

@Suite("database.scalar")
struct ScalarContract {
    @Test("returns nil when there is no row", .disabled("todo"))
    func returnsNilWhenThereIsNoRow() async throws {}
}

@Suite("database.execute")
struct ExecuteContract {
    @Test("returns the affected row count of an INSERT, UPDATE or DELETE", .disabled("todo"))
    func returnsTheAffectedRowCountOfAnInsertUpdateOrDelete() async throws {}

    @Test("returns 0 for a DDL statement", .disabled("todo"))
    func returns0ForADdlStatement() async throws {}
}

@Suite("database.transaction")
struct TransactionContract {
    @Test("runs dialect.beginTransaction, the body and COMMIT on one connection, and returns the value of the body", .disabled("todo"))
    func runsDialectBegintransactionTheBodyAndCommitOnOneConnectionAn() async throws {}

    @Test("runs ROLLBACK and rethrows the error when the body throws", .disabled("todo"))
    func runsRollbackAndRethrowsTheErrorWhenTheBodyThrows() async throws {}

    @Test("a nested call runs SAVEPOINT sp1 and RELEASE SAVEPOINT sp1 (sp2 for the next level), and ROLLBACK TO SAVEPOINT sp1 when its body throws; the outer transaction continues", .disabled("todo"))
    func aNestedCallRunsSavepointSp1AndReleaseSavepointSp1Sp2ForTheNe() async throws {}

    @Test("inside the body, every Database over the same driver (also request.db) uses the transaction connection (task-local), so it sees the uncommitted rows and cannot wait for a second connection", .disabled("todo"))
    func insideTheBodyEveryDatabaseOverTheSameDriverAlsoRequestDbUses() async throws {}
}

@Suite("database.afterCommit")
struct AfterCommitContract {
    @Test("inside a transaction, runs the callback after the outermost COMMIT, in registration order", .disabled("todo"))
    func insideATransactionRunsTheCallbackAfterTheOutermostCommitInRe() async throws {}

    @Test("drops the callback when the outermost transaction rolls back, or when the savepoint in which it was registered rolls back", .disabled("todo"))
    func dropsTheCallbackWhenTheOutermostTransactionRollsBackOrWhenTh() async throws {}

    @Test("outside a transaction, runs the callback at once", .disabled("todo"))
    func outsideATransactionRunsTheCallbackAtOnce() async throws {}
}

@Suite("database.inTransaction")
struct InTransactionContract {
    @Test("is true only inside a transaction body", .disabled("todo"))
    func isTrueOnlyInsideATransactionBody() async throws {}
}

@Suite("database.requestDB")
struct RequestDBContract {
    @Test("returns the Database from request.services", .disabled("todo"))
    func returnsTheDatabaseFromRequestServices() async throws {}

    @Test("stops the process with \"Database is not registered. Add DatabasePackage to Options.packages.\" when the service is missing", .disabled("todo"))
    func stopsTheProcessWithDatabaseIsNotRegisteredAddDatabasepackage() async throws {}
}

@Suite("database.errorDescription")
struct ErrorDescriptionContract {
    @Test("returns the message, and \" (SQL: …)\" when sql is set", .disabled("todo"))
    func returnsTheMessageAndSqlWhenSqlIsSet() async throws {}
}

@Suite("database invariants")
struct Invariants {
    @Test("Values are always bindings; Database never writes a value into the SQL text.", .disabled("todo"))
    func valuesAreAlwaysBindingsDatabaseNeverWritesAValueIntoTheSqlTe() async throws {}

    @Test("Two Database values over different drivers never share a transaction.", .disabled("todo"))
    func twoDatabaseValuesOverDifferentDriversNeverShareATransaction() async throws {}
}
