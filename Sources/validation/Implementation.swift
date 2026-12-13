import LaraswiftHttp

/// Checks input against rules.
public func validate(_ input: JSONValue, rules: [String: [Rule]]) -> [String: [String]] {
    fatalError("NOT_IMPLEMENTED: validation.validate")
}

extension Request {

    /// Validates the request input, then decodes it.
    public func validate<T: Validatable>(_ type: T.Type) throws -> T {
        fatalError("NOT_IMPLEMENTED: validation.validateRequest")
    }
}

/// One validation rule with its message.
public struct Rule: Sendable {
    // stored properties

    /// The field must be present and not empty.
    public static var required: Rule {
        fatalError("NOT_IMPLEMENTED: validation.required")
    }

    /// The field may be null.
    public static var nullable: Rule {
        fatalError("NOT_IMPLEMENTED: validation.nullable")
    }

    /// Checks the field only when it is present.
    public static var sometimes: Rule {
        fatalError("NOT_IMPLEMENTED: validation.sometimes")
    }

    /// The value must be text.
    public static var string: Rule {
        fatalError("NOT_IMPLEMENTED: validation.string")
    }

    /// The value must be a whole number.
    public static var integer: Rule {
        fatalError("NOT_IMPLEMENTED: validation.integer")
    }

    /// The value must be a number.
    public static var numeric: Rule {
        fatalError("NOT_IMPLEMENTED: validation.numeric")
    }

    /// The value must be a Boolean.
    public static var boolean: Rule {
        fatalError("NOT_IMPLEMENTED: validation.boolean")
    }

    /// The value must be an array or an object.
    public static var array: Rule {
        fatalError("NOT_IMPLEMENTED: validation.array")
    }

    /// The value must be an email address.
    public static var email: Rule {
        fatalError("NOT_IMPLEMENTED: validation.email")
    }

    /// The value must be an http or https URL.
    public static var url: Rule {
        fatalError("NOT_IMPLEMENTED: validation.url")
    }

    /// The value must be a UUID.
    public static var uuid: Rule {
        fatalError("NOT_IMPLEMENTED: validation.uuid")
    }

    /// The value must be yes, on, 1 or true.
    public static var accepted: Rule {
        fatalError("NOT_IMPLEMENTED: validation.accepted")
    }

    /// The field must equal <field>_confirmation.
    public static var confirmed: Rule {
        fatalError("NOT_IMPLEMENTED: validation.confirmed")
    }

    /// A lower size limit.
    public static func min(_ value: Double) -> Rule {
        fatalError("NOT_IMPLEMENTED: validation.min")
    }

    /// An upper size limit.
    public static func max(_ value: Double) -> Rule {
        fatalError("NOT_IMPLEMENTED: validation.max")
    }

    /// A size range (inclusive).
    public static func between(_ min: Double, _ max: Double) -> Rule {
        fatalError("NOT_IMPLEMENTED: validation.between")
    }

    /// The value must be one of values (Laravel in).
    public static func oneOf(_ values: [String]) -> Rule {
        fatalError("NOT_IMPLEMENTED: validation.oneOf")
    }

    /// The value must match a regular expression.
    public static func regex(_ pattern: String) -> Rule {
        fatalError("NOT_IMPLEMENTED: validation.regex")
    }

    /// The value must equal another field.
    public static func same(_ field: String) -> Rule {
        fatalError("NOT_IMPLEMENTED: validation.same")
    }

    /// An app-defined rule.
    public static func custom(_ message: String, _ check: @escaping @Sendable (JSONValue) -> Bool) -> Rule {
        fatalError("NOT_IMPLEMENTED: validation.custom")
    }

    /// A copy of the rule with another message.
    public func message(_ text: String) -> Rule {
        fatalError("NOT_IMPLEMENTED: validation.withMessage")
    }
}
