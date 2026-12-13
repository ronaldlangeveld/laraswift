// Regression tests for the review findings R-002 (untyped string), R-007 (microsecond), R-008 (NaN decimal)
// and R-012 (IPv6 host). The tests with a database run only when DATABASE_TEST_URL is set.

import Foundation
import LaraswiftDatabase
import LaraswiftSql
import Logging
import PostgresNIO
import Testing
@testable import LaraswiftPostgresDriver

private let fixLogger = Logger(label: "laraswift.postgres-driver.fix-tests", factory: { _ in SwiftLogNoOpLogHandler() })
private let fixURL = ProcessInfo.processInfo.environment["DATABASE_TEST_URL"]
private let ipv6URL = ProcessInfo.processInfo.environment["DATABASE_TEST_URL_IPV6"]

private func withFixDriver<T: Sendable>(url: String? = nil, _ body: (PostgresDriver) async throws -> T) async throws -> T {
    let driver = try PostgresDriver(url: url ?? fixURL ?? "", poolSize: 2, logger: fixLogger)
    let runner = Task { try await driver.run() }
    let result: T
    do {
        result = try await body(driver)
    } catch {
        runner.cancel()
        try? await runner.value
        throw error
    }
    runner.cancel()
    try await runner.value
    return result
}

/// The whole microseconds since 1970-01-01 of a date, rounded once from its stored reference-date seconds.
private func microseconds(_ date: Date) -> Int64 {
    (TimestampMicros(date)?.microseconds ?? 0) + 946_684_800_000_000
}

// MARK: R-002

@Suite("postgres-driver.fix.untypedString")
struct UntypedStringFix {
    @Test("a string binding has the type OID 0 in text format")
    func stringBindingMetadata() throws {
        var expected = PostgresBindings()
        expected.append(UntypedText(text: "1"))
        #expect(try PostgresMapping.bindings([.string("1")]) == expected)
        #expect(UntypedText.psqlType.rawValue == 0)
        #expect(UntypedText.psqlFormat == .text)
    }

    @Test("the server infers the type: \"1\" against bigint, a string against text, empty and Unicode strings", .enabled(if: fixURL != nil))
    func serverInfersTheType() async throws {
        try await withFixDriver { driver in
            try await driver.withConnection { connection in
                let one = try await connection.query("SELECT 1 AS one WHERE $1 = 1::bigint", [.string("1")])
                #expect(one.count == 1)
                let none = try await connection.query("SELECT 1 AS one WHERE $1 = 2::bigint", [.string("1")])
                #expect(none.isEmpty)

                let name = "lsw_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12).lowercased()
                _ = try await connection.execute("CREATE TABLE \(name) (id BIGSERIAL PRIMARY KEY, email TEXT, score INT)", [])
                do {
                    _ = try await connection.execute("INSERT INTO \(name) (email, score) VALUES ($1, $2)", [.string("a@b.c"), .string("7")])
                    let byId = try await connection.query("SELECT email FROM \(name) WHERE id = $1", [.string("1")])
                    #expect(byId.first?.value("email") == .string("a@b.c"))
                    let byEmail = try await connection.query("SELECT id FROM \(name) WHERE email = $1", [.string("a@b.c")])
                    #expect(byEmail.first?.value("id") == .int(1))
                    let byScore = try await connection.query("SELECT id FROM \(name) WHERE score = $1", [.string("7")])
                    #expect(byScore.count == 1)
                } catch {
                    _ = try? await connection.execute("DROP TABLE IF EXISTS \(name)", [])
                    throw error
                }
                _ = try await connection.execute("DROP TABLE IF EXISTS \(name)", [])

                for text in ["", "héllo wörld", "日本語 \u{1F600}", "it's \"quoted\"", "a\\b"] {
                    let back = try await connection.query("SELECT $1::text AS t", [.string(text)])
                    #expect(back.first?.value("t") == .string(text))
                }
            }
        }
    }
}

// MARK: R-007

@Suite("postgres-driver.fix.dateMicroseconds")
struct DateMicrosecondsFix {
    @Test("a date is bound as whole microseconds since 2000-01-01, rounded")
    func dateBindingIsRounded() throws {
        var expected = PostgresBindings()
        expected.append(TimestampMicros(Date(timeIntervalSinceReferenceDate: -31_622_398.999_999_6))!)
        // 1_000_000 microseconds after the epoch, in the format PostgresNIO would write for the same value.
        #expect(TimestampMicros(Date(timeIntervalSinceReferenceDate: -31_622_398.999_999_6))?.microseconds == 1_000_000)
        #expect(TimestampMicros(Date(timeIntervalSinceReferenceDate: -31_622_398.999_999_4))?.microseconds == 1_000_001)
        #expect(TimestampMicros(Date(timeIntervalSinceReferenceDate: -31_622_400.000_001))?.microseconds == -1)
        #expect(try PostgresMapping.bindings([.date(Date(timeIntervalSinceReferenceDate: -31_622_398.999_999_6))]) == expected)
    }

    @Test("a date that is NaN or out of range throws SQLError.encoding")
    func badDatesThrow() {
        for date in [Date(timeIntervalSince1970: .nan), Date(timeIntervalSince1970: .infinity), Date.distantFuture.addingTimeInterval(1e20)] {
            #expect(throws: SQLError.self) { _ = try PostgresMapping.bindings([.date(date)]) }
        }
    }

    @Test("R-024: the decode of a timestamp gives back the exact microsecond of the encode, without a database")
    func decodeKeepsTheMicrosecond() {
        var samples: [Int64] = [2_922_762_755_590_840, 3_096_435_867_048_453, 2_330_066_803_160_237, 3_001_718_229_307_923, 946_684_800_000_001]
        var generator = SystemRandomNumberGenerator()
        for _ in 0..<20_000 {
            samples.append(Int64.random(in: -2_000_000_000_000_000...4_000_000_000_000_000, using: &generator))
        }
        var mismatches = 0
        for micros in samples {
            // The Date that holds micros since 1970, as the app makes it.
            let date = Date(timeIntervalSince1970: Double(micros) / 1_000_000)
            let wire = TimestampMicros(date)!.microseconds
            let back = PostgresMapping.date(postgresMicroseconds: wire)
            if microseconds(back) != micros || back != date { mismatches += 1 }
        }
        #expect(mismatches == 0, "\(mismatches) of \(samples.count) dates are not exact")
    }

    @Test("R-024: a count of microseconds that overflows when it moves to 1970 (infinity) gives a far date and does not trap")
    func decodeOverflow() {
        #expect(PostgresMapping.date(postgresMicroseconds: Int64.max) > Date.distantFuture)
        #expect(PostgresMapping.date(postgresMicroseconds: Int64.min) < Date.distantPast)
        #expect(PostgresMapping.date(postgresMicroseconds: 0) == Date(timeIntervalSince1970: 946_684_800))
        #expect(PostgresMapping.date(postgresMicroseconds: -946_684_800_000_000) == Date(timeIntervalSince1970: 0))
    }

    @Test("R-024: a date keeps its microsecond through Postgres over a wide range: 3,000 random dates from the years 1907 to 2033, and 1,000 far dates", .enabled(if: fixURL != nil))
    func wideRangeRoundTrip() async throws {
        var generator = SystemRandomNumberGenerator()
        // A Date holds every microsecond only below 2^31 seconds (about 68 years from 1970): the spacing
        // of a Double of seconds is 0.5 us there, and the conversion between the two epochs rounds again.
        let exact = (0..<3_000).map { _ in Int64.random(in: -2_000_000_000_000_000...2_000_000_000_000_000, using: &generator) }
        let far = (0..<1_000).map { _ in Int64.random(in: -60_000_000_000_000_000...60_000_000_000_000_000, using: &generator) }
        let (exactMismatches, farMismatches) = try await withFixDriver { driver in
            try await driver.withConnection { connection in
                var exactMismatches: [String] = []
                var farMismatches: [String] = []
                for (list, isExact) in [(exact, true), (far, false)] {
                    for micros in list {
                        let date = Date(timeIntervalSince1970: Double(micros) / 1_000_000)
                        let rows = try await connection.query("SELECT $1::timestamptz AS d", [.date(date)])
                        guard case .date(let back)? = rows.first?.value("d") else {
                            exactMismatches.append("\(micros): no date")
                            continue
                        }
                        if isExact {
                            if microseconds(back) != micros { exactMismatches.append("\(micros) -> \(microseconds(back))") }
                        } else if abs(back.timeIntervalSince(date)) > 0.00002 {
                            // Far from 1970 a Date cannot hold every microsecond: it differs by a few ulp at most.
                            farMismatches.append("\(micros) -> \(microseconds(back))")
                        }
                    }
                }
                return (exactMismatches, farMismatches)
            }
        }
        #expect(exactMismatches.isEmpty, "\(exactMismatches.count) mismatches, for example \(exactMismatches.prefix(5))")
        #expect(farMismatches.isEmpty, "\(farMismatches.count) far dates are more than 20 us off, for example \(farMismatches.prefix(5))")
    }

    @Test("a date keeps its microsecond through Postgres: 308 dates, 300 of them random", .enabled(if: fixURL != nil))
    func dateRoundTrip() async throws {
        var samples: [Int64] = [
                1, 999_999, 1_700_000_000_000_001, 1_700_000_000_123_457, -1, -999_999,
            -1_000_000_000_000_001, 946_684_800_000_001,
        ]
        var generator = SystemRandomNumberGenerator()
        for _ in 0..<300 {
            samples.append(Int64.random(in: -2_000_000_000_000_000...4_000_000_000_000_000, using: &generator))
        }
        let all = samples
        let mismatches = try await withFixDriver { driver in
            try await driver.withConnection { connection in
                var mismatches: [String] = []
                for micros in all {
                    let date = Date(timeIntervalSince1970: Double(micros) / 1_000_000)
                    let rows = try await connection.query("SELECT $1::timestamptz AS d", [.date(date)])
                    guard case .date(let back)? = rows.first?.value("d") else {
                        mismatches.append("\(micros): no date")
                        continue
                    }
                    if microseconds(back) != micros { mismatches.append("\(micros) -> \(microseconds(back))") }
                }
                return mismatches
            }
        }
        #expect(mismatches.isEmpty, "\(mismatches.count) mismatches, for example \(mismatches.prefix(5))")
    }
}

// MARK: R-008

@Suite("postgres-driver.fix.nanDecimal")
struct NanDecimalFix {
    @Test("a NaN decimal binding throws SQLError.encoding and does not stop the process")
    func nanThrows() {
        #expect(throws: SQLError.self) { _ = try PostgresMapping.bindings([.int(1), .decimal(Decimal.nan)]) }
        do {
            _ = try PostgresMapping.bindings([.decimal(Decimal.nan)])
            Issue.record("expected an error")
        } catch let error as SQLError {
            guard case .encoding = error else {
                Issue.record("expected SQLError.encoding, got \(error)")
                return
            }
        } catch {
            Issue.record("expected SQLError, got \(error)")
        }
        // Finite decimals still bind.
        #expect(throws: Never.self) { _ = try PostgresMapping.bindings([.decimal(Decimal(string: "-12.50")!), .decimal(0)]) }
    }

    @Test("a NaN decimal on a real connection throws, and the connection is still usable", .enabled(if: fixURL != nil))
    func nanOnConnection() async throws {
        try await withFixDriver { driver in
            try await driver.withConnection { connection in
                await #expect(throws: SQLError.self) {
                    _ = try await connection.query("SELECT $1::numeric AS n", [.decimal(Decimal(1) / Decimal(0))])
                }
                let rows = try await connection.query("SELECT $1::numeric AS n", [.decimal(Decimal(string: "12.50")!)])
                #expect(rows.first?.value("n") == .decimal(Decimal(string: "12.50")!))
            }
        }
    }
}

// MARK: R-012

@Suite("postgres-driver.fix.ipv6")
struct IPv6Fix {
    @Test("an IPv6 host loses its brackets")
    func bracketsAreRemoved() throws {
        let url = try PostgresURL.parse("postgres://u:p@[::1]:5433/db")
        #expect(url.host == "::1")
        #expect(url.port == 5433)
        #expect(try PostgresURL.parse("postgres://u@[2001:db8::7]/db").host == "2001:db8::7")
        #expect(try PostgresURL.parse("postgres://u@[fe80::1%25en0]/db").host == "fe80::1%en0")
        #expect(try PostgresURL.parse("postgres://u@db.example.com/db").host == "db.example.com")
    }

    @Test("an empty bracket host is a configuration error")
    func emptyBrackets() {
        #expect(throws: DatabaseError.self) { _ = try PostgresURL.parse("postgres://u@[]/db") }
    }

    @Test("a connection over an IPv6 literal works (needs DATABASE_TEST_URL_IPV6 with a [::1] host)", .enabled(if: ipv6URL != nil))
    func connectOverIPv6() async throws {
        try await withFixDriver(url: ipv6URL) { driver in
            let rows = try await driver.withConnection { try await $0.query("SELECT 1 AS one", []) }
            #expect(rows.first?.value("one") == .int(1))
        }
    }
}
