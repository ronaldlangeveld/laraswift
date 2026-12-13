import Foundation
import LaraswiftDatabase

/// The parts of a postgres:// URL. Built by hand from URLComponents, because PostgresNIO has no URL initializer.
struct PostgresURL: Equatable, Sendable {
    enum SSLMode: Equatable, Sendable {
        case disable
        case require
        case verifyFull
    }

    var host: String
    var port: Int
    var user: String
    var password: String?
    var database: String
    var sslMode: SSLMode

    static func parse(_ url: String) throws(DatabaseError) -> PostgresURL {
        func fail(_ message: String) -> DatabaseError {
            DatabaseError(kind: .configuration, message: message)
        }

        guard let components = URLComponents(string: url) else {
            throw fail("The Postgres URL is not valid.")
        }
        guard let scheme = components.scheme?.lowercased(), scheme == "postgres" || scheme == "postgresql" else {
            throw fail("Unsupported database URL scheme. Use postgres:// or postgresql://.")
        }
        guard var host = components.host, !host.isEmpty else {
            throw fail("The Postgres URL has no host.")
        }
        // URLComponents keeps the brackets of an IPv6 host ([::1]); the connection needs the bare address.
        if host.hasPrefix("["), host.hasSuffix("]") {
            host = String(host.dropFirst().dropLast())
        }
        guard !host.isEmpty else {
            throw fail("The Postgres URL has no host.")
        }
        guard let rawUser = components.percentEncodedUser, !rawUser.isEmpty,
              let user = rawUser.removingPercentEncoding, !user.isEmpty
        else {
            throw fail("The Postgres URL has no user.")
        }
        var password: String?
        if let rawPassword = components.percentEncodedPassword {
            guard let decoded = rawPassword.removingPercentEncoding else {
                throw fail("The Postgres URL has a password with a bad percent encoding.")
            }
            password = decoded
        }
        var path = components.percentEncodedPath
        if path.hasPrefix("/") { path.removeFirst() }
        guard !path.isEmpty, let database = path.removingPercentEncoding, !database.isEmpty else {
            throw fail("The Postgres URL has no database name.")
        }
        var port = 5432
        if let given = components.port {
            guard (1...65535).contains(given) else {
                throw fail("The Postgres URL has a bad port: \(given).")
            }
            port = given
        }
        var sslMode = SSLMode.disable
        for item in components.queryItems ?? [] where item.name == "sslmode" {
            switch item.value {
            case "disable": sslMode = .disable
            case "require": sslMode = .require
            case "verify-full": sslMode = .verifyFull
            default: throw fail("Unknown sslmode \"\(item.value ?? "")\". Use disable, require or verify-full.")
            }
        }
        return PostgresURL(host: host, port: port, user: user, password: password, database: database, sslMode: sslMode)
    }
}
