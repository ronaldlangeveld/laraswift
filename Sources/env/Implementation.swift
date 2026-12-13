import Foundation

/// The environment values of one app: the .env file values with the process environment on top.
public struct Env: Equatable, Sendable {
    let values: [String: String]

    /// Makes an Env from fixed values (for tests).
    public init(_ values: [String: String]) {
        self.values = values
    }

    /// Parses the contents of a .env file and puts the process environment on top.
    public static func parse(_ contents: String, path: String, process: [String: String]) throws(EnvFileError) -> Env {
        var parser = DotenvParser(contents: contents, path: path, process: process)
        let fileValues = try parser.parse()
        // The process environment wins (immutable repository, as in Laravel).
        let merged = fileValues.merging(process) { _, processValue in processValue }
        return Env(merged)
    }

    /// Reads and parses the .env file at path.
    public static func load(path: String, process: [String: String]) throws(EnvFileError) -> Env {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            return Env(process)
        }
        guard let data = FileManager.default.contents(atPath: path) else {
            throw EnvFileError(path: path, line: 0, message: "The file cannot be read.")
        }
        guard let contents = String(data: data, encoding: .utf8) else {
            throw EnvFileError(path: path, line: 0, message: "The file is not valid UTF-8.")
        }
        return try parse(contents, path: path, process: process)
    }

    /// Returns the value of key as text.
    public func string(_ key: String) -> String? {
        guard let value = values[key] else { return nil }
        switch value.lowercased() {
        case "null", "(null)": return nil
        case "empty", "(empty)": return ""
        default: return value
        }
    }

    /// Returns the value of key as an integer.
    public func int(_ key: String) throws(EnvValueError) -> Int? {
        guard let value = string(key) else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return nil }
        guard let number = Int(trimmed) else {
            throw EnvValueError(key: key, value: value, expected: "integer")
        }
        return number
    }

    /// Returns the value of key as a Boolean.
    public func bool(_ key: String) throws(EnvValueError) -> Bool? {
        guard let value = string(key) else { return nil }
        let normalized = value.trimmingCharacters(in: .whitespaces).lowercased()
        switch normalized {
        case "": return nil
        case "true", "(true)", "1", "yes", "on": return true
        case "false", "(false)", "0", "no", "off": return false
        default: throw EnvValueError(key: key, value: value, expected: "boolean")
        }
    }

    /// Returns the value of key as a comma-separated list.
    public func list(_ key: String) -> [String]? {
        guard let value = string(key) else { return nil }
        return value
            .split(separator: ",", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}
