import Laraswift

/// A user of the example app.
public struct User: Sendable, Equatable {
    public var id: Int
    public var name: String
    public var email: String
    public var passwordHash: String

    public init(id: Int, name: String, email: String, passwordHash: String) {
        self.id = id
        self.name = name
        self.email = email
        self.passwordHash = passwordHash
    }

    /// The public fields, without the password hash.
    public var json: JSONValue {
        ["id": .int(id), "name": .string(name), "email": .string(email)]
    }
}

/// Keeps the users in memory. The app registers one store as a service.
public actor UserStore {
    private var users: [User]

    public init(users: [User] = []) {
        self.users = users
    }

    public func all() -> [User] {
        users
    }

    public func count(domain: String? = nil) -> Int {
        guard let domain else { return users.count }
        return users.filter { $0.email.lowercased().hasSuffix("@" + domain.lowercased()) }.count
    }

    public func find(_ id: Int) -> User? {
        users.first { $0.id == id }
    }

    public func find(email: String) -> User? {
        users.first { $0.email.lowercased() == email.lowercased() }
    }

    /// Adds a user with the next free id.
    public func add(name: String, email: String, passwordHash: String) -> User {
        let user = User(id: (users.map(\.id).max() ?? 0) + 1, name: name, email: email, passwordHash: passwordHash)
        users.append(user)
        return user
    }
}
