import Foundation
import LaraswiftHttp
import LaraswiftViews
import LeafKit
import NIOCore
import NIOPosix

/// Renders .leaf templates from a folder with LeafKit.
public final class LeafViewEngine: ViewEngine, Sendable {
    private let directories: [String]
    private let helpers: [String: ViewHelper]
    /// The shared LeafKit cache, or nil when cache is false.
    private let cache: LeafCacheBox?

    /// An engine for one or more template folders (the app folder first, then package folders).
    public init(directories: [String], cache: Bool, helpers: [String: ViewHelper]) {
        self.directories = directories
        self.helpers = helpers
        self.cache = cache ? LeafCacheBox() : nil
    }

    /// Renders a view.
    public func render(_ name: String, context: ViewContext) async throws -> String {
        // "users.index" is the view name; Leaf paths (also inside #extend) use slashes.
        let path = name.replacingOccurrences(of: ".", with: "/")
        let leafCache: any LeafCache
        if let cache {
            leafCache = cache.cache
        } else {
            let disabled = DefaultLeafCache()
            disabled.isEnabled = false
            leafCache = disabled
        }

        var tags = defaultTags
        for (tagName, helper) in helpers {
            tags[tagName] = HelperTag(name: tagName, helper: helper)
        }

        let renderer = LeafRenderer(
            configuration: LeafConfiguration(rootDirectory: directories.first ?? "/"),
            tags: tags,
            cache: leafCache,
            sources: .singleSource(DirectoriesSource(directories: directories)),
            eventLoop: MultiThreadedEventLoopGroup.singleton.any(),
            userInfo: [HelperTag.contextKey: context]
        )
        let leafData = context.data.mapValues(LeafData.init(json:))

        do {
            var buffer = try await renderer.render(path: path, context: leafData).get()
            return buffer.readString(length: buffer.readableBytes) ?? ""
        } catch let error as LeafError {
            if case .noTemplateExists(let missing) = error.reason {
                throw ViewNotFoundError(name: missing == path ? name : missing)
            }
            throw error
        }
    }
}

// MARK: - Private helpers

/// Holds the LeafKit cache. DefaultLeafCache guards its state with a lock.
private final class LeafCacheBox: @unchecked Sendable {
    let cache = DefaultLeafCache()
}

/// Finds a template in the first directory that has it.
private struct DirectoriesSource: LeafSource {
    let directories: [String]

    func file(template: String, escape: Bool, on eventLoop: any EventLoop) throws -> EventLoopFuture<ByteBuffer> {
        let parts = template.split(separator: "/")
        guard !parts.contains("..") else {
            throw LeafError(.illegalAccess("The template name \(template) leaves the view directory."))
        }
        let file = template.hasSuffix(".leaf") ? template : template + ".leaf"
        let candidates = directories.map { directory in
            URL(fileURLWithPath: directory).appendingPathComponent(file).path
        }
        return NIOThreadPool.singleton.runIfActive(eventLoop: eventLoop) {
            let manager = FileManager.default
            for candidate in candidates where manager.fileExists(atPath: candidate) {
                return ByteBuffer(bytes: try Data(contentsOf: URL(fileURLWithPath: candidate)))
            }
            throw LeafError(.noTemplateExists(template))
        }
    }
}

/// A view helper as a Leaf tag.
///
/// The tag is unescaped, so the html output of a helper is printed as is. The strings of a value
/// output are escaped here, because Leaf does not escape the output of an unescaped tag.
private struct HelperTag: UnsafeUnescapedLeafTag {
    static let contextKey = "laraswift.viewContext"

    let name: String
    let helper: ViewHelper

    func render(_ ctx: LeafContext) throws -> LeafData {
        let context = ctx.userInfo[Self.contextKey] as? ViewContext ?? ViewContext()
        let arguments = ctx.parameters.map(JSONValue.init(leaf:))
        switch try helper(arguments, context) {
        case .html(let html):
            return .string(html)
        case .value(let value):
            return LeafData(json: value).escapingStrings()
        }
    }
}

extension LeafData {
    init(json: JSONValue) {
        switch json {
        case .null: self = .trueNil
        case .bool(let value): self = .bool(value)
        case .int(let value): self = .int(value)
        case .double(let value): self = .double(value)
        case .string(let value): self = .string(value)
        case .array(let values): self = .array(values.map(LeafData.init(json:)))
        case .object(let values): self = .dictionary(values.mapValues(LeafData.init(json:)))
        }
    }

    /// A copy with every string HTML-escaped.
    func escapingStrings() -> LeafData {
        if isNil { return self }
        switch celf {
        case .string: return .string(string?.htmlEscaped())
        case .array: return .array(array?.map { $0.escapingStrings() })
        case .dictionary: return .dictionary(dictionary?.mapValues { $0.escapingStrings() })
        default: return self
        }
    }
}

extension JSONValue {
    init(leaf: LeafData) {
        if leaf.isNil {
            self = .null
            return
        }
        switch leaf.celf {
        case .bool: self = leaf.bool.map(JSONValue.bool) ?? .null
        case .int: self = leaf.int.map(JSONValue.int) ?? .null
        case .double: self = leaf.double.map(JSONValue.double) ?? .null
        case .string, .data: self = leaf.string.map(JSONValue.string) ?? .null
        case .array: self = .array((leaf.array ?? []).map(JSONValue.init(leaf:)))
        case .dictionary: self = .object((leaf.dictionary ?? [:]).mapValues(JSONValue.init(leaf:)))
        case .void: self = .null
        }
    }
}
