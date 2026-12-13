import Foundation
import LaraswiftDatabase
import LaraswiftModels

/// A team. A user can belong to one team (the optional team_id).
public struct Team: Timestamped, Equatable {
    public var id: Int?
    public var name: String
    public var createdAt: Date?
    public var updatedAt: Date?

    public init(id: Int? = nil, name: String, createdAt: Date? = nil, updatedAt: Date? = nil) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

/// A user of the example app. The columns are the snake_case form of the property names.
public struct User: Timestamped, Equatable {
    public var id: Int?
    public var name: String
    public var email: String
    public var passwordHash: String
    public var teamId: Int?
    public var createdAt: Date?
    public var updatedAt: Date?

    public init(
        id: Int? = nil,
        name: String,
        email: String,
        passwordHash: String,
        teamId: Int? = nil,
        createdAt: Date? = nil,
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.email = email
        self.passwordHash = passwordHash
        self.teamId = teamId
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    /// The posts of this user (a hasMany relation, loaded on request).
    public func posts(_ db: Database) async throws -> [Post] {
        try await hasMany(Post.self, foreignKey: "user_id", db)
    }
}

/// A post of a user.
public struct Post: Timestamped, Equatable {
    public var id: Int?
    public var userId: Int
    public var title: String
    public var body: String
    public var createdAt: Date?
    public var updatedAt: Date?

    public init(
        id: Int? = nil,
        userId: Int,
        title: String,
        body: String,
        createdAt: Date? = nil,
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.userId = userId
        self.title = title
        self.body = body
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    /// The author of this post (a belongsTo relation, loaded on request).
    public func author(_ db: Database) async throws -> User? {
        try await belongsTo(User.self, foreignKey: "user_id", db)
    }
}
