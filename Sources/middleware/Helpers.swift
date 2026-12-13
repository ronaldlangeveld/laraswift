import LaraswiftHttp

extension String {
    /// The string without white space at both ends.
    func trimmingWhitespace() -> String {
        guard let start = firstIndex(where: { !$0.isWhitespace }),
              let end = lastIndex(where: { !$0.isWhitespace })
        else { return "" }
        return String(self[start...end])
    }
}

/// The first item of a comma-separated header value, or nil when it is empty.
func firstValue(_ header: String?) -> String? {
    guard let header else { return nil }
    let first = header.split(separator: ",", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
    let value = first.trimmingWhitespace()
    return value.isEmpty ? nil : value
}

/// Tells if a host value ("example.com:8080", "[::1]:8080") has a port.
func hasPort(_ host: String) -> Bool {
    if host.hasPrefix("[") {
        guard let close = host.firstIndex(of: "]") else { return false }
        return host[host.index(after: close)...].hasPrefix(":")
    }
    return host.filter { $0 == ":" }.count == 1
}

/// The host name without its port and without IPv6 brackets.
func hostWithoutPort(_ host: String) -> String {
    if host.hasPrefix("[") {
        guard let close = host.firstIndex(of: "]") else { return host }
        return String(host[host.index(after: host.startIndex)..<close])
    }
    let colons = host.filter { $0 == ":" }.count
    if colons == 1, let colon = host.firstIndex(of: ":") {
        return String(host[..<colon])
    }
    return host
}

/// The path without slashes at both ends ("/" becomes "").
func trimSlashes(_ path: String) -> String {
    var text = Substring(path)
    while text.hasPrefix("/") { text = text.dropFirst() }
    while text.hasSuffix("/") { text = text.dropLast() }
    return String(text)
}

/// Matches a text against a pattern in which "*" matches any characters, "/" included.
func wildcardMatch(_ pattern: String, _ text: String) -> Bool {
    let p = Array(pattern), t = Array(text)
    var pi = 0, ti = 0
    var star = -1, mark = 0
    while ti < t.count {
        if pi < p.count, p[pi] != "*", p[pi] == t[ti] {
            pi += 1; ti += 1
        } else if pi < p.count, p[pi] == "*" {
            star = pi; mark = ti; pi += 1
        } else if star >= 0 {
            pi = star + 1; mark += 1; ti = mark
        } else {
            return false
        }
    }
    while pi < p.count, p[pi] == "*" { pi += 1 }
    return pi == p.count
}

/// Applies a change to each string in the input, recursively. A key in `except` is a
/// top-level field name or a dot path ("user.password"); its value does not change.
func transformInput(
    _ value: JSONValue,
    except: Set<String>,
    path: String = "",
    _ change: (String) -> JSONValue
) -> JSONValue {
    switch value {
    case .string(let text):
        return change(text)
    case .array(let items):
        return .array(items.enumerated().map { index, item in
            let childPath = path.isEmpty ? String(index) : "\(path).\(index)"
            return except.contains(childPath) ? item : transformInput(item, except: except, path: childPath, change)
        })
    case .object(let fields):
        var result: [String: JSONValue] = [:]
        for (key, item) in fields {
            let childPath = path.isEmpty ? key : "\(path).\(key)"
            result[key] = except.contains(childPath) ? item : transformInput(item, except: except, path: childPath, change)
        }
        return .object(result)
    default:
        return value
    }
}

// MARK: - IP addresses

/// An IPv4 or IPv6 address range (a single address or a CIDR block).
struct IPRange: Sendable {
    let bytes: [UInt8]
    let prefix: Int

    init?(_ text: String) {
        let parts = text.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count <= 2, let bytes = parseIPAddress(String(parts[0])) else { return nil }
        let bits = bytes.count * 8
        if parts.count == 2 {
            guard let prefix = Int(parts[1]), prefix >= 0, prefix <= bits else { return nil }
            self.prefix = prefix
        } else {
            self.prefix = bits
        }
        self.bytes = bytes
    }

    func contains(_ address: [UInt8]) -> Bool {
        guard address.count == bytes.count else { return false }
        var remaining = prefix
        for index in 0..<bytes.count where remaining > 0 {
            let take = min(8, remaining)
            let mask: UInt8 = take == 8 ? 0xFF : ~(0xFF >> UInt8(take))
            if address[index] & mask != bytes[index] & mask { return false }
            remaining -= take
        }
        return true
    }
}

/// Parses an IPv4 address (4 bytes) or an IPv6 address (16 bytes).
func parseIPAddress(_ text: String) -> [UInt8]? {
    var text = text.trimmingWhitespace()
    if text.hasPrefix("["), text.hasSuffix("]") {
        text = String(text.dropFirst().dropLast())
    }
    if text.contains(":") { return parseIPv6(text) }
    return parseIPv4(text)
}

private func parseIPv4(_ text: String) -> [UInt8]? {
    let parts = text.split(separator: ".", omittingEmptySubsequences: false)
    guard parts.count == 4 else { return nil }
    var bytes: [UInt8] = []
    for part in parts {
        guard !part.isEmpty, part.count <= 3, part.allSatisfy(\.isASCII), let byte = UInt8(part) else { return nil }
        bytes.append(byte)
    }
    return bytes
}

private func parseIPv6(_ text: String) -> [UInt8]? {
    var text = Substring(text)
    if let zone = text.firstIndex(of: "%") { text = text[..<zone] }
    let halves = text.splitOnDoubleColon()
    guard halves.count <= 2 else { return nil }

    func groups(_ part: Substring, allowIPv4: Bool) -> [UInt8]? {
        if part.isEmpty { return [] }
        var bytes: [UInt8] = []
        let pieces = part.split(separator: ":", omittingEmptySubsequences: false)
        for (index, piece) in pieces.enumerated() {
            if allowIPv4, index == pieces.count - 1, piece.contains(".") {
                guard let v4 = parseIPv4(String(piece)) else { return nil }
                bytes += v4
            } else {
                guard (1...4).contains(piece.count), let value = UInt16(piece, radix: 16) else { return nil }
                bytes += [UInt8(value >> 8), UInt8(value & 0xFF)]
            }
        }
        return bytes
    }

    if halves.count == 1 {
        guard let bytes = groups(halves[0], allowIPv4: true), bytes.count == 16 else { return nil }
        return bytes
    }
    guard let head = groups(halves[0], allowIPv4: false),
          let tail = groups(halves[1], allowIPv4: true),
          head.count + tail.count <= 14
    else { return nil }
    return head + Array(repeating: 0, count: 16 - head.count - tail.count) + tail
}

private extension Substring {
    /// Splits on "::". More than one "::" gives more than two parts.
    func splitOnDoubleColon() -> [Substring] {
        var parts: [Substring] = []
        var start = startIndex
        var index = startIndex
        while index < endIndex {
            let next = self.index(after: index)
            if self[index] == ":", next < endIndex, self[next] == ":" {
                parts.append(self[start..<index])
                start = self.index(after: next)
                index = start
            } else {
                index = next
            }
        }
        parts.append(self[start...])
        return parts
    }
}
