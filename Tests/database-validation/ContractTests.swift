// Contract tests for database-validation. Turn each disabled ("todo") test into a real one before you implement.

import Testing
@testable import LaraswiftDatabaseValidation

@Suite("database-validation.unique")
struct UniqueContract {
    @Test("fails with \"The :attribute has already been taken.\" when a row has the value", .disabled("todo"))
    func failsWithTheAttributeHasAlreadyBeenTakenWhenARowHasTheValue() async throws {}

    @Test("uses the Database in the services that validate receives", .disabled("todo"))
    func usesTheDatabaseInTheServicesThatValidateReceives() async throws {}
}

@Suite("database-validation.uniqueIgnoring")
struct UniqueIgnoringContract {
    @Test("does not fail for the row with this id", .disabled("todo"))
    func doesNotFailForTheRowWithThisId() async throws {}
}

@Suite("database-validation.exists")
struct ExistsContract {
    @Test("fails with \"The selected :attribute is invalid.\" when no row has the value", .disabled("todo"))
    func failsWithTheSelectedAttributeIsInvalidWhenNoRowHasTheValue() async throws {}

    @Test("fails for an array or object value", .disabled("todo"))
    func failsForAnArrayOrObjectValue() async throws {}

    @Test("throws DatabaseError (kind configuration) when the services have no Database", .disabled("todo"))
    func throwsDatabaseerrorKindConfigurationWhenTheServicesHaveNoDat() async throws {}
}
