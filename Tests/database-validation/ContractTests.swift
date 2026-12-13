// Contract tests for database-validation. The tests use a recording fake driver with scripted rows.

import Foundation
import Testing
import LaraswiftClock
import LaraswiftDatabase
import LaraswiftHttp
import LaraswiftSql
import LaraswiftValidation
@testable import LaraswiftDatabaseValidation

// MARK: Fake driver

struct RecordedCall: Equatable {
    var sql: String
    var bindings: [SQLValue]
}

final class RecordingDriver: DatabaseDriver, @unchecked Sendable {
    let dialect: SQLDialect
    private let lock = NSLock()
    private var recorded: [RecordedCall] = []
    private var queryScript: [[SQLRow]]

    init(_ dialect: SQLDialect, rows: [[SQLRow]] = []) {
        self.dialect = dialect
        self.queryScript = rows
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

    func withConnection<T: Sendable>(_ body: @Sendable (any DatabaseConnection) async throws -> T) async throws -> T {
        try await body(RecordingConnection(driver: self))
    }

    func run() async throws {}
}

struct RecordingConnection: DatabaseConnection {
    let driver: RecordingDriver

    func query(_ sql: String, _ bindings: [SQLValue]) async throws -> [SQLRow] {
        driver.record(RecordedCall(sql: sql, bindings: bindings))
        return driver.nextRows()
    }

    func execute(_ sql: String, _ bindings: [SQLValue]) async throws -> Int { 0 }
}

struct FixedClock: WallClock {
    func now() -> Date { Date(timeIntervalSince1970: 0) }
}

/// One scripted row that means "a row matches".
private let oneRow = SQLRow(columns: ["1"], values: [.int(1)])

private func setup(_ dialect: SQLDialect = .sqlite, matches: Bool) -> (services: Services, driver: RecordingDriver) {
    let driver = RecordingDriver(dialect, rows: [matches ? [oneRow] : []])
    var services = Services()
    services.set(Database(driver: driver, clock: FixedClock()))
    return (services, driver)
}

/// Validates one field "f" and returns its messages.
private func messages(_ value: JSONValue, _ rule: Rule, services: Services) async throws -> [String] {
    let errors = try await validate(["f": value], rules: ["f": [rule]], services: services)
    return errors["f"] ?? []
}

@Suite("database-validation.unique")
struct UniqueContract {
    @Test("fails with \"The :attribute has already been taken.\" when a row has the value")
    func failsWithTheAttributeHasAlreadyBeenTakenWhenARowHasTheValue() async throws {
        let (services, driver) = setup(matches: true)
        let result = try await messages("a@example.com", .unique("users", "email"), services: services)
        #expect(result == ["The f has already been taken."])
        #expect(driver.calls.count == 1)
    }

    @Test("passes when no row has the value")
    func passesWhenNoRowHasTheValue() async throws {
        let (services, _) = setup(matches: false)
        let result = try await messages("a@example.com", .unique("users", "email"), services: services)
        #expect(result.isEmpty)
    }

    @Test("uses the Database in the services that validate receives")
    func usesTheDatabaseInTheServicesThatValidateReceives() async throws {
        let sqlite = setup(.sqlite, matches: false)
        _ = try await messages("a@example.com", .unique("users", "email"), services: sqlite.services)
        #expect(sqlite.driver.calls == [
            RecordedCall(
                sql: "SELECT 1 FROM \"users\" WHERE \"email\" = ? LIMIT ?",
                bindings: [.string("a@example.com"), .int(1)]
            ),
        ])

        let postgres = setup(.postgres, matches: false)
        _ = try await messages("a@example.com", .unique("users", "email"), services: postgres.services)
        #expect(postgres.driver.calls == [
            RecordedCall(
                sql: "SELECT 1 FROM \"users\" WHERE \"email\" = $1 LIMIT $2",
                bindings: [.string("a@example.com"), .int(1)]
            ),
        ])
    }

    @Test("binds a number input as text, so it matches a text column and (by inference or affinity) an integer column on both dialects")
    func bindsANumberInputAsText() async throws {
        for dialect in [SQLDialect.postgres, .sqlite] {
            for (value, expected) in [
                (JSONValue.int(7), SQLValue.string("7")),
                (JSONValue.int(-12), SQLValue.string("-12")),
                (JSONValue.double(1.5), SQLValue.string("1.5")),
                // A whole double has no fraction, so an integer column still matches.
                (JSONValue.double(2.0), SQLValue.string("2")),
                // A bool stays a bool (the query makes it 1 on SQLite, which has no bool type).
                (JSONValue.bool(true), dialect == .postgres ? SQLValue.bool(true) : SQLValue.int(1)),
            ] {
                let (services, driver) = setup(dialect, matches: false)
                _ = try await messages(value, .unique("t", "c"), services: services)
                #expect(driver.calls.first?.bindings == [expected, .int(1)])
                let (existsServices, existsDriver) = setup(dialect, matches: true)
                _ = try await messages(value, .exists("t", "c"), services: existsServices)
                #expect(existsDriver.calls.first?.bindings == [expected, .int(1)])
            }
        }
    }

    @Test("fails for an array or object value without a query")
    func failsForAnArrayOrObjectValueWithoutAQuery() async throws {
        for value in [JSONValue.array(["a"]), JSONValue.object(["a": "b"])] {
            let (services, driver) = setup(matches: false)
            let result = try await messages(value, .unique("users", "email"), services: services)
            #expect(result == ["The f has already been taken."])
            #expect(driver.calls.isEmpty)
        }
    }

    @Test("throws DatabaseError (kind configuration) when the services have no Database")
    func throwsWhenTheServicesHaveNoDatabase() async throws {
        let error = await #expect(throws: DatabaseError.self) {
            _ = try await messages("x", .unique("users", "email"), services: Services())
        }
        #expect(error?.kind == .configuration)
    }

    @Test("passes the database error on when the query fails")
    func passesTheDatabaseErrorOn() async throws {
        let rule = Rule.unique("users", "email")
        final class FailingDriver: DatabaseDriver, @unchecked Sendable {
            let dialect = SQLDialect.sqlite
            func withConnection<T: Sendable>(_ body: @Sendable (any DatabaseConnection) async throws -> T) async throws -> T {
                throw DatabaseError(kind: .connection, message: "down")
            }
            func run() async throws {}
        }
        var failing = Services()
        failing.set(Database(driver: FailingDriver(), clock: FixedClock()))
        let error = await #expect(throws: DatabaseError.self) {
            _ = try await messages("x", rule, services: failing)
        }
        #expect(error?.kind == .connection)
    }
}

@Suite("database-validation.uniqueIgnoring")
struct UniqueIgnoringContract {
    @Test("does not fail for the row with this id")
    func doesNotFailForTheRowWithThisId() async throws {
        // The scripted result is empty, as the database returns when only row 5 has the value.
        let (services, driver) = setup(.sqlite, matches: false)
        let result = try await messages("a@example.com", .unique("users", "email", ignoring: 5), services: services)
        #expect(result.isEmpty)
        #expect(driver.calls == [
            RecordedCall(
                sql: "SELECT 1 FROM \"users\" WHERE \"email\" = ? AND \"id\" != ? LIMIT ?",
                bindings: [.string("a@example.com"), .int(5), .int(1)]
            ),
        ])
    }

    @Test("still fails when another row has the value")
    func stillFailsWhenAnotherRowHasTheValue() async throws {
        let (services, driver) = setup(.postgres, matches: true)
        let result = try await messages("a@example.com", .unique("users", "email", ignoring: 5), services: services)
        #expect(result == ["The f has already been taken."])
        #expect(driver.calls.first?.sql == "SELECT 1 FROM \"users\" WHERE \"email\" = $1 AND \"id\" != $2 LIMIT $3")
    }
}

@Suite("database-validation.exists")
struct ExistsContract {
    @Test("fails with \"The selected :attribute is invalid.\" when no row has the value")
    func failsWithTheSelectedAttributeIsInvalidWhenNoRowHasTheValue() async throws {
        let (services, driver) = setup(matches: false)
        let result = try await messages(3, .exists("categories", "id"), services: services)
        #expect(result == ["The selected f is invalid."])
        #expect(driver.calls == [
            RecordedCall(sql: "SELECT 1 FROM \"categories\" WHERE \"id\" = ? LIMIT ?", bindings: [.string("3"), .int(1)]),
        ])
    }

    @Test("passes when a row has the value")
    func passesWhenARowHasTheValue() async throws {
        let (services, _) = setup(matches: true)
        let result = try await messages("php", .exists("tags", "name"), services: services)
        #expect(result.isEmpty)
    }

    @Test("fails for an array or object value")
    func failsForAnArrayOrObjectValue() async throws {
        for value in [JSONValue.array([1]), JSONValue.object(["id": 1])] {
            let (services, driver) = setup(matches: true)
            let result = try await messages(value, .exists("categories", "id"), services: services)
            #expect(result == ["The selected f is invalid."])
            #expect(driver.calls.isEmpty)
        }
    }

    @Test("throws DatabaseError (kind configuration) when the services have no Database")
    func throwsDatabaseerrorKindConfigurationWhenTheServicesHaveNoDat() async throws {
        let error = await #expect(throws: DatabaseError.self) {
            _ = try await messages(1, .exists("categories", "id"), services: Services())
        }
        #expect(error?.kind == .configuration)
    }
}
