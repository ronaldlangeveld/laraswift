// Regression tests for R-003: the loaders run one query for each 10,000 keys and merge the results.

import Foundation
import Testing
import LaraswiftDatabase
import LaraswiftSql
@testable import LaraswiftModels

@Suite("models.loaderChunks")
struct LoaderChunkTests {
    @Test("loadBelongsTo with 25,000 keys runs 3 queries of at most 10,000 binds and merges the parents")
    func belongsToChunks() async throws {
        let (db, driver) = makeDB(.postgres, rows: [
            [userRow(1, "first")],
            [userRow(10_001, "second")],
            [userRow(25_000, "third")],
        ])
        let posts = (1...25_000).map { Post(id: $0, userId: $0, title: "p") }
        let parents = try await Post.loadBelongsTo(User.self, foreignKey: "user_id", for: posts, db)
        #expect(driver.calls.count == 3)
        #expect(driver.calls.map { $0.bindings.count } == [10_000, 10_000, 5_000])
        #expect(driver.calls[1].bindings.first == .int(10_001))
        #expect(parents == [1: User(id: 1, name: "first"), 10_001: User(id: 10_001, name: "second"), 25_000: User(id: 25_000, name: "third")])
    }

    @Test("loadHasMany with 25,000 keys runs 3 queries and keeps the id order of each parent")
    func hasManyChunks() async throws {
        let (db, driver) = makeDB(.postgres, rows: [
            [postRow(1, userId: 1, "a"), postRow(5, userId: 1, "b")],
            [postRow(2, userId: 10_001, "c")],
            [postRow(3, userId: 25_000, "d")],
        ])
        let parents = (1...25_000).map { User(id: $0, name: "u") }
        let grouped = try await User.loadHasMany(Post.self, foreignKey: "user_id", for: parents, db)
        #expect(driver.calls.count == 3)
        #expect(driver.calls.map { $0.bindings.count } == [10_000, 10_000, 5_000])
        #expect(grouped.count == 25_000)
        #expect(grouped[1]?.map(\.id) == [1, 5])
        #expect(grouped[10_001]?.map(\.id) == [2])
        #expect(grouped[25_000]?.map(\.id) == [3])
        #expect(grouped[2] == [])
    }

    @Test("exactly 10,000 keys run one query")
    func oneChunk() async throws {
        let (db, driver) = makeDB(.sqlite, rows: [[]])
        let posts = (1...10_000).map { Post(id: $0, userId: $0, title: "p") }
        _ = try await Post.loadBelongsTo(User.self, foreignKey: "user_id", for: posts, db)
        #expect(driver.calls.count == 1)
    }
}
