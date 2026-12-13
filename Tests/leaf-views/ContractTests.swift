// Contract tests for leaf-views.

import Foundation
import LaraswiftHttp
import LaraswiftViews
import Testing
@testable import LaraswiftLeafViews

/// A temporary folder with template files.
private final class TemplateFolder {
    let path: String

    init() throws {
        path = FileManager.default.temporaryDirectory
            .appendingPathComponent("leaf-views-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
    }

    func write(_ file: String, _ text: String) throws {
        let url = URL(fileURLWithPath: path).appendingPathComponent(file)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    deinit {
        try? FileManager.default.removeItem(atPath: path)
    }
}

@Suite("leaf-views.makeLeafEngine")
struct MakeLeafEngineContract {
    @Test("registers each helper as a Leaf tag with the same name")
    func registersEachHelperAsALeafTagWithTheSameName() async throws {
        let folder = try TemplateFolder()
        try folder.write("form.leaf", #"<form>#csrfField()#method("PUT")<i>#shout("hi")</i>#(old("email"))</form>"#)
        var helpers = standardViewHelpers()
        helpers["shout"] = { arguments, _ in .value(.string((arguments.first?.stringValue ?? "").uppercased() + "!")) }
        let engine = LeafViewEngine(directories: [folder.path], cache: false, helpers: helpers)
        let context = ViewContext(csrfToken: "tok", old: ["email": "a@b.c"])
        let html = try await engine.render("form", context: context)
        #expect(html == #"<form><input type="hidden" name="_token" value="tok"><input type="hidden" name="_method" value="PUT"><i>HI!</i>a@b.c</form>"#)
    }

    @Test("looks for a view in each directory in order and uses the first match")
    func looksForAViewInEachDirectoryInOrderAndUsesTheFirstMatch() async throws {
        let app = try TemplateFolder()
        let package = try TemplateFolder()
        try app.write("home.leaf", "app home")
        try package.write("home.leaf", "package home")
        try package.write("about.leaf", "package about")
        let engine = LeafViewEngine(directories: [app.path, package.path], cache: false, helpers: [:])
        #expect(try await engine.render("home", context: ViewContext()) == "app home")
        #expect(try await engine.render("about", context: ViewContext()) == "package about")
    }
}

@Suite("leaf-views.leafRender")
struct LeafRenderContract {
    @Test("maps \"users.index\" to <directory>/users/index.leaf")
    func mapsUsersIndexToDirectoryUsersIndexLeaf() async throws {
        let folder = try TemplateFolder()
        try folder.write("users/index.leaf", "Users: #for(user in users):[#(user.name)]#endfor")
        let engine = LeafViewEngine(directories: [folder.path], cache: false, helpers: [:])
        let context = ViewContext(data: ["users": [["name": "Ann"], ["name": "Bob"]]])
        #expect(try await engine.render("users.index", context: context) == "Users: [Ann][Bob]")
    }

    @Test("escapes #(value) output, and does not escape the html output of a helper")
    func escapesValueOutputAndDoesNotEscapeTheHtmlOutputOfAHelper() async throws {
        let folder = try TemplateFolder()
        try folder.write(
            "page.leaf",
            #"#(name)|#raw()|#text()|#(text())|#error("email")|#if(error("email")):yes#endif"#
        )
        let helpers: [String: ViewHelper] = [
            "raw": { _, _ in .html("<b>bold</b>") },
            "text": { _, _ in .value("<i>&</i>") },
            "error": standardViewHelpers()["error"]!,
        ]
        let engine = LeafViewEngine(directories: [folder.path], cache: false, helpers: helpers)
        let context = ViewContext(data: ["name": "<script>"], errors: ["email": ["Can't be <empty>"]])
        let html = try await engine.render("page", context: context)
        #expect(html == "&lt;script&gt;|<b>bold</b>|&lt;i&gt;&amp;&lt;/i&gt;|&lt;i&gt;&amp;&lt;/i&gt;|Can&#39;t be &lt;empty&gt;|yes")
    }

    @Test("supports layouts and partials with #extend, #export and #import")
    func supportsLayoutsAndPartialsWithExtendExportAndImport() async throws {
        let folder = try TemplateFolder()
        try folder.write("layouts/app.leaf", "<title>#import(\"title\")</title><main>#import(\"body\")</main>")
        try folder.write("partials/nav.leaf", "<nav>#(user)</nav>")
        try folder.write(
            "home.leaf",
            "#extend(\"layouts/app\"):#export(\"title\", \"Home\")#export(\"body\"):#extend(\"partials/nav\")Hello#endexport#endextend"
        )
        let engine = LeafViewEngine(directories: [folder.path], cache: false, helpers: [:])
        let html = try await engine.render("home", context: ViewContext(data: ["user": "Ann"]))
        #expect(html == "<title>Home</title><main><nav>Ann</nav>Hello</main>")
    }

    @Test("reads the file again on each render when cache is false")
    func readsTheFileAgainOnEachRenderWhenCacheIsFalse() async throws {
        let folder = try TemplateFolder()
        try folder.write("page.leaf", "first")
        let uncached = LeafViewEngine(directories: [folder.path], cache: false, helpers: [:])
        let cached = LeafViewEngine(directories: [folder.path], cache: true, helpers: [:])
        #expect(try await uncached.render("page", context: ViewContext()) == "first")
        #expect(try await cached.render("page", context: ViewContext()) == "first")
        try folder.write("page.leaf", "second")
        #expect(try await uncached.render("page", context: ViewContext()) == "second")
        #expect(try await cached.render("page", context: ViewContext()) == "first")
    }

    @Test("fails with ViewNotFoundError for a missing template")
    func failsWithViewnotfounderrorForAMissingTemplate() async throws {
        let folder = try TemplateFolder()
        try folder.write("broken.leaf", "#extend(\"layouts/missing\"):x#endextend")
        let engine = LeafViewEngine(directories: [folder.path], cache: false, helpers: [:])
        await #expect(throws: ViewNotFoundError(name: "users.missing")) {
            _ = try await engine.render("users.missing", context: ViewContext())
        }
        await #expect(throws: ViewNotFoundError(name: "layouts/missing")) {
            _ = try await engine.render("broken", context: ViewContext())
        }
    }
}
