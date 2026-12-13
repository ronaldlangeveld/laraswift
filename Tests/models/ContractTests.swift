// Contract tests for models. Turn each disabled ("todo") test into a real one before you implement.

import Testing
@testable import LaraswiftModels

@Suite("models.table")
struct TableContract {
    @Test("returns the plural snake_case of the type name: User → users, BlogPost → blog_posts, Category → categories, Box → boxes", .disabled("todo"))
    func returnsThePluralSnakeCaseOfTheTypeNameUserUsersBlogpostBlogP() async throws {}

    @Test("a model can declare its own static table", .disabled("todo"))
    func aModelCanDeclareItsOwnStaticTable() async throws {}
}

@Suite("models.modelQuery")
struct ModelQueryContract {
    @Test("returns db.table(table)", .disabled("todo"))
    func returnsDbTableTable() async throws {}
}

@Suite("models.all")
struct AllContract {
    @Test("returns an empty list for an empty table", .disabled("todo"))
    func returnsAnEmptyListForAnEmptyTable() async throws {}
}

@Suite("models.find")
struct FindContract {
    @Test("returns nil for an unknown id", .disabled("todo"))
    func returnsNilForAnUnknownId() async throws {}
}

@Suite("models.findOrFail")
struct FindOrFailContract {
    @Test("throws HTTPError 404 with \"No query results for model User 7.\" (the type name and the id) for an unknown id", .disabled("todo"))
    func throwsHttperror404WithNoQueryResultsForModelUser7TheTypeName() async throws {}
}

@Suite("models.create")
struct CreateContract {
    @Test("works as save on a copy and returns the copy", .disabled("todo"))
    func worksAsSaveOnACopyAndReturnsTheCopy() async throws {}
}

@Suite("models.save")
struct SaveContract {
    @Test("inserts every column except id when id is nil, and sets id from RETURNING \"id\"", .disabled("todo"))
    func insertsEveryColumnExceptIdWhenIdIsNilAndSetsIdFromReturningI() async throws {}

    @Test("updates every column except id by id when id is set", .disabled("todo"))
    func updatesEveryColumnExceptIdByIdWhenIdIsSet() async throws {}

    @Test("for a Timestamped model sets updatedAt to db.clock.now(), and createdAt too on insert when it is nil", .disabled("todo"))
    func forATimestampedModelSetsUpdatedatToDbClockNowAndCreatedatToo() async throws {}

    @Test("throws DatabaseError (kind query, \"No row with id 7 in users.\") when an update changes no row", .disabled("todo"))
    func throwsDatabaseerrorKindQueryNoRowWithId7InUsersWhenAnUpdateC() async throws {}
}

@Suite("models.modelDelete")
struct ModelDeleteContract {
    @Test("deletes the row with this id", .disabled("todo"))
    func deletesTheRowWithThisId() async throws {}

    @Test("does nothing when id is nil", .disabled("todo"))
    func doesNothingWhenIdIsNil() async throws {}
}

@Suite("models.hasMany")
struct HasManyContract {
    @Test("returns the C rows whose foreignKey equals id, in id order", .disabled("todo"))
    func returnsTheCRowsWhoseForeignkeyEqualsIdInIdOrder() async throws {}

    @Test("returns an empty list when id is nil, without a query", .disabled("todo"))
    func returnsAnEmptyListWhenIdIsNilWithoutAQuery() async throws {}
}

@Suite("models.belongsTo")
struct BelongsToContract {
    @Test("reads the foreignKey column of this model and finds the P with that id", .disabled("todo"))
    func readsTheForeignkeyColumnOfThisModelAndFindsThePWithThatId() async throws {}

    @Test("returns nil without a query when the foreign key is null", .disabled("todo"))
    func returnsNilWithoutAQueryWhenTheForeignKeyIsNull() async throws {}
}

@Suite("models.loadHasMany")
struct LoadHasManyContract {
    @Test("runs one query with whereIn on the parent ids", .disabled("todo"))
    func runsOneQueryWithWhereinOnTheParentIds() async throws {}

    @Test("returns an entry for every parent id; it is empty when the parent has no child", .disabled("todo"))
    func returnsAnEntryForEveryParentIdItIsEmptyWhenTheParentHasNoChi() async throws {}

    @Test("runs no query for an empty list", .disabled("todo"))
    func runsNoQueryForAnEmptyList() async throws {}
}

@Suite("models.loadBelongsTo")
struct LoadBelongsToContract {
    @Test("runs one query with whereIn on the distinct foreign keys and returns the parents by id", .disabled("todo"))
    func runsOneQueryWithWhereinOnTheDistinctForeignKeysAndReturnsThe() async throws {}

    @Test("runs no query when no child has a foreign key", .disabled("todo"))
    func runsNoQueryWhenNoChildHasAForeignKey() async throws {}
}

@Suite("models invariants")
struct Invariants {
    @Test("Relations are never loaded by a hidden query: only hasMany, belongsTo, loadHasMany and loadBelongsTo run relation queries.", .disabled("todo"))
    func relationsAreNeverLoadedByAHiddenQueryOnlyHasmanyBelongstoLoa() async throws {}
}
