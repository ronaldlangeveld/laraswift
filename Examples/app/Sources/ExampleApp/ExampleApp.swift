// The example app: the end-to-end test bed of Laraswift (requirements.md item 12).
// The flow tests in Tests/flows boot it with the test harness.
import Foundation
import Laraswift

public struct ExampleApp: Package {
    public let name = "example"

    public init() {}

    public func register(_ registrar: Registrar) throws {
        registrar.viewDirectory(Bundle.module.resourcePath.map { $0 + "/views" } ?? "Resources/views")
        registrar.routes { router in
            _ = router.get("/") { _ in Response.text("Laraswift") }.name("home")
        }
    }
}
