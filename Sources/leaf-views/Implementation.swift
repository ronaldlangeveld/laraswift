import LaraswiftHttp
import LaraswiftViews

/// Renders .leaf templates from a folder with LeafKit.
public final class LeafViewEngine: ViewEngine, Sendable {
    // stored properties

    /// An engine for one or more template folders (the app folder first, then package folders).
    public init(directories: [String], cache: Bool, helpers: [String: ViewHelper]) {
        fatalError("NOT_IMPLEMENTED: leaf-views.makeLeafEngine")
    }

    /// Renders a view.
    public func render(_ name: String, context: ViewContext) async throws -> String {
        fatalError("NOT_IMPLEMENTED: leaf-views.leafRender")
    }
}
