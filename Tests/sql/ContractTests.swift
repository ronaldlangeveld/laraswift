// Contract tests for sql. Turn each disabled ("todo") test into a real one before you implement.

import Testing
@testable import LaraswiftSql

@Suite("sql.sqlValueSelf")
struct SqlValueSelfContract {
    @Test("returns the value unchanged", .disabled("todo"))
    func returnsTheValueUnchanged() async throws {}
}

@Suite("sql.sqlValueInt")
struct SqlValueIntContract {
    @Test("returns .int(value) (the implementation adds the SQLConvertible conformance)", .disabled("todo"))
    func returnsIntValueTheImplementationAddsTheSqlconvertibleConform() async throws {}
}

@Suite("sql.sqlValueString")
struct SqlValueStringContract {
    @Test("returns .string(value)", .disabled("todo"))
    func returnsStringValue() async throws {}
}

@Suite("sql.sqlValueBool")
struct SqlValueBoolContract {
    @Test("returns .bool(value)", .disabled("todo"))
    func returnsBoolValue() async throws {}
}

@Suite("sql.sqlValueDouble")
struct SqlValueDoubleContract {
    @Test("returns .double(value)", .disabled("todo"))
    func returnsDoubleValue() async throws {}
}

@Suite("sql.sqlValueDate")
struct SqlValueDateContract {
    @Test("returns .date(value)", .disabled("todo"))
    func returnsDateValue() async throws {}
}

@Suite("sql.sqlValueUUID")
struct SqlValueUUIDContract {
    @Test("returns .uuid(value)", .disabled("todo"))
    func returnsUuidValue() async throws {}
}

@Suite("sql.sqlValueDecimal")
struct SqlValueDecimalContract {
    @Test("returns .decimal(value)", .disabled("todo"))
    func returnsDecimalValue() async throws {}
}

@Suite("sql.placeholder")
struct PlaceholderContract {
    @Test("returns \"$1\", \"$2\" … for postgres", .disabled("todo"))
    func returns12ForPostgres() async throws {}

    @Test("returns \"?\" for sqlite", .disabled("todo"))
    func returnsForSqlite() async throws {}
}

@Suite("sql.quote")
struct QuoteContract {
    @Test("quotes each dot-separated part with double quotes: users.email → \"users\".\"email\"", .disabled("todo"))
    func quotesEachDotSeparatedPartWithDoubleQuotesUsersEmailUsersEma() async throws {}

    @Test("doubles a double quote inside a name", .disabled("todo"))
    func doublesADoubleQuoteInsideAName() async throws {}

    @Test("leaves * unquoted (users.* → \"users\".*)", .disabled("todo"))
    func leavesUnquotedUsersUsers() async throws {}

    @Test("keeps an alias: \"name as n\" (any case of AS) → \"name\" AS \"n\"", .disabled("todo"))
    func keepsAnAliasNameAsNAnyCaseOfAsNameAsN() async throws {}
}

@Suite("sql.compile")
struct CompileContract {
    @Test("replaces each ? with placeholder(n) in order, but not a ? inside a quoted string or a quoted name", .disabled("todo"))
    func replacesEachWithPlaceholderNInOrderButNotAInsideAQuotedStrin() async throws {}

    @Test("throws SQLError.bindingCount when the number of ? differs from the number of bindings", .disabled("todo"))
    func throwsSqlerrorBindingcountWhenTheNumberOfDiffersFromTheNumbe() async throws {}

    @Test("on sqlite stores values as: date → ISO 8601 UTC text with 6 fraction digits (2026-12-13T10:00:00.000000Z), uuid → lowercase text, decimal → text, bool → int 0 or 1, json → text", .disabled("todo"))
    func onSqliteStoresValuesAsDateIso8601UtcTextWith6FractionDigits2() async throws {}

    @Test("on postgres keeps every value unchanged", .disabled("todo"))
    func onPostgresKeepsEveryValueUnchanged() async throws {}
}

@Suite("sql.beginTransaction")
struct BeginTransactionContract {
    @Test("returns \"BEGIN\" for postgres and \"BEGIN IMMEDIATE\" for sqlite, so a SQLite transaction takes the write lock at once", .disabled("todo"))
    func returnsBeginForPostgresAndBeginImmediateForSqliteSoASqliteTr() async throws {}
}

@Suite("sql.makeRow")
struct MakeRowContract {
    @Test("keeps the columns and values in the given order", .disabled("todo"))
    func keepsTheColumnsAndValuesInTheGivenOrder() async throws {}
}

@Suite("sql.rowColumns")
struct RowColumnsContract {
    @Test("returns the names as the driver gave them", .disabled("todo"))
    func returnsTheNamesAsTheDriverGaveThem() async throws {}
}

@Suite("sql.rowValue")
struct RowValueContract {
    @Test("returns the value of the first column with exactly this name", .disabled("todo"))
    func returnsTheValueOfTheFirstColumnWithExactlyThisName() async throws {}

    @Test("returns nil for an unknown column", .disabled("todo"))
    func returnsNilForAnUnknownColumn() async throws {}
}

@Suite("sql.decodeRow")
struct DecodeRowContract {
    @Test("maps snake_case columns to camelCase properties (created_at → createdAt)", .disabled("todo"))
    func mapsSnakeCaseColumnsToCamelcasePropertiesCreatedAtCreatedat() async throws {}

    @Test("decodes Date from date, from ISO 8601 text with or without fractions, from \"YYYY-MM-DD HH:MM:SS\" and \"YYYY-MM-DD\" text (UTC), and from int or double Unix seconds", .disabled("todo"))
    func decodesDateFromDateFromIso8601TextWithOrWithoutFractionsFrom() async throws {}

    @Test("decodes UUID from uuid or text, Decimal from decimal, text, int or double, Bool from bool or int 0/1, and Int from int", .disabled("todo"))
    func decodesUuidFromUuidOrTextDecimalFromDecimalTextIntOrDoubleBo() async throws {}

    @Test("decodes a nested Decodable, array or dictionary property from json or JSON text", .disabled("todo"))
    func decodesANestedDecodableArrayOrDictionaryPropertyFromJsonOrJs() async throws {}

    @Test("gives nil for an optional property whose column is null or missing, and throws SQLError.decoding(column:message:) for a non-optional one or a value of the wrong kind", .disabled("todo"))
    func givesNilForAnOptionalPropertyWhoseColumnIsNullOrMissingAndTh() async throws {}
}

@Suite("sql.encodeColumns")
struct EncodeColumnsContract {
    @Test("maps camelCase properties to snake_case column names", .disabled("todo"))
    func mapsCamelcasePropertiesToSnakeCaseColumnNames() async throws {}

    @Test("encodes a nil optional property as .null and keeps its column (it does not drop the key)", .disabled("todo"))
    func encodesANilOptionalPropertyAsNullAndKeepsItsColumnItDoesNotD() async throws {}

    @Test("encodes Int and the other integer types as .int, Double and Float as .double, String, Bool, Date, UUID and Decimal as their cases", .disabled("todo"))
    func encodesIntAndTheOtherIntegerTypesAsIntDoubleAndFloatAsDouble() async throws {}

    @Test("encodes a nested struct, array or dictionary as .json with its JSON text", .disabled("todo"))
    func encodesANestedStructArrayOrDictionaryAsJsonWithItsJsonText() async throws {}

    @Test("throws SQLError.encoding when the value is not a keyed container (for example a plain Int)", .disabled("todo"))
    func throwsSqlerrorEncodingWhenTheValueIsNotAKeyedContainerForExa() async throws {}
}

@Suite("sql invariants")
struct Invariants {
    @Test("A Date that compile stores on either dialect and decode reads back equals the original to the microsecond.", .disabled("todo"))
    func aDateThatCompileStoresOnEitherDialectAndDecodeReadsBackEqual() async throws {}

    @Test("compile never changes a ? inside a quoted string literal or a quoted name.", .disabled("todo"))
    func compileNeverChangesAInsideAQuotedStringLiteralOrAQuotedName() async throws {}

    @Test("sql does no I/O.", .disabled("todo"))
    func sqlDoesNoIO() async throws {}
}
