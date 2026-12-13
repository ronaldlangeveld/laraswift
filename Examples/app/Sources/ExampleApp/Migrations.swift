import LaraswiftMigrations
import LaraswiftSchema

/// Creates the teams table.
struct CreateTeamsTable: Migration {
    var name: String { "2026_12_13_000001_create_teams_table" }

    func up(_ schema: Schema) async throws {
        try await schema.create("teams") { table in
            table.id()
            table.string("name")
            table.timestamps()
        }
    }
}

/// Creates the users table. The team is optional.
struct CreateUsersTable: Migration {
    var name: String { "2026_12_13_000002_create_users_table" }

    func up(_ schema: Schema) async throws {
        try await schema.create("users") { table in
            table.id()
            table.string("name")
            table.string("email").unique()
            table.string("password_hash")
            table.timestamps()
            // The foreign key comes last: on SQLite, a column that follows a foreign key gives a syntax error.
            table.foreignId("team_id").nullable().constrained("teams").onDelete(.setNull)
        }
    }
}

/// Creates the posts table. Deleting a user deletes the posts of the user.
struct CreatePostsTable: Migration {
    var name: String { "2026_12_13_000003_create_posts_table" }

    func up(_ schema: Schema) async throws {
        try await schema.create("posts") { table in
            table.id()
            table.string("title")
            table.text("body")
            table.timestamps()
            // The foreign key comes last: on SQLite, a column that follows a foreign key gives a syntax error.
            table.foreignId("user_id").constrained("users").onDelete(.cascade)
        }
    }
}

extension ExampleApp {
    /// The migrations of the example app. Pass them to `DatabasePackage(migrations:)`.
    public static var migrations: [any Migration] {
        [CreateTeamsTable(), CreateUsersTable(), CreatePostsTable()]
    }
}
