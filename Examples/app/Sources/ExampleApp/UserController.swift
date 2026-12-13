import Foundation
import Laraswift
import LaraswiftDatabase
import LaraswiftDatabaseValidation
import LaraswiftModels
import LaraswiftQuery

/// How many users a page lists.
let usersPerPage = 10

/// The input of a new user, from the form or from JSON.
struct NewUser: Validatable {
    var name: String
    var email: String
    var password: String
    var teamId: Int?

    enum CodingKeys: String, CodingKey {
        case name, email, password
        case teamId = "team_id"
    }

    static var rules: [String: [Rule]] {
        [
            "name": [.required, .string, .max(255)],
            "email": [.required, .email, .max(255), .unique("users", "email")],
            "password": [.required, .string, .min(8), .confirmed],
            "team_id": [.nullable, .integer, .exists("teams", "id")],
        ]
    }
}

/// The public fields of a user, without the password hash.
struct UserResource: Encodable {
    var id: Int
    var name: String
    var email: String
    var teamId: Int?

    enum CodingKeys: String, CodingKey {
        case id, name, email
        case teamId = "team_id"
    }

    init(_ user: User) {
        id = user.id ?? 0
        name = user.name
        email = user.email
        teamId = user.teamId
    }
}

/// A user with the posts that a page shows.
private struct UserRow: Encodable {
    var id: Int
    var name: String
    var email: String
    var invitation: String
    var posts: [PostSummary]
}

private struct PostSummary: Encodable {
    var id: Int
    var title: String
    var url: String
}

/// The data of the users page.
private struct UsersPage: Encodable {
    var users: [UserRow]
    var pagination: PageLinks
    var lastAdded: JSONValue
}

/// The numbers and links that the page needs to move between pages.
private struct PageLinks: Encodable {
    var currentPage: Int
    var lastPage: Int
    var total: Int
    var prevUrl: String?
    var nextUrl: String?
}

/// The data of the post page.
private struct PostPage: Encodable {
    var post: PostDetail
    var author: UserResource
}

private struct PostDetail: Encodable {
    var id: Int
    var title: String
    var body: String
}

/// Validates the input and stores a new user. Fails when the email is already in use.
func createUser(from request: Request) async throws -> User {
    let input = try await request.validate(NewUser.self)
    let hash = await request.services.require(BcryptHasher.self).make(input.password)
    let user = User(name: input.name, email: input.email, passwordHash: hash, teamId: input.teamId)
    do {
        return try await User.create(request.db, user)
    } catch let error as DatabaseError where error.kind == .constraint {
        // Another request took the email between the unique check and the insert.
        throw ValidationError(errors: ["email": ["The email has already been taken."]])
    }
}

/// The HTML pages of the users area.
enum UserController {
    /// GET /users: one page of users, each with their posts (loaded for all users in one query).
    @Sendable static func index(_ request: Request) async throws -> Response {
        let db = request.db
        let (users, page) = try await User.query(db)
            .orderBy("id", .asc)
            .paginate(User.self, perPage: usersPerPage, request: request)
        let posts = try await User.loadHasMany(Post.self, foreignKey: "user_id", for: users, db)
        var rows: [UserRow] = []
        for user in users {
            let id = user.id ?? 0
            rows.append(UserRow(
                id: id,
                name: user.name,
                email: user.email,
                invitation: try request.urls.signedRoute("users.invitation", ["id": String(id)]),
                posts: try (posts[id] ?? []).map {
                    PostSummary(id: $0.id ?? 0, title: $0.title, url: try request.urls.route("posts.show", ["id": String($0.id ?? 0)]))
                }
            ))
        }
        let links = try page.json(rows)
        var lastPage = 1
        if case .int(let number)? = links.at("last_page") { lastPage = number }
        return try Response.view("users.index", UsersPage(
            users: rows,
            pagination: PageLinks(
                currentPage: page.currentPage,
                lastPage: lastPage,
                total: page.total ?? rows.count,
                prevUrl: links.at("prev_page_url")?.stringValue,
                nextUrl: links.at("next_page_url")?.stringValue
            ),
            lastAdded: request.session.get("last_added") ?? .null
        ))
    }

    /// GET /users/create
    @Sendable static func create(_ request: Request) async throws -> Response {
        Response.view("users.create")
    }

    /// POST /users
    @Sendable static func store(_ request: Request) async throws -> Response {
        let user = try await createUser(from: request)
        request.session.put("last_added", .string(user.name))
        return Response.redirect(to: try request.urls.route("users.index"))
            .with("status", .string("User \(user.name) was created."))
    }

    /// GET /users/{id}/invitation (a signed URL)
    @Sendable static func invitation(_ request: Request) async throws -> Response {
        guard let id = request.parameter("id").flatMap(Int.init),
              let user = try await User.find(request.db, id)
        else {
            try abort(.notFound)
        }
        return try Response.view("users.invitation", ["user": UserResource(user)])
    }
}

/// The HTML pages of the posts.
enum PostController {
    /// GET /posts/{id}: a post with its author (belongsTo).
    @Sendable static func show(_ request: Request) async throws -> Response {
        let db = request.db
        let post = try await Post.findOrFail(db, request.parameter("id").flatMap(Int.init) ?? 0)
        guard let author = try await post.author(db) else {
            try abort(.notFound, "The author of this post is missing.")
        }
        return try Response.view("posts.show", PostPage(
            post: PostDetail(id: post.id ?? 0, title: post.title, body: post.body),
            author: UserResource(author)
        ))
    }
}

/// The JSON API for users.
enum UserApiController {
    /// GET /api/users: Laravel's pagination JSON.
    @Sendable static func index(_ request: Request) async throws -> Response {
        let (users, page) = try await User.query(request.db)
            .orderBy("id", .asc)
            .paginate(User.self, perPage: usersPerPage, request: request)
        return try Response.json(try page.json(users.map(UserResource.init)))
    }

    /// POST /api/users
    @Sendable static func store(_ request: Request) async throws -> Response {
        let user = try await createUser(from: request)
        return try Response.created(["data": UserResource(user)])
    }

    /// GET /api/users/{id}: 404 when the user does not exist.
    @Sendable static func show(_ request: Request) async throws -> Response {
        let user = try await User.findOrFail(request.db, request.parameter("id").flatMap(Int.init) ?? 0)
        return try Response.json(["data": UserResource(user)])
    }
}
