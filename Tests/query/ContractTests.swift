// Contract tests for query. Turn each disabled ("todo") test into a real one before you implement.

import Testing
@testable import LaraswiftQuery

@Suite("query.table")
struct TableContract {
    @Test("returns a query that selects * from the table", .disabled("todo"))
    func returnsAQueryThatSelectsFromTheTable() async throws {}
}

@Suite("query.select")
struct SelectContract {
    @Test("replaces the column list; each column is quoted with the dialect", .disabled("todo"))
    func replacesTheColumnListEachColumnIsQuotedWithTheDialect() async throws {}
}

@Suite("query.selectRaw")
struct SelectRawContract {
    @Test("adds the expression unchanged after the other columns (for example \"count(*) as total\")", .disabled("todo"))
    func addsTheExpressionUnchangedAfterTheOtherColumnsForExampleCoun() async throws {}
}

@Suite("query.whereEquals")
struct WhereEqualsContract {
    @Test("adds \"column\" = ? joined with AND", .disabled("todo"))
    func addsColumnJoinedWithAnd() async throws {}

    @Test("adds \"column\" IS NULL when value is nil", .disabled("todo"))
    func addsColumnIsNullWhenValueIsNil() async throws {}
}

@Suite("query.whereOperator")
struct WhereOperatorContract {
    @Test("accepts the operators =, !=, <>, <, <=, >, >=, like and not like (any case)", .disabled("todo"))
    func acceptsTheOperatorsLikeAndNotLikeAnyCase() async throws {}

    @Test("an unknown operator makes the query throw DatabaseError (kind query) when it runs", .disabled("todo"))
    func anUnknownOperatorMakesTheQueryThrowDatabaseerrorKindQueryWhe() async throws {}
}

@Suite("query.orWhereEquals")
struct OrWhereEqualsContract {
    @Test("joins the condition with OR", .disabled("todo"))
    func joinsTheConditionWithOr() async throws {}
}

@Suite("query.orWhereOperator")
struct OrWhereOperatorContract {
    @Test("joins the condition with OR", .disabled("todo"))
    func joinsTheConditionWithOr() async throws {}
}

@Suite("query.whereGroup")
struct WhereGroupContract {
    @Test("puts the conditions that the closure adds in parentheses, joined with AND", .disabled("todo"))
    func putsTheConditionsThatTheClosureAddsInParenthesesJoinedWithAn() async throws {}

    @Test("adds nothing when the closure adds no condition", .disabled("todo"))
    func addsNothingWhenTheClosureAddsNoCondition() async throws {}
}

@Suite("query.orWhereGroup")
struct OrWhereGroupContract {
    @Test("joins the group with OR", .disabled("todo"))
    func joinsTheGroupWithOr() async throws {}
}

@Suite("query.whereIn")
struct WhereInContract {
    @Test("adds one binding for each value", .disabled("todo"))
    func addsOneBindingForEachValue() async throws {}

    @Test("an empty list matches no row (0 = 1)", .disabled("todo"))
    func anEmptyListMatchesNoRow01() async throws {}
}

@Suite("query.whereNotIn")
struct WhereNotInContract {
    @Test("an empty list matches every row", .disabled("todo"))
    func anEmptyListMatchesEveryRow() async throws {}
}

@Suite("query.whereNull")
struct WhereNullContract {
    @Test("joins with AND", .disabled("todo"))
    func joinsWithAnd() async throws {}
}

@Suite("query.whereNotNull")
struct WhereNotNullContract {
    @Test("joins with AND", .disabled("todo"))
    func joinsWithAnd() async throws {}
}

@Suite("query.whereBetween")
struct WhereBetweenContract {
    @Test("includes both ends", .disabled("todo"))
    func includesBothEnds() async throws {}
}

@Suite("query.join")
struct JoinContract {
    @Test("adds INNER JOIN \"table\" ON \"first\" op \"second\"", .disabled("todo"))
    func addsInnerJoinTableOnFirstOpSecond() async throws {}

    @Test("accepts the same operators as where", .disabled("todo"))
    func acceptsTheSameOperatorsAsWhere() async throws {}
}

@Suite("query.leftJoin")
struct LeftJoinContract {
    @Test("adds LEFT JOIN \"table\" ON \"first\" op \"second\"", .disabled("todo"))
    func addsLeftJoinTableOnFirstOpSecond() async throws {}
}

@Suite("query.orderBy")
struct OrderByContract {
    @Test("adds the columns in call order", .disabled("todo"))
    func addsTheColumnsInCallOrder() async throws {}
}

@Suite("query.groupBy")
struct GroupByContract {
    @Test("adds the columns in call order", .disabled("todo"))
    func addsTheColumnsInCallOrder() async throws {}
}

@Suite("query.having")
struct HavingContract {
    @Test("joins HAVING conditions with AND", .disabled("todo"))
    func joinsHavingConditionsWithAnd() async throws {}
}

@Suite("query.limit")
struct LimitContract {
    @Test("replaces an earlier limit", .disabled("todo"))
    func replacesAnEarlierLimit() async throws {}
}

@Suite("query.offset")
struct OffsetContract {
    @Test("replaces an earlier offset", .disabled("todo"))
    func replacesAnEarlierOffset() async throws {}
}

@Suite("query.toSQL")
struct ToSQLContract {
    @Test("writes SELECT columns FROM table, joins, WHERE, GROUP BY, HAVING, ORDER BY, LIMIT and OFFSET in this order", .disabled("todo"))
    func writesSelectColumnsFromTableJoinsWhereGroupByHavingOrderByLi() async throws {}

    @Test("quotes every name with the dialect and puts every value in bindings", .disabled("todo"))
    func quotesEveryNameWithTheDialectAndPutsEveryValueInBindings() async throws {}
}

@Suite("query.get")
struct GetContract {
    @Test("returns the rows in result order", .disabled("todo"))
    func returnsTheRowsInResultOrder() async throws {}
}

@Suite("query.first")
struct FirstContract {
    @Test("returns nil when there is no row", .disabled("todo"))
    func returnsNilWhenThereIsNoRow() async throws {}
}

@Suite("query.find")
struct FindContract {
    @Test("adds \"id\" = id and LIMIT 1", .disabled("todo"))
    func addsIdIdAndLimit1() async throws {}

    @Test("returns nil for an unknown id", .disabled("todo"))
    func returnsNilForAnUnknownId() async throws {}
}

@Suite("query.rowsQuery")
struct RowsQueryContract {
    @Test("returns the rows in result order", .disabled("todo"))
    func returnsTheRowsInResultOrder() async throws {}
}

@Suite("query.value")
struct ValueContract {
    @Test("returns nil when there is no row", .disabled("todo"))
    func returnsNilWhenThereIsNoRow() async throws {}
}

@Suite("query.pluck")
struct PluckContract {
    @Test("returns the values in result order", .disabled("todo"))
    func returnsTheValuesInResultOrder() async throws {}
}

@Suite("query.count")
struct CountContract {
    @Test("runs SELECT count(*) with the same conditions and ignores the limit, offset and order", .disabled("todo"))
    func runsSelectCountWithTheSameConditionsAndIgnoresTheLimitOffset() async throws {}
}

@Suite("query.exists")
struct ExistsContract {
    @Test("returns true when at least one row matches", .disabled("todo"))
    func returnsTrueWhenAtLeastOneRowMatches() async throws {}
}

@Suite("query.min")
struct MinContract {
    @Test("returns nil when no row matches", .disabled("todo"))
    func returnsNilWhenNoRowMatches() async throws {}
}

@Suite("query.max")
struct MaxContract {
    @Test("returns nil when no row matches", .disabled("todo"))
    func returnsNilWhenNoRowMatches() async throws {}
}

@Suite("query.sum")
struct SumContract {
    @Test("returns nil when no row matches", .disabled("todo"))
    func returnsNilWhenNoRowMatches() async throws {}
}

@Suite("query.avg")
struct AvgContract {
    @Test("returns nil when no row matches", .disabled("todo"))
    func returnsNilWhenNoRowMatches() async throws {}

    @Test("converts an int or decimal result to Double", .disabled("todo"))
    func convertsAnIntOrDecimalResultToDouble() async throws {}
}

@Suite("query.insert")
struct InsertContract {
    @Test("writes the columns in name order", .disabled("todo"))
    func writesTheColumnsInNameOrder() async throws {}

    @Test("a nil value inserts NULL", .disabled("todo"))
    func aNilValueInsertsNull() async throws {}
}

@Suite("query.insertRows")
struct InsertRowsContract {
    @Test("writes one INSERT with one VALUES group for each row", .disabled("todo"))
    func writesOneInsertWithOneValuesGroupForEachRow() async throws {}

    @Test("does nothing for an empty list", .disabled("todo"))
    func doesNothingForAnEmptyList() async throws {}

    @Test("throws DatabaseError (kind query) when the rows have different keys", .disabled("todo"))
    func throwsDatabaseerrorKindQueryWhenTheRowsHaveDifferentKeys() async throws {}
}

@Suite("query.insertGetId")
struct InsertGetIdContract {
    @Test("uses RETURNING \"id\" on both dialects", .disabled("todo"))
    func usesReturningIdOnBothDialects() async throws {}
}

@Suite("query.update")
struct UpdateContract {
    @Test("applies the where conditions and returns the changed row count", .disabled("todo"))
    func appliesTheWhereConditionsAndReturnsTheChangedRowCount() async throws {}

    @Test("a nil value sets NULL", .disabled("todo"))
    func aNilValueSetsNull() async throws {}
}

@Suite("query.delete")
struct DeleteContract {
    @Test("applies the where conditions and returns the deleted row count", .disabled("todo"))
    func appliesTheWhereConditionsAndReturnsTheDeletedRowCount() async throws {}

    @Test("without a condition deletes every row", .disabled("todo"))
    func withoutAConditionDeletesEveryRow() async throws {}
}

@Suite("query.upsert")
struct UpsertContract {
    @Test("writes INSERT … ON CONFLICT (uniqueBy) DO UPDATE SET column = excluded.column for each update column (the same SQL on both dialects)", .disabled("todo"))
    func writesInsertOnConflictUniquebyDoUpdateSetColumnExcludedColum() async throws {}

    @Test("returns the affected row count", .disabled("todo"))
    func returnsTheAffectedRowCount() async throws {}
}

@Suite("query.increment")
struct IncrementContract {
    @Test("sets column = column + amount on the matching rows and returns the changed row count", .disabled("todo"))
    func setsColumnColumnAmountOnTheMatchingRowsAndReturnsTheChangedR() async throws {}
}

@Suite("query.decrement")
struct DecrementContract {
    @Test("sets column = column - amount on the matching rows", .disabled("todo"))
    func setsColumnColumnAmountOnTheMatchingRows() async throws {}
}

@Suite("query.paginate")
struct PaginateContract {
    @Test("reads the page from the request's page query value; a missing, invalid or smaller value than 1 gives page 1", .disabled("todo"))
    func readsThePageFromTheRequestSPageQueryValueAMissingInvalidOrSm() async throws {}

    @Test("runs count() for the total and the query with LIMIT perPage and OFFSET (page - 1) * perPage", .disabled("todo"))
    func runsCountForTheTotalAndTheQueryWithLimitPerpageAndOffsetPage() async throws {}

    @Test("sets path to the request path and query to the other query values, and hasMorePages to page < last page", .disabled("todo"))
    func setsPathToTheRequestPathAndQueryToTheOtherQueryValuesAndHasm() async throws {}
}

@Suite("query.simplePaginate")
struct SimplePaginateContract {
    @Test("fetches perPage + 1 rows to set hasMorePages and returns at most perPage items", .disabled("todo"))
    func fetchesPerpage1RowsToSetHasmorepagesAndReturnsAtMostPerpageI() async throws {}

    @Test("sets total to nil", .disabled("todo"))
    func setsTotalToNil() async throws {}
}

@Suite("query.paginationJSON")
struct PaginationJSONContract {
    @Test("writes current_page, data, first_page_url, from, last_page, last_page_url, links, next_page_url, path, per_page, prev_page_url, to and total, as Laravel does", .disabled("todo"))
    func writesCurrentPageDataFirstPageUrlFromLastPageLastPageUrlLink() async throws {}

    @Test("leaves out last_page, last_page_url and total when total is nil (simplePaginate)", .disabled("todo"))
    func leavesOutLastPageLastPageUrlAndTotalWhenTotalIsNilSimplepagi() async throws {}

    @Test("writes the page URLs as path?page=n with the other query values kept in name order", .disabled("todo"))
    func writesThePageUrlsAsPathPageNWithTheOtherQueryValuesKeptInNam() async throws {}

    @Test("writes links as [{url, label, active}] with « Previous, the page numbers and Next »", .disabled("todo"))
    func writesLinksAsUrlLabelActiveWithPreviousThePageNumbersAndNext() async throws {}
}

@Suite("query invariants")
struct Invariants {
    @Test("Every Query method that returns a Query returns a new value; the receiver does not change.", .disabled("todo"))
    func everyQueryMethodThatReturnsAQueryReturnsANewValueTheReceiver() async throws {}

    @Test("Names are always quoted with the dialect and values are always bindings, so input can never change the SQL structure (except selectRaw, which is for developer text only).", .disabled("todo"))
    func namesAreAlwaysQuotedWithTheDialectAndValuesAreAlwaysBindings() async throws {}
}
