// Contract tests for postgres-driver. Turn each disabled ("todo") test into a real one before you implement.

import Testing
@testable import LaraswiftPostgresDriver

@Suite("postgres-driver.makePostgres")
struct MakePostgresContract {
    @Test("accepts postgres:// and postgresql:// URLs with user, password (percent-decoded), host, port (default 5432) and the database name as the path", .disabled("todo"))
    func acceptsPostgresAndPostgresqlUrlsWithUserPasswordPercentDecod() async throws {}

    @Test("reads the sslmode query value: disable (default), require or verify-full", .disabled("todo"))
    func readsTheSslmodeQueryValueDisableDefaultRequireOrVerifyFull() async throws {}

    @Test("throws DatabaseError (kind configuration) for another scheme, a missing host, user or database, a bad port, an unknown sslmode or a poolSize below 1", .disabled("todo"))
    func throwsDatabaseerrorKindConfigurationForAnotherSchemeAMissing() async throws {}

    @Test("does not connect", .disabled("todo"))
    func doesNotConnect() async throws {}
}

@Suite("postgres-driver.pgDialect")
struct PgDialectContract {
    @Test("returns .postgres", .disabled("todo"))
    func returnsPostgres() async throws {}
}

@Suite("postgres-driver.pgRun")
struct PgRunContract {
    @Test("runs the pool until the task is cancelled, then closes the connections", .disabled("todo"))
    func runsThePoolUntilTheTaskIsCancelledThenClosesTheConnections() async throws {}

    @Test("withConnection works only while run() is active", .disabled("todo"))
    func withconnectionWorksOnlyWhileRunIsActive() async throws {}
}

@Suite("postgres-driver.pgWithConnection")
struct PgWithConnectionContract {
    @Test("gives the body one connection and returns it to the pool afterwards, also when the body throws", .disabled("todo"))
    func givesTheBodyOneConnectionAndReturnsItToThePoolAfterwardsAlso() async throws {}

    @Test("binds int as int8, double as float8, string as text, bool, date as timestamptz, uuid, decimal as numeric, bytes as bytea, json as jsonb and null as NULL", .disabled("todo"))
    func bindsIntAsInt8DoubleAsFloat8StringAsTextBoolDateAsTimestampt() async throws {}

    @Test("reads int2/int4/int8 as .int, float4/float8 as .double, numeric as .decimal, text/varchar/char/name as .string, bool, timestamp/timestamptz/date as .date, uuid, bytea as .bytes, json/jsonb as .json, and any other type as .string", .disabled("todo"))
    func readsInt2Int4Int8AsIntFloat4Float8AsDoubleNumericAsDecimalTe() async throws {}

    @Test("throws DatabaseError with kind connection when it cannot connect, constraint for SQLSTATE class 23, and query for other server errors, with the server message and the SQL", .disabled("todo"))
    func throwsDatabaseerrorWithKindConnectionWhenItCannotConnectCons() async throws {}
}
