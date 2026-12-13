// The example app binary: `swift run example serve`, `swift run example migrate`, `swift run example route:list`.
// It needs DATABASE_URL, for example DATABASE_URL=sqlite:example.sqlite.
import ExampleApp
import Laraswift
import LaraswiftDatabasePackage

await run(Options(app: ExampleApp(), packages: [DatabasePackage(migrations: ExampleApp.migrations)]))
