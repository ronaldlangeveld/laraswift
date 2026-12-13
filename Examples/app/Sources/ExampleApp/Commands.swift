import Laraswift

/// users:create: adds a user from the command line.
struct CreateUserCommand: Command {
    let store: UserStore
    let hasher: BcryptHasher

    var signature: String { "users:create {name} {email} {--password=}" }
    var description: String { "Create a user" }

    func run(_ input: CommandInput, _ output: CommandOutput) async throws -> Int32 {
        let name = input.argument("name") ?? ""
        let email = input.argument("email") ?? ""
        let password = input.option("password") ?? randomString(length: 16)
        let errors = try await validate(
            ["name": .string(name), "email": .string(email), "password": .string(password)],
            rules: ["name": [.required, .max(255)], "email": [.required, .email], "password": [.min(8)]],
            services: Services()
        )
        if !errors.isEmpty {
            for field in errors.keys.sorted() {
                for message in errors[field] ?? [] {
                    output.error(message)
                }
            }
            return 1
        }
        if await store.find(email: email) != nil {
            output.error("The email has already been taken.")
            return 1
        }
        let user = await store.add(name: name, email: email, passwordHash: await hasher.make(password))
        output.info("Created user #\(user.id): \(user.name) <\(user.email)>")
        return 0
    }
}

/// users:count: prints the number of users.
struct CountUsersCommand: Command {
    let store: UserStore

    var signature: String { "users:count {--domain=}" }
    var description: String { "Count the users" }

    func run(_ input: CommandInput, _ output: CommandOutput) async throws -> Int32 {
        let domain = input.option("domain")
        let count = await store.count(domain: domain)
        output.line(domain.map { "\(count) user(s) at \($0)" } ?? "\(count) user(s)")
        return 0
    }
}
