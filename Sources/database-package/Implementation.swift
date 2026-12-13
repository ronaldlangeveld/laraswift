import LaraswiftConfig
import LaraswiftConsole
import LaraswiftDatabase
import LaraswiftEnv
import LaraswiftHttp
import LaraswiftKernel
import LaraswiftMigrations
import LaraswiftPostgresDriver
import LaraswiftSqliteDriver

/// Adds the database to an app.
public struct DatabasePackage: Package, Sendable {
    // stored properties

    /// The package with the app migrations.
    public init(migrations: [any Migration]) {
        fatalError("NOT_IMPLEMENTED: database-package.makePackage")
    }

    /// The package name.
    public var name: String {
        fatalError("NOT_IMPLEMENTED: database-package.name")
    }

    /// Registers the database services, task, check and commands.
    public func register(_ registrar: Registrar) throws {
        fatalError("NOT_IMPLEMENTED: database-package.register")
    }
}

extension App {

    /// The database of the app.
    public var db: Database {
        fatalError("NOT_IMPLEMENTED: database-package.appDB")
    }
}
