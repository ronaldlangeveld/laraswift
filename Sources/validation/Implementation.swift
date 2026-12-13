import Foundation
import LaraswiftHttp

/// Checks input against rules.
public func validate(
    _ input: JSONValue,
    rules: [String: [Rule]],
    services: Services
) async throws -> [String: [String]] {
    var errors: [String: [String]] = [:]
    for pattern in rules.keys.sorted() {
        let fieldRules = rules[pattern] ?? []
        for path in expandPath(pattern, in: input) {
            let messages = try await checkField(path: path, rules: fieldRules, input: input, services: services)
            if !messages.isEmpty {
                errors[path, default: []].append(contentsOf: messages)
            }
        }
    }
    return errors
}

extension Request {

    /// Validates the request input, then decodes it.
    public func validate<T: Validatable>(_ type: T.Type) async throws -> T {
        let errors = try await LaraswiftValidation.validate(input, rules: T.rules, services: services)
        if !errors.isEmpty {
            throw ValidationError(errors: errors)
        }
        return try decode(T.self)
    }
}

/// One validation rule with its message.
public struct Rule: Sendable {
    /// What the validator must know about the rule, apart from its check.
    enum Kind: Sendable {
        case plain
        /// Runs also when the value is missing (required, accepted).
        case implicit
        case nullable
        case sometimes
        /// Makes min, max and between compare numbers (integer, numeric).
        case numericType
    }

    let kind: Kind
    let run: @Sendable (RuleContext) async throws -> Bool
    let template: @Sendable (RuleContext) -> String
    let replacements: [String: String]

    init(
        kind: Kind = .plain,
        message: String,
        replacements: [String: String] = [:],
        run: @escaping @Sendable (RuleContext) async throws -> Bool
    ) {
        self.init(kind: kind, template: { _ in message }, replacements: replacements, run: run)
    }

    init(
        kind: Kind = .plain,
        template: @escaping @Sendable (RuleContext) -> String,
        replacements: [String: String] = [:],
        run: @escaping @Sendable (RuleContext) async throws -> Bool
    ) {
        self.kind = kind
        self.template = template
        self.replacements = replacements
        self.run = run
    }

    /// The field must be present and not empty.
    public static var required: Rule {
        Rule(kind: .implicit, message: "The :attribute field is required.") { context in
            guard let value = context.value else { return false }
            return !isEmpty(value)
        }
    }

    /// The field may be null.
    public static var nullable: Rule {
        Rule(kind: .nullable, message: "") { _ in true }
    }

    /// Checks the field only when it is present.
    public static var sometimes: Rule {
        Rule(kind: .sometimes, message: "") { _ in true }
    }

    /// The value must be text.
    public static var string: Rule {
        Rule(message: "The :attribute field must be a string.") { context in
            if case .string = context.value { return true }
            return false
        }
    }

    /// The value must be a whole number.
    public static var integer: Rule {
        Rule(kind: .numericType, message: "The :attribute field must be an integer.") { context in
            switch context.value {
            case .int: return true
            case .double(let number): return number.isFinite && number.rounded() == number
            case .string(let text): return isIntegerText(text)
            default: return false
            }
        }
    }

    /// The value must be a number.
    public static var numeric: Rule {
        Rule(kind: .numericType, message: "The :attribute field must be a number.") { context in
            context.value.flatMap(numberValue) != nil
        }
    }

    /// The value must be a Boolean.
    public static var boolean: Rule {
        Rule(message: "The :attribute field must be true or false.") { context in
            switch context.value {
            case .bool: return true
            case .int(let number): return number == 0 || number == 1
            case .string(let text): return ["0", "1", "true", "false"].contains(text)
            default: return false
            }
        }
    }

    /// The value must be an array or an object.
    public static var array: Rule {
        Rule(message: "The :attribute field must be an array.") { context in
            switch context.value {
            case .array, .object: return true
            default: return false
            }
        }
    }

    /// The value must be an email address.
    public static var email: Rule {
        Rule(message: "The :attribute field must be a valid email address.") { context in
            guard case .string(let text) = context.value else { return false }
            return isEmail(text)
        }
    }

    /// The value must be an http or https URL.
    public static var url: Rule {
        Rule(message: "The :attribute field must be a valid URL.") { context in
            guard case .string(let text) = context.value,
                  !text.contains(where: \.isWhitespace),
                  let components = URLComponents(string: text),
                  let scheme = components.scheme?.lowercased(),
                  scheme == "http" || scheme == "https",
                  let host = components.host, !host.isEmpty
            else { return false }
            return true
        }
    }

    /// The value must be a UUID.
    public static var uuid: Rule {
        Rule(message: "The :attribute field must be a valid UUID.") { context in
            guard case .string(let text) = context.value else { return false }
            return isUUID(text)
        }
    }

    /// The value must be yes, on, 1 or true.
    public static var accepted: Rule {
        Rule(kind: .implicit, message: "The :attribute field must be accepted.") { context in
            switch context.value {
            case .bool(let flag): return flag
            case .int(let number): return number == 1
            case .string(let text): return ["yes", "on", "1", "true"].contains(text)
            default: return false
            }
        }
    }

    /// The field must equal <field>_confirmation.
    public static var confirmed: Rule {
        Rule(message: "The :attribute field confirmation does not match.") { context in
            guard let other = lookup(context.path + "_confirmation", in: context.input) else { return false }
            return other == context.value
        }
    }

    /// A lower size limit.
    public static func min(_ value: Double) -> Rule {
        Rule(
            template: { context in
                switch sizeType(context) {
                case .numeric: "The :attribute field must be at least :min."
                case .array: "The :attribute field must have at least :min items."
                case .string: "The :attribute field must be at least :min characters."
                }
            },
            replacements: [":min": formatNumber(value)]
        ) { context in
            size(context) >= value
        }
    }

    /// An upper size limit.
    public static func max(_ value: Double) -> Rule {
        Rule(
            template: { context in
                switch sizeType(context) {
                case .numeric: "The :attribute field must not be greater than :max."
                case .array: "The :attribute field must not have more than :max items."
                case .string: "The :attribute field must not be greater than :max characters."
                }
            },
            replacements: [":max": formatNumber(value)]
        ) { context in
            size(context) <= value
        }
    }

    /// A size range (inclusive).
    public static func between(_ min: Double, _ max: Double) -> Rule {
        Rule(
            template: { context in
                switch sizeType(context) {
                case .numeric: "The :attribute field must be between :min and :max."
                case .array: "The :attribute field must have between :min and :max items."
                case .string: "The :attribute field must be between :min and :max characters."
                }
            },
            replacements: [":min": formatNumber(min), ":max": formatNumber(max)]
        ) { context in
            let size = size(context)
            return size >= min && size <= max
        }
    }

    /// The value must be one of values (Laravel in).
    public static func oneOf(_ values: [String]) -> Rule {
        Rule(message: "The selected :attribute is invalid.") { context in
            guard let text = context.value?.stringValue else { return false }
            return values.contains(text)
        }
    }

    /// The value must match a regular expression.
    public static func regex(_ pattern: String) -> Rule {
        Rule(message: "The :attribute field format is invalid.") { context in
            guard case .string(let text) = context.value,
                  let expression = try? NSRegularExpression(pattern: pattern)
            else { return false }
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            return expression.firstMatch(in: text, range: range) != nil
        }
    }

    /// The value must equal another field.
    public static func same(_ field: String) -> Rule {
        Rule(
            message: "The :attribute field must match :other.",
            replacements: [":other": displayName(field)]
        ) { context in
            guard let other = lookup(field, in: context.input) else { return false }
            return other == context.value
        }
    }

    /// An app-defined rule.
    public static func custom(_ message: String, _ check: @escaping @Sendable (JSONValue) -> Bool) -> Rule {
        Rule(message: message) { context in
            check(context.value ?? .null)
        }
    }

    /// A rule with an async check that can use the app services (for example the database).
    public static func check(
        _ message: String,
        _ check: @escaping @Sendable (JSONValue, Services) async throws -> Bool
    ) -> Rule {
        Rule(message: message) { context in
            try await check(context.value ?? .null, context.services)
        }
    }

    /// A copy of the rule with another message.
    public func message(_ text: String) -> Rule {
        Rule(kind: kind, message: text, replacements: replacements, run: run)
    }

    /// The final message for a field.
    func render(_ context: RuleContext) -> String {
        var text = template(context)
        for key in replacements.keys.sorted(by: { $0.count > $1.count }) {
            text = text.replacingOccurrences(of: key, with: replacements[key] ?? "")
        }
        return text.replacingOccurrences(of: ":attribute", with: displayName(context.path))
    }
}
