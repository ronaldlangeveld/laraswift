// The example app: the end-to-end test bed of Laraswift (requirements.md item 12).
// The flow tests in Tests/flows boot it with the test harness.
import Foundation
import Laraswift

/// A small app with a users area, posts, a JSON API, error pages and console commands.
/// It needs the database: boot it with `DatabasePackage(migrations: ExampleApp.migrations)`.
public struct ExampleApp: Package {
    public let name = "example"

    public init() {}

    public func register(_ registrar: Registrar) throws {
        registrar.viewDirectory(Bundle.module.resourcePath.map { $0 + "/views" } ?? "Resources/views")
        registrar.share("app", ["name": "Laraswift Example"])

        registrar.routes { router in
            router.get("/") { _ in Response.view("home") }.name("home")

            router.get("/users", UserController.index).name("users.index")
            router.get("/users/create", UserController.create).name("users.create")
            router.post("/users", UserController.store).name("users.store")
            router.get("/users/{id}/invitation", UserController.invitation)
                .name("users.invitation")
                .whereParameter("id", matches: "[0-9]+")
                .middleware(ValidateSignature())

            router.get("/posts/{id}", PostController.show)
                .name("posts.show")
                .whereParameter("id", matches: "[0-9]+")

            router.get("/admin") { _ in try abort(.forbidden) }.name("admin")
            router.get("/reactor") { _ in throw ReactorError() }.name("reactor")
        }

        registrar.apiRoutes { router in
            router.get("/users", UserApiController.index).name("api.users.index")
            router.post("/users", UserApiController.store).name("api.users.store")
            router.get("/users/{id}", UserApiController.show)
                .name("api.users.show")
                .whereParameter("id", matches: "[0-9]+")
        }

        registrar.command { app in CreateUserCommand(app: app) }
        registrar.command { app in CountUsersCommand(app: app) }
    }
}

/// A plain error: the app shows a 500 page for it.
struct ReactorError: Error, CustomStringConvertible {
    var description: String { "The reactor overheated." }
}
