// Contract tests for validation.

import Foundation
import HTTPTypes
import LaraswiftHttp
import Testing
@testable import LaraswiftValidation

/// Validates one field "f" with value and returns its messages.
private func messages(_ value: JSONValue?, _ rules: [Rule], field: String = "f") async throws -> [String] {
    var input: [String: JSONValue] = [:]
    if let value { input[field] = value }
    return try await validated(.object(input), rules: [field: rules])[field] ?? []
}

private func passes(_ value: JSONValue?, _ rules: [Rule]) async throws -> Bool {
    try await messages(value, rules).isEmpty
}

/// Validates with empty services.
private func validated(_ input: JSONValue, rules: [String: [Rule]]) async throws -> [String: [String]] {
    try await validate(input, rules: rules, services: Services())
}

private func jsonRequest(_ body: String) -> Request {
    Request(
        method: .post,
        uri: "/users",
        headers: [.contentType: "application/json", .accept: "application/json"],
        body: Array(body.utf8),
        services: Services()
    )
}

private struct SignUp: Validatable, Equatable {
    let name: String
    let age: Int

    static var rules: [String: [Rule]] {
        ["name": [.required, .string, .max(10)], "age": [.required, .integer, .min(18)]]
    }
}

@Suite("validation.validate")
struct ValidateContract {
    @Test("returns an empty dictionary when every rule passes")
    func returnsAnEmptyDictionaryWhenEveryRulePasses() async throws {
        let input: JSONValue = ["email": "a@example.com", "age": 30, "tags": ["x", "y"]]
        let errors = try await validated(input, rules: [
            "email": [.required, .email],
            "age": [.required, .integer, .between(18, 99)],
            "tags": [.array, .min(1)],
            "tags.*": [.string],
        ])
        #expect(errors.isEmpty)
    }

    @Test("returns the failed messages for each field, in rule order")
    func returnsTheFailedMessagesForEachFieldInRuleOrder() async throws {
        let input: JSONValue = ["name": 5, "code": "ab"]
        let errors = try await validated(input, rules: [
            "name": [.string, .min(3), .email],
            "code": [.regex("^[0-9]+$"), .max(1)],
            "title": [.required],
        ])
        #expect(errors == [
            "name": [
                "The name field must be a string.",
                "The name field must be at least 3 characters.",
                "The name field must be a valid email address.",
            ],
            "code": [
                "The code field format is invalid.",
                "The code field must not be greater than 1 characters.",
            ],
            "title": ["The title field is required."],
        ])
    }

    @Test("applies a rule for \"items.*.name\" to each element and reports the field as \"items.0.name\"")
    func appliesARuleForItemsNameToEachElementAndReportsTheFieldAsIte() async throws {
        let input: JSONValue = ["items": [["name": ""], ["name": "ok"], ["other": 1]]]
        let errors = try await validated(input, rules: ["items.*.name": [.required, .string]])
        #expect(errors == [
            "items.0.name": ["The items 0 name field is required."],
            "items.2.name": ["The items 2 name field is required."],
        ])

        let objectInput: JSONValue = ["prices": ["b": "x", "a": 2]]
        #expect(try await validated(objectInput, rules: ["prices.*": [.numeric]]) == [
            "prices.b": ["The prices b field must be a number."],
        ])

        // No elements: nothing to check.
        #expect(try await validated(["items": []], rules: ["items.*.name": [.required]]).isEmpty)
    }

    @Test("skips the other rules of a field that is missing unless the field has required or accepted")
    func skipsTheOtherRulesOfAFieldThatIsMissingUnlessTheFieldHasRequ() async throws {
        #expect(try await passes(nil, [.string, .email, .min(3)]))
        #expect(try await messages(nil, [.required, .string]) == ["The f field is required."])
        #expect(try await messages(nil, [.accepted]) == ["The f field must be accepted."])
    }

    @Test("uses Laravel's English messages and the field name with _ and . as spaces (\"The first name field is required.\")")
    func usesLaravelSEnglishMessagesAndTheFieldNameWithAndAsSpacesThe() async throws {
        let errors = try await validated(["address": [:]], rules: [
            "first_name": [.required],
            "address.city": [.required],
        ])
        #expect(errors["first_name"] == ["The first name field is required."])
        #expect(errors["address.city"] == ["The address city field is required."])
        #expect(try await messages("x", [.boolean, .uuid, .url, .oneOf(["a"])]) == [
            "The f field must be true or false.",
            "The f field must be a valid UUID.",
            "The f field must be a valid URL.",
            "The selected f is invalid.",
        ])
    }
}

@Suite("validation.validateRequest")
struct ValidateRequestContract {
    @Test("throws ValidationError with all messages when a rule fails")
    func throwsValidationerrorWithAllMessagesWhenARuleFails() async throws {
        let request = jsonRequest(#"{"name": "A very long name", "age": 12}"#)
        await #expect(throws: ValidationError(errors: [
            "name": ["The name field must not be greater than 10 characters."],
            "age": ["The age field must be at least 18."],
        ])) {
            try await request.validate(SignUp.self)
        }
    }

    @Test("returns the decoded T when all rules pass")
    func returnsTheDecodedTWhenAllRulesPass() async throws {
        let request = jsonRequest(#"{"name": "Ada", "age": 36}"#)
        #expect(try await request.validate(SignUp.self) == SignUp(name: "Ada", age: 36))
    }
}

@Suite("validation.required")
struct RequiredContract {
    @Test("fails for a missing value, null, an empty or blank string and an empty array")
    func failsForAMissingValueNullAnEmptyOrBlankStringAndAnEmptyArray() async throws {
        for value: JSONValue? in [nil, .null, "", "   ", []] {
            #expect(try await messages(value, [.required]) == ["The f field is required."])
        }
        for value: JSONValue in ["a", 0, false, ["x"]] {
            #expect(try await passes(value, [.required]))
        }
    }
}

@Suite("validation.nullable")
struct NullableContract {
    @Test("skips the other rules when the value is null or an empty string")
    func skipsTheOtherRulesWhenTheValueIsNullOrAnEmptyString() async throws {
        #expect(try await passes(.null, [.nullable, .string, .email]))
        #expect(try await passes("", [.nullable, .integer, .min(3)]))
        #expect(try await messages(.null, [.string]) == ["The f field must be a string."])
        #expect(try await messages(5, [.nullable, .string]) == ["The f field must be a string."])
    }
}

@Suite("validation.sometimes")
struct SometimesContract {
    @Test("skips all rules when the field is missing, also required")
    func skipsAllRulesWhenTheFieldIsMissingAlsoRequired() async throws {
        #expect(try await passes(nil, [.sometimes, .required, .string]))
        #expect(try await messages("", [.sometimes, .required]) == ["The f field is required."])
        #expect(try await messages(3, [.sometimes, .string]) == ["The f field must be a string."])
    }
}

@Suite("validation.string")
struct StringContract {
    @Test("fails for numbers, Booleans, arrays and objects in JSON input")
    func failsForNumbersBooleansArraysAndObjectsInJsonInput() async throws {
        for value: JSONValue in [1, 1.5, true, ["a"], ["k": "v"]] {
            #expect(try await messages(value, [.string]) == ["The f field must be a string."])
        }
        #expect(try await passes("text", [.string]))
    }
}

@Suite("validation.integer")
struct IntegerContract {
    @Test("passes for an int and for a string such as \"42\" or \"-3\"")
    func passesForAnIntAndForAStringSuchAs42Or3() async throws {
        for value: JSONValue in [42, "42", "-3"] {
            #expect(try await passes(value, [.integer]))
        }
        for value: JSONValue in [4.5, "4.5", "abc", true] {
            #expect(try await messages(value, [.integer]) == ["The f field must be an integer."])
        }
    }
}

@Suite("validation.numeric")
struct NumericContract {
    @Test("passes for int, double and numeric strings such as \"4.5\"")
    func passesForIntDoubleAndNumericStringsSuchAs45() async throws {
        for value: JSONValue in [3, 4.5, "4.5", "-2", "1e3"] {
            #expect(try await passes(value, [.numeric]))
        }
        for value: JSONValue in ["abc", "inf", true, ["1"]] {
            #expect(try await messages(value, [.numeric]) == ["The f field must be a number."])
        }
    }
}

@Suite("validation.boolean")
struct BooleanContract {
    @Test("passes for true, false, 1, 0, \"1\", \"0\", \"true\" and \"false\"")
    func passesForTrueFalse1010TrueAndFalse() async throws {
        for value: JSONValue in [true, false, 1, 0, "1", "0", "true", "false"] {
            #expect(try await passes(value, [.boolean]))
        }
        for value: JSONValue in [2, "yes", 0.5] {
            #expect(try await messages(value, [.boolean]) == ["The f field must be true or false."])
        }
    }
}

@Suite("validation.array")
struct ArrayContract {
    @Test("fails for scalar values")
    func failsForScalarValues() async throws {
        for value: JSONValue in ["a", 1, 1.5, true, .null] {
            #expect(try await messages(value, [.array]) == ["The f field must be an array."])
        }
        #expect(try await passes([1, 2], [.array]))
        #expect(try await passes(["k": 1], [.array]))
    }
}

@Suite("validation.email")
struct EmailContract {
    @Test("passes for name@example.com and fails for text without one @ and a domain")
    func passesForNameExampleComAndFailsForTextWithoutOneAndADomain() async throws {
        #expect(try await passes("name@example.com", [.email]))
        for value: JSONValue in ["name", "name@", "@example.com", "a@b@example.com", "a b@example.com", 5] {
            #expect(try await messages(value, [.email]) == ["The f field must be a valid email address."])
        }
    }
}

@Suite("validation.url")
struct UrlContract {
    @Test("fails for text without a scheme and host")
    func failsForTextWithoutASchemeAndHost() async throws {
        #expect(try await passes("https://example.com/path?q=1", [.url]))
        #expect(try await passes("http://localhost:8080", [.url]))
        for value: JSONValue in ["example.com", "https://", "ftp://example.com", "/path", 3] {
            #expect(try await messages(value, [.url]) == ["The f field must be a valid URL."])
        }
    }
}

@Suite("validation.uuid")
struct UuidContract {
    @Test("passes for the 8-4-4-4-12 hex form in any letter case")
    func passesForThe844412HexFormInAnyLetterCase() async throws {
        #expect(try await passes("123e4567-e89b-12d3-a456-426614174000", [.uuid]))
        #expect(try await passes("123E4567-E89B-12D3-A456-426614174000", [.uuid]))
        for value: JSONValue in ["123e4567e89b12d3a456426614174000", "123e4567-e89b-12d3-a456-42661417400g", 1] {
            #expect(try await messages(value, [.uuid]) == ["The f field must be a valid UUID."])
        }
    }
}

@Suite("validation.accepted")
struct AcceptedContract {
    @Test("fails for a missing field")
    func failsForAMissingField() async throws {
        #expect(try await messages(nil, [.accepted]) == ["The f field must be accepted."])
        for value: JSONValue in ["yes", "on", "1", 1, true, "true"] {
            #expect(try await passes(value, [.accepted]))
        }
        for value: JSONValue in ["no", 0, false] {
            #expect(try await passes(value, [.accepted]) == false)
        }
    }
}

@Suite("validation.confirmed")
struct ConfirmedContract {
    @Test("fails when the confirmation field is missing or different")
    func failsWhenTheConfirmationFieldIsMissingOrDifferent() async throws {
        let rules: [String: [Rule]] = ["password": [.confirmed]]
        let message = ["password": ["The password field confirmation does not match."]]
        #expect(try await validated(["password": "secret"], rules: rules) == message)
        #expect(try await validated(["password": "secret", "password_confirmation": "other"], rules: rules) == message)
        #expect(try await validated(["password": "secret", "password_confirmation": "secret"], rules: rules).isEmpty)
    }
}

@Suite("validation.min")
struct MinContract {
    @Test("compares characters for text, the value for numbers when the field has integer or numeric, and the count for arrays")
    func comparesCharactersForTextTheValueForNumbersWhenTheFieldHasIn() async throws {
        #expect(try await passes("abc", [.min(3)]))
        #expect(try await messages("ab", [.min(3)]) == ["The f field must be at least 3 characters."])
        #expect(try await passes("10", [.integer, .min(5)]))
        #expect(try await messages(4, [.numeric, .min(5)]) == ["The f field must be at least 5."])
        #expect(try await messages(2.5, [.numeric, .min(2.75)]) == ["The f field must be at least 2.75."])
        // Without integer or numeric, "10" is text with 2 characters.
        #expect(try await passes("10", [.min(5)]) == false)
        #expect(try await messages([1], [.array, .min(2)]) == ["The f field must have at least 2 items."])
        #expect(try await passes([1, 2], [.min(2)]))
    }
}

@Suite("validation.max")
struct MaxContract {
    @Test("uses the same size as min")
    func usesTheSameSizeAsMin() async throws {
        #expect(try await passes("abc", [.max(3)]))
        #expect(try await messages("abcd", [.max(3)]) == ["The f field must not be greater than 3 characters."])
        #expect(try await messages(11, [.integer, .max(10)]) == ["The f field must not be greater than 10."])
        #expect(try await messages([1, 2, 3], [.max(2)]) == ["The f field must not have more than 2 items."])
    }
}

@Suite("validation.between")
struct BetweenContract {
    @Test("uses the same size as min")
    func usesTheSameSizeAsMin() async throws {
        #expect(try await passes("abc", [.between(3, 5)]))
        #expect(try await passes(5, [.integer, .between(3, 5)]))
        #expect(try await messages("ab", [.between(3, 5)]) == ["The f field must be between 3 and 5 characters."])
        #expect(try await messages(6, [.integer, .between(3, 5)]) == ["The f field must be between 3 and 5."])
        #expect(try await messages([1], [.between(2, 4)]) == ["The f field must have between 2 and 4 items."])
    }
}

@Suite("validation.oneOf")
struct OneOfContract {
    @Test("compares the stringValue of the input")
    func comparesTheStringvalueOfTheInput() async throws {
        let rule = Rule.oneOf(["draft", "published", "3"])
        #expect(try await passes("draft", [rule]))
        #expect(try await passes(3, [rule]))
        #expect(try await messages("deleted", [rule]) == ["The selected f is invalid."])
        #expect(try await passes(["draft"], [rule]) == false)
    }
}

@Suite("validation.regex")
struct RegexContract {
    @Test("fails for values that are not text")
    func failsForValuesThatAreNotText() async throws {
        #expect(try await passes("abc123", [.regex("^[a-z]+[0-9]+$")]))
        #expect(try await messages(123, [.regex("^[0-9]+$")]) == ["The f field format is invalid."])
        #expect(try await messages("123a", [.regex("^[0-9]+$")]) == ["The f field format is invalid."])
        // An invalid pattern fails the rule.
        #expect(try await passes("abc", [.regex("([a-z")]) == false)
    }
}

@Suite("validation.same")
struct SameContract {
    @Test("fails when the other field is different or missing")
    func failsWhenTheOtherFieldIsDifferentOrMissing() async throws {
        let rules: [String: [Rule]] = ["new_email": [.same("account.email")]]
        let message = ["new_email": ["The new email field must match account email."]]
        #expect(try await validated(["new_email": "a@x.io"], rules: rules) == message)
        #expect(try await validated(["new_email": "a@x.io", "account": ["email": "b@x.io"]], rules: rules) == message)
        #expect(try await validated(["new_email": "a@x.io", "account": ["email": "a@x.io"]], rules: rules).isEmpty)
    }
}

@Suite("validation.custom")
struct CustomContract {
    @Test("fails with message (\":attribute\" is replaced) when check returns false")
    func failsWithMessageAttributeIsReplacedWhenCheckReturnsFalse() async throws {
        let even = Rule.custom("The :attribute must be even.") { value in
            if case .int(let number) = value { return number % 2 == 0 }
            return false
        }
        #expect(try await validated(["page_count": 3], rules: ["page_count": [even]]) == [
            "page_count": ["The page count must be even."],
        ])
        #expect(try await passes(4, [even]))
    }
}

@Suite("validation.withMessage")
struct WithMessageContract {
    @Test("replaces :attribute with the field name")
    func replacesAttributeWithTheFieldName() async throws {
        let rules: [String: [Rule]] = [
            "user.first_name": [Rule.required.message("Please enter the :attribute.")],
            "age": [Rule.min(18).message("You must be :min or older (:attribute).")],
        ]
        #expect(try await validated(["age": "1"], rules: rules) == [
            "user.first_name": ["Please enter the user first name."],
            "age": ["You must be 18 or older (age)."],
        ])
        // The copy keeps the check.
        #expect(try await validated(["user": ["first_name": "Ada"]], rules: ["user.first_name": [Rule.required.message("x")]]).isEmpty)
    }
}

/// A service for the check tests.
private struct Directory: Sendable {
    let taken: Set<String>
}

private struct CheckFailure: Error, Equatable {}

@Suite("validation.check")
struct CheckContract {
    @Test("fails with message (\":attribute\" is replaced) when check returns false")
    func failsWithMessageAttributeIsReplacedWhenCheckReturnsFalse() async throws {
        let unique = Rule.check("The :attribute has already been taken.") { value, services in
            let directory = services.require(Directory.self)
            return !directory.taken.contains(value.stringValue ?? "")
        }
        var services = Services()
        services.set(Directory(taken: ["ada@example.com"]))

        let taken = try await validate(["user_email": "ada@example.com"], rules: ["user_email": [unique]], services: services)
        #expect(taken == ["user_email": ["The user email has already been taken."]])

        let free = try await validate(["user_email": "bob@example.com"], rules: ["user_email": [unique]], services: services)
        #expect(free.isEmpty)
    }

    @Test("is skipped, like the other rules, when the field is missing and not required")
    func isSkippedLikeTheOtherRulesWhenTheFieldIsMissingAndNotRequire() async throws {
        let calls = Counter()
        let rule = Rule.check("Never.") { _, _ in
            calls.increment()
            return false
        }
        // Missing and not required: skipped.
        #expect(try await validated([:], rules: ["f": [rule]]).isEmpty)
        #expect(calls.value == 0)
        // Missing and required: required fails and stops the other rules.
        #expect(try await validated([:], rules: ["f": [.required, rule]]) == ["f": ["The f field is required."]])
        #expect(calls.value == 0)
        // Present: the check runs.
        #expect(try await validated(["f": "x"], rules: ["f": [rule]]) == ["f": ["Never."]])
        #expect(calls.value == 1)
    }

    @Test("receives the value and the services that validate was given")
    func receivesTheValueAndTheServicesThatValidateWasGiven() async throws {
        var services = Services()
        services.set(Directory(taken: ["x"]))
        let rule = Rule.check("Bad.") { value, services in
            value == "x" && services.get(Directory.self)?.taken == ["x"]
        }
        let errors = try await validate(["f": "x"], rules: ["f": [rule]], services: services)
        #expect(errors.isEmpty)
    }
}

@Suite("validation.validate.checks")
struct ValidateChecksContract {
    @Test("runs the Rule.check checks with the given services and throws the first error that a check throws")
    func runsTheRuleCheckChecksWithTheGivenServicesAndThrowsTheFirstError() async throws {
        let failing = Rule.check("x") { _, _ in throw CheckFailure() }
        await #expect(throws: CheckFailure()) {
            try await validate(["f": "x"], rules: ["f": [failing]], services: Services())
        }
    }

    @Test("passes request.services to the rules")
    func passesRequestServicesToTheRules() async throws {
        struct Form: Validatable, Equatable {
            let name: String
            static var rules: [String: [Rule]] {
                ["name": [.required, .check("The :attribute is taken.") { value, services in
                    !(services.get(Directory.self)?.taken.contains(value.stringValue ?? "") ?? false)
                }]]
            }
        }
        var services = Services()
        services.set(Directory(taken: ["Ada"]))
        func request(_ body: String) -> Request {
            Request(
                method: .post,
                uri: "/users",
                headers: [.contentType: "application/json", .accept: "application/json"],
                body: Array(body.utf8),
                services: services
            )
        }
        await #expect(throws: ValidationError(errors: ["name": ["The name is taken."]])) {
            try await request(#"{"name": "Ada"}"#).validate(Form.self)
        }
        #expect(try await request(#"{"name": "Bob"}"#).validate(Form.self) == Form(name: "Bob"))
    }
}

/// A thread-safe counter for the check tests.
private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.withLock { count } }
    func increment() { lock.withLock { count += 1 } }
}
