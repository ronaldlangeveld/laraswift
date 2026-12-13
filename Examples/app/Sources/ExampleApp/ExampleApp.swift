// The example app: the end-to-end test bed of Laraswift (requirements.md item 12).
// The flow tests in Tests/flows boot it with the test harness.
import Foundation
import Laraswift

/// A small app with a users area, a JSON API, error pages and console commands.
public struct ExampleApp: Package {
    public let name = "example"

    public init() {}

    public func register(_ registrar: Registrar) throws {
        registrar.viewDirectory(Bundle.module.resourcePath.map { $0 + "/views" } ?? "Resources/views")
        registrar.share("app", ["name": "Laraswift Example"])

        // One store for the whole app. A test can replace it with a fake.
        registrar.service(UserStore.self) { _ in UserStore() }

        registrar.routes { router in
            router.get("/") { _ in Response.view("home") }.name("home")

            router.get("/users", UserController.index).name("users.index")
            router.get("/users/create", UserController.create).name("users.create")
            router.post("/users", UserController.store).name("users.store")
            router.get("/users/{id}/invitation", UserController.invitation)
                .name("users.invitation")
                .whereParameter("id", matches: "[0-9]+")
                .middleware(ValidateSignature())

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

        registrar.command { app in
            CreateUserCommand(store: app.services.require(UserStore.self), hasher: app.services.require(BcryptHasher.self))
        }
        registrar.command { app in CountUsersCommand(store: app.services.require(UserStore.self)) }
    }
}

/// A plain error: the app shows a 500 page for it.
struct ReactorError: Error, CustomStringConvertible {
    var description: String { "The reactor overheated." }
}
