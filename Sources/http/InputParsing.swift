import Foundation

/// Returns the query string of a URI, without "?" and without a fragment.
func queryString(of uri: String) -> String {
    guard let start = uri.firstIndex(of: "?") else { return "" }
    let rest = uri[uri.index(after: start)...]
    let end = rest.firstIndex(of: "#") ?? rest.endIndex
    return String(rest[..<end])
}

/// Returns the media type of a Content-Type or Accept item: no parameters, lower case.
func mediaType(_ value: String?) -> String {
    guard let value else { return "" }
    let type = value.split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
    return type.trimmingCharacters(in: .whitespaces).lowercased()
}

/// Parses Cookie header lines ("a=1; b=2") into a dictionary. Values are percent-decoded.
func parseCookieHeader(_ lines: [String]) -> [String: String] {
    var cookies: [String: String] = [:]
    for line in lines {
        for pair in line.split(separator: ";") {
            let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let name = parts[0].trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { continue }
            var value = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : ""
            if value.count >= 2, value.hasPrefix("\""), value.hasSuffix("\"") {
                value = String(value.dropFirst().dropLast())
            }
            if cookies[name] == nil {
                cookies[name] = value.removingPercentEncoding ?? value
            }
        }
    }
    return cookies
}

/// Parses application/x-www-form-urlencoded text with PHP key rules:
/// "a[b]=1" makes an object, "a[]=x" appends to an array. Values are strings.
func parseFormEncoded(_ text: String) -> [String: JSONValue] {
    var root: JSONValue = .object([:])
    for pair in text.split(separator: "&") {
        let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
        let key = formDecode(parts[0])
        let value = parts.count > 1 ? formDecode(parts[1]) : ""
        guard let path = formKeyPath(key) else { continue }
        root = inserting(.string(value), into: root, at: path[...])
    }
    guard case .object(let object) = root else { return [:] }
    return object
}

/// Decodes one form component: "+" is a space, then percent-decoding.
private func formDecode(_ component: Substring) -> String {
    let spaced = component.replacingOccurrences(of: "+", with: " ")
    return spaced.removingPercentEncoding ?? spaced
}

/// Splits "a[b][]" into ["a", "b", nil]. A nil part means "append". Returns nil for an empty name.
private func formKeyPath(_ key: String) -> [String?]? {
    guard let open = key.firstIndex(of: "["), open != key.startIndex else {
        return key.isEmpty ? nil : [key]
    }
    var path: [String?] = [String(key[..<open])]
    var rest = key[open...]
    while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
        let segment = String(rest[rest.index(after: rest.startIndex)..<close])
        path.append(segment.isEmpty ? nil : segment)
        rest = rest[rest.index(after: close)...]
    }
    return path
}

/// Puts value into container at path, and makes the objects and arrays on the way.
private func inserting(_ value: JSONValue, into container: JSONValue?, at path: ArraySlice<String?>) -> JSONValue {
    guard let first = path.first else { return value }
    let rest = path.dropFirst()
    if let key = first {
        var object: [String: JSONValue] = [:]
        if case .object(let existing)? = container {
            object = existing
        }
        object[key] = inserting(value, into: object[key], at: rest)
        return .object(object)
    } else {
        var array: [JSONValue] = []
        if case .array(let existing)? = container {
            array = existing
        }
        array.append(inserting(value, into: nil, at: rest))
        return .array(array)
    }
}
