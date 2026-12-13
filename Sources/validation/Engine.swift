import Foundation
import LaraswiftHttp

/// The data that a rule sees for one concrete field.
struct RuleContext: Sendable {
    /// The concrete field path, for example "items.0.name".
    let path: String
    /// The field value, or nil when the field is missing.
    let value: JSONValue?
    /// All input, for rules that compare with another field.
    let input: JSONValue
    /// True when the field also has integer or numeric.
    let hasNumericRule: Bool
    /// The app services, for rules that need them.
    let services: Services
}

/// Runs the rules of one concrete field and returns the failed messages in rule order.
func checkField(path: String, rules: [Rule], input: JSONValue, services: Services) async throws -> [String] {
    let value = lookup(path, in: input)
    let kinds = rules.map(\.kind)
    if value == nil && kinds.contains(where: { if case .sometimes = $0 { true } else { false } }) {
        return []
    }
    let nullable = kinds.contains { if case .nullable = $0 { true } else { false } }
    let hasNumericRule = kinds.contains { if case .numericType = $0 { true } else { false } }
    let context = RuleContext(path: path, value: value, input: input, hasNumericRule: hasNumericRule, services: services)

    var messages: [String] = []
    for rule in rules {
        switch rule.kind {
        case .nullable, .sometimes:
            continue
        case .implicit:
            if try await !rule.run(context) {
                messages.append(rule.render(context))
                // As in Laravel: a failed required or accepted stops the other rules.
                return messages
            }
        case .plain, .numericType:
            guard let value else { continue }
            if nullable && (value == .null || value == .string("")) { continue }
            // As in Laravel: a blank string is checked only by implicit rules.
            if case .string(let text) = value, text.allSatisfy(\.isWhitespace) { continue }
            if try await !rule.run(context) {
                messages.append(rule.render(context))
            }
        }
    }
    return messages
}

/// Expands "*" segments against the input. A "*" over a value that is not an array or object gives no paths.
func expandPath(_ pattern: String, in input: JSONValue) -> [String] {
    let segments = pattern.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
    guard segments.contains("*") else { return [pattern] }

    var results: [(path: [String], node: JSONValue?)] = [([], input)]
    for segment in segments {
        var next: [(path: [String], node: JSONValue?)] = []
        for (path, node) in results {
            if segment == "*" {
                switch node {
                case .array(let items):
                    for (index, item) in items.enumerated() {
                        next.append((path + [String(index)], item))
                    }
                case .object(let fields):
                    for key in fields.keys.sorted() {
                        next.append((path + [key], fields[key]))
                    }
                default:
                    break
                }
            } else {
                next.append((path + [segment], node.flatMap { child(of: $0, segment) }))
            }
        }
        results = next
    }
    return results.map { $0.path.joined(separator: ".") }
}

/// Finds a value by a dot path. Numeric segments index arrays.
func lookup(_ path: String, in input: JSONValue) -> JSONValue? {
    var node: JSONValue? = input
    for segment in path.split(separator: ".", omittingEmptySubsequences: false) {
        guard let current = node else { return nil }
        node = child(of: current, String(segment))
    }
    return node
}

private func child(of node: JSONValue, _ segment: String) -> JSONValue? {
    switch node {
    case .object(let fields):
        return fields[segment]
    case .array(let items):
        guard let index = Int(segment), items.indices.contains(index) else { return nil }
        return items[index]
    default:
        return nil
    }
}

/// The field name for messages: "_" and "." become spaces.
func displayName(_ path: String) -> String {
    path.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: ".", with: " ")
}

/// Formats a limit: whole numbers without ".0".
func formatNumber(_ value: Double) -> String {
    if value.isFinite && value.rounded() == value && abs(value) < 1e15 {
        return String(Int(value))
    }
    return String(value)
}

/// True for a missing-like value: null, a blank string or an empty array or object.
func isEmpty(_ value: JSONValue) -> Bool {
    switch value {
    case .null: return true
    case .string(let text): return text.allSatisfy(\.isWhitespace)
    case .array(let items): return items.isEmpty
    case .object(let fields): return fields.isEmpty
    default: return false
    }
}

/// The value as a number: ints, doubles and numeric strings.
func numberValue(_ value: JSONValue) -> Double? {
    switch value {
    case .int(let number): return Double(number)
    case .double(let number): return number
    case .string(let text): return isNumericText(text) ? Double(text) : nil
    default: return nil
    }
}

func isIntegerText(_ text: String) -> Bool {
    var digits = Substring(text)
    if let first = digits.first, first == "+" || first == "-" { digits = digits.dropFirst() }
    return !digits.isEmpty && digits.allSatisfy { $0.isASCII && $0.isNumber }
}

private func isNumericText(_ text: String) -> Bool {
    guard !text.isEmpty,
          text.allSatisfy({ $0.isASCII && ($0.isNumber || "+-.eE".contains($0)) }),
          text.contains(where: { $0.isNumber }),
          let number = Double(text)
    else { return false }
    return number.isFinite
}

enum SizeType {
    case numeric, array, string
}

/// The message type for min, max and between, as in Laravel.
func sizeType(_ context: RuleContext) -> SizeType {
    if context.hasNumericRule { return .numeric }
    switch context.value {
    case .array, .object: return .array
    default: return .string
    }
}

/// The size for min, max and between: a number, a count of elements or a count of characters.
func size(_ context: RuleContext) -> Double {
    guard let value = context.value else { return 0 }
    if context.hasNumericRule, let number = numberValue(value) {
        return number
    }
    switch value {
    case .array(let items): return Double(items.count)
    case .object(let fields): return Double(fields.count)
    case .string(let text): return Double(text.count)
    default: return Double(value.stringValue?.count ?? 0)
    }
}

func isEmail(_ text: String) -> Bool {
    let parts = text.split(separator: "@", omittingEmptySubsequences: false)
    guard parts.count == 2, !text.contains(where: \.isWhitespace) else { return false }
    let local = parts[0]
    let domain = parts[1]
    guard !local.isEmpty, !domain.isEmpty, !local.hasPrefix("."), !local.hasSuffix(".") else { return false }
    let labels = domain.split(separator: ".", omittingEmptySubsequences: false)
    return labels.allSatisfy { label in
        !label.isEmpty && !label.hasPrefix("-") && !label.hasSuffix("-")
            && label.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" }
    }
}

func isUUID(_ text: String) -> Bool {
    let groups = text.split(separator: "-", omittingEmptySubsequences: false)
    guard groups.map(\.count) == [8, 4, 4, 4, 12] else { return false }
    return groups.allSatisfy { $0.allSatisfy { $0.isASCII && $0.isHexDigit } }
}
