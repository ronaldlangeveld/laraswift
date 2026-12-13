import Laraswift

/// The input of a new user, from the form or from JSON.
struct NewUser: Validatable {
    var name: String
    var email: String
    var password: String

    static var rules: [String: [Rule]] {
        [
            "name": [.required, .string, .max(255)],
            "email": [.required, .email],
            "password": [.required, .string, .min(8), .confirmed],
        ]
    }
}

/// Validates the input and stores a new user. Fails when the email is already in use.
func createUser(from request: Request) async throws -> User {
    let input = try await request.validate(NewUser.self)
    let store = request.services.require(UserStore.self)
    if await store.find(email: input.email) != nil {
        throw ValidationError(errors: ["email": ["The email has already been taken."]])
    }
    let hash = await request.services.require(BcryptHasher.self).make(input.password)
    return await store.add(name: input.name, email: input.email, passwordHash: hash)
}

/// The HTML pages of the users area.
enum UserController {
    /// GET /users
    @Sendable static func index(_ request: Request) async throws -> Response {
        let users = await request.services.require(UserStore.self).all()
        var rows: [JSONValue] = []
        for user in users {
            var row = user.json
            if case .object(var fields) = row {
                fields["invitation"] = .string(try request.urls.signedRoute("users.invitation", ["id": String(user.id)]))
                row = .object(fields)
            }
            rows.append(row)
        }
        return try Response.view("users.index", [
            "users": JSONValue.array(rows),
            "lastAdded": request.session.get("last_added") ?? .null,
        ])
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
              let user = await request.services.require(UserStore.self).find(id)
        else {
            try abort(.notFound)
        }
        return try Response.view("users.invitation", ["user": user.json])
    }
}

/// The JSON API for users.
enum UserApiController {
    /// GET /api/users
    @Sendable static func index(_ request: Request) async throws -> Response {
        let users = await request.services.require(UserStore.self).all()
        return try Response.json(["data": JSONValue.array(users.map(\.json))])
    }

    /// POST /api/users
    @Sendable static func store(_ request: Request) async throws -> Response {
        let user = try await createUser(from: request)
        return try Response.created(["data": user.json])
    }

    /// GET /api/users/{id}
    @Sendable static func show(_ request: Request) async throws -> Response {
        guard let id = request.parameter("id").flatMap(Int.init),
              let user = await request.services.require(UserStore.self).find(id)
        else {
            try abort(.notFound, "User not found.")
        }
        return try Response.json(["data": user.json])
    }
}
