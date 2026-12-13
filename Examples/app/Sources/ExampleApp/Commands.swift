import Laraswift
import LaraswiftDatabase
import LaraswiftDatabasePackage
import LaraswiftDatabaseValidation
import LaraswiftModels
import LaraswiftQuery

/// users:create: adds a user from the command line.
struct CreateUserCommand: Command {
    let app: App

    var signature: String { "users:create {name} {email} {--password=}" }
    var description: String { "Create a user" }

    func run(_ input: CommandInput, _ output: CommandOutput) async throws -> Int32 {
        let name = input.argument("name") ?? ""
        let email = input.argument("email") ?? ""
        let password = input.option("password") ?? randomString(length: 16)
        let errors = try await validate(
            ["name": .string(name), "email": .string(email), "password": .string(password)],
            rules: ["name": [.required, .max(255)], "email": [.required, .email, .max(255), .unique("users", "email")], "password": [.min(8)]],
            services: app.services
        )
        if !errors.isEmpty {
            for field in errors.keys.sorted() {
                for message in errors[field] ?? [] {
                    output.error(message)
                }
            }
            return 1
        }
        let hash = await app.services.require(BcryptHasher.self).make(password)
        let user = try await User.create(app.db, User(name: name, email: email, passwordHash: hash))
        output.info("Created user #\(user.id ?? 0): \(user.name) <\(user.email)>")
        return 0
    }
}

/// users:count: prints the number of users.
struct CountUsersCommand: Command {
    let app: App

    var signature: String { "users:count {--domain=}" }
    var description: String { "Count the users" }

    func run(_ input: CommandInput, _ output: CommandOutput) async throws -> Int32 {
        let domain = input.option("domain")
        var query = User.query(app.db)
        if let domain {
            query = query.where("email", "like", "%@" + domain.lowercased())
        }
        let count = try await query.count()
        output.line(domain.map { "\(count) user(s) at \($0)" } ?? "\(count) user(s)")
        return 0
    }
}
