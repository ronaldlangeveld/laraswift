import Foundation
import LaraswiftHttp

/// The page number, path and other query values of a request.
struct PageRequest {
    var page: Int
    var path: String
    var query: [String: String]

    init(_ request: Request) {
        let values = PageRequest.queryValues(of: request.uri)
        let text = values["page"] ?? request.string("page")
        let parsed = text.flatMap { Int($0.trimmingCharacters(in: .whitespaces)) } ?? 1
        page = Swift.max(1, parsed)
        path = request.path
        var others = values
        others["page"] = nil
        query = others
    }

    /// Parses the query string of a URI. A later key replaces an earlier key.
    static func queryValues(of uri: String) -> [String: String] {
        guard let start = uri.firstIndex(of: "?") else { return [:] }
        let rest = uri[uri.index(after: start)...]
        let text = rest[..<(rest.firstIndex(of: "#") ?? rest.endIndex)]
        var result: [String: String] = [:]
        for pair in text.split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let key = decode(parts[0])
            guard !key.isEmpty else { continue }
            result[key] = parts.count > 1 ? decode(parts[1]) : ""
        }
        return result
    }

    private static func decode(_ part: Substring) -> String {
        let spaced = part.replacingOccurrences(of: "+", with: " ")
        return spaced.removingPercentEncoding ?? spaced
    }
}

private let unreservedBytes = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~".utf8)

/// Percent-encodes a query component as RFC 3986 does.
private func encodeComponent(_ text: String) -> String {
    var result = ""
    for byte in text.utf8 {
        if unreservedBytes.contains(byte) {
            result.append(Character(UnicodeScalar(byte)))
        } else {
            result += String(format: "%%%02X", byte)
        }
    }
    return result
}

/// One element of the page links.
private enum LinkElement {
    case page(Int)
    case gap
}

/// The page links of Laravel's UrlWindow with three pages on each side.
private func linkElements(current: Int, last: Int) -> [LinkElement] {
    let onEachSide = 3
    func range(_ from: Int, _ to: Int) -> [LinkElement] {
        guard from <= to else { return [] }
        return (from...to).map { .page($0) }
    }
    if last < onEachSide * 2 + 8 {
        return range(1, last)
    }
    let window = onEachSide + 4
    let start = range(1, 2)
    let finish = range(last - 1, last)
    if current <= window {
        return range(1, window + onEachSide) + [.gap] + finish
    }
    if current > last - window {
        return start + [.gap] + range(last - (window + onEachSide - 1), last)
    }
    return start + [.gap] + range(current - onEachSide, current + onEachSide) + [.gap] + finish
}

/// Builds Laravel's pagination JSON.
func paginationJSON<T: Encodable>(_ page: Pagination, _ items: [T]) throws -> JSONValue {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    let data = try JSONDecoder().decode(JSONValue.self, from: try encoder.encode(items))

    let perPage = Swift.max(1, page.perPage)
    let current = page.currentPage
    let lastPage = page.total.map { Swift.max(1, ($0 + perPage - 1) / perPage) }

    func url(_ number: Int) -> String {
        var parts = page.query.keys.sorted().filter { $0 != "page" }.map {
            "\(encodeComponent($0))=\(encodeComponent(page.query[$0] ?? ""))"
        }
        parts.append("page=\(number)")
        return page.path + "?" + parts.joined(separator: "&")
    }

    let previousURL: JSONValue = current > 1 ? .string(url(current - 1)) : .null
    let nextURL: JSONValue = page.hasMorePages ? .string(url(current + 1)) : .null

    var links: [JSONValue] = [
        .object(["url": previousURL, "label": "&laquo; Previous", "active": false]),
    ]
    let elements = lastPage.map { linkElements(current: current, last: $0) } ?? [.page(current)]
    for element in elements {
        switch element {
        case .page(let number):
            links.append(.object(["url": .string(url(number)), "label": .string(String(number)), "active": .bool(number == current)]))
        case .gap:
            links.append(.object(["url": .null, "label": "...", "active": false]))
        }
    }
    links.append(.object(["url": nextURL, "label": "Next &raquo;", "active": false]))

    let from: JSONValue = items.isEmpty ? .null : .int((current - 1) * perPage + 1)
    let to: JSONValue = items.isEmpty ? .null : .int((current - 1) * perPage + items.count)

    var object: [String: JSONValue] = [
        "current_page": .int(current),
        "data": data,
        "first_page_url": .string(url(1)),
        "from": from,
        "links": .array(links),
        "next_page_url": nextURL,
        "path": .string(page.path),
        "per_page": .int(perPage),
        "prev_page_url": previousURL,
        "to": to,
    ]
    if let total = page.total, let lastPage {
        object["last_page"] = .int(lastPage)
        object["last_page_url"] = .string(url(lastPage))
        object["total"] = .int(total)
    }
    return .object(object)
}
