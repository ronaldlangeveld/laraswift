import Foundation

/// Path and pattern helpers for the router.
enum PathTools {
    /// Joins path parts with one "/" between them. The result starts with "/"
    /// and has no trailing "/" (except "/" itself).
    static func join(_ parts: String...) -> String {
        let segments = parts
            .flatMap { $0.split(separator: "/", omittingEmptySubsequences: true) }
        return "/" + segments.joined(separator: "/")
    }

    /// The path with each `{param}` replaced by `{}`, so that two paths that
    /// differ only in parameter names compare equal.
    static func shape(_ path: String) -> String {
        var result = ""
        var inside = false
        for character in path {
            if character == "{" {
                inside = true
                result.append("{}")
            } else if character == "}" {
                inside = false
            } else if !inside {
                result.append(character)
            }
        }
        return result
    }

    /// The `{name}` parameter names in path order.
    static func parameterNames(_ path: String) -> [String] {
        var names: [String] = []
        var current: String?
        for character in path {
            if character == "{" {
                current = ""
            } else if character == "}" {
                if let name = current { names.append(name) }
                current = nil
            } else if current != nil {
                current?.append(character)
            }
        }
        return names
    }

    /// Describes the first `{param}` syntax error in path, or nil.
    static func syntaxError(_ path: String) -> String? {
        var current: String?
        var names: Set<String> = []
        for character in path {
            switch character {
            case "{":
                if current != nil { return "nested \"{\"" }
                current = ""
            case "}":
                guard let name = current else { return "\"}\" without \"{\"" }
                if name.isEmpty { return "empty parameter name" }
                if !name.allSatisfy(isNameCharacter) {
                    return "parameter name \"\(name)\" may contain only letters, digits and _"
                }
                if names.contains(name) { return "parameter \"\(name)\" is used twice" }
                names.insert(name)
                current = nil
            default:
                if current != nil { current?.append(character) }
            }
        }
        if current != nil { return "\"{\" without \"}\"" }
        return nil
    }

    /// Compiles pattern so that it must match the whole value.
    static func regex(_ pattern: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: "\\A(?:\(pattern))\\z")
    }

    private static func isNameCharacter(_ character: Character) -> Bool {
        character == "_" || (character.isASCII && (character.isLetter || character.isNumber))
    }
}
