// Contract tests for validation.

import HTTPTypes
import LaraswiftHttp
import Testing
@testable import LaraswiftValidation

/// Validates one field "f" with value and returns its messages.
private func messages(_ value: JSONValue?, _ rules: [Rule], field: String = "f") -> [String] {
    var input: [String: JSONValue] = [:]
    if let value { input[field] = value }
    return validate(.object(input), rules: [field: rules])[field] ?? []
}

private func passes(_ value: JSONValue?, _ rules: [Rule]) -> Bool {
    messages(value, rules).isEmpty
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
        let errors = validate(input, rules: [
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
        let errors = validate(input, rules: [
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
        let errors = validate(input, rules: ["items.*.name": [.required, .string]])
        #expect(errors == [
            "items.0.name": ["The items 0 name field is required."],
            "items.2.name": ["The items 2 name field is required."],
        ])

        let objectInput: JSONValue = ["prices": ["b": "x", "a": 2]]
        #expect(validate(objectInput, rules: ["prices.*": [.numeric]]) == [
            "prices.b": ["The prices b field must be a number."],
        ])

        // No elements: nothing to check.
        #expect(validate(["items": []], rules: ["items.*.name": [.required]]).isEmpty)
    }

    @Test("skips the other rules of a field that is missing unless the field has required or accepted")
    func skipsTheOtherRulesOfAFieldThatIsMissingUnlessTheFieldHasRequ() async throws {
        #expect(passes(nil, [.string, .email, .min(3)]))
        #expect(messages(nil, [.required, .string]) == ["The f field is required."])
        #expect(messages(nil, [.accepted]) == ["The f field must be accepted."])
    }

    @Test("uses Laravel's English messages and the field name with _ and . as spaces (\"The first name field is required.\")")
    func usesLaravelSEnglishMessagesAndTheFieldNameWithAndAsSpacesThe() async throws {
        let errors = validate(["address": [:]], rules: [
            "first_name": [.required],
            "address.city": [.required],
        ])
        #expect(errors["first_name"] == ["The first name field is required."])
        #expect(errors["address.city"] == ["The address city field is required."])
        #expect(messages("x", [.boolean, .uuid, .url, .oneOf(["a"])]) == [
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
        #expect(throws: ValidationError(errors: [
            "name": ["The name field must not be greater than 10 characters."],
            "age": ["The age field must be at least 18."],
        ])) {
            try request.validate(SignUp.self)
        }
    }

    @Test("returns the decoded T when all rules pass")
    func returnsTheDecodedTWhenAllRulesPass() async throws {
        let request = jsonRequest(#"{"name": "Ada", "age": 36}"#)
        #expect(try request.validate(SignUp.self) == SignUp(name: "Ada", age: 36))
    }
}

@Suite("validation.required")
struct RequiredContract {
    @Test("fails for a missing value, null, an empty or blank string and an empty array")
    func failsForAMissingValueNullAnEmptyOrBlankStringAndAnEmptyArray() async throws {
        for value: JSONValue? in [nil, .null, "", "   ", []] {
            #expect(messages(value, [.required]) == ["The f field is required."])
        }
        for value: JSONValue in ["a", 0, false, ["x"]] {
            #expect(passes(value, [.required]))
        }
    }
}

@Suite("validation.nullable")
struct NullableContract {
    @Test("skips the other rules when the value is null or an empty string")
    func skipsTheOtherRulesWhenTheValueIsNullOrAnEmptyString() async throws {
        #expect(passes(.null, [.nullable, .string, .email]))
        #expect(passes("", [.nullable, .integer, .min(3)]))
        #expect(messages(.null, [.string]) == ["The f field must be a string."])
        #expect(messages(5, [.nullable, .string]) == ["The f field must be a string."])
    }
}

@Suite("validation.sometimes")
struct SometimesContract {
    @Test("skips all rules when the field is missing, also required")
    func skipsAllRulesWhenTheFieldIsMissingAlsoRequired() async throws {
        #expect(passes(nil, [.sometimes, .required, .string]))
        #expect(messages("", [.sometimes, .required]) == ["The f field is required."])
        #expect(messages(3, [.sometimes, .string]) == ["The f field must be a string."])
    }
}

@Suite("validation.string")
struct StringContract {
    @Test("fails for numbers, Booleans, arrays and objects in JSON input")
    func failsForNumbersBooleansArraysAndObjectsInJsonInput() async throws {
        for value: JSONValue in [1, 1.5, true, ["a"], ["k": "v"]] {
            #expect(messages(value, [.string]) == ["The f field must be a string."])
        }
        #expect(passes("text", [.string]))
    }
}

@Suite("validation.integer")
struct IntegerContract {
    @Test("passes for an int and for a string such as \"42\" or \"-3\"")
    func passesForAnIntAndForAStringSuchAs42Or3() async throws {
        for value: JSONValue in [42, "42", "-3"] {
            #expect(passes(value, [.integer]))
        }
        for value: JSONValue in [4.5, "4.5", "abc", true] {
            #expect(messages(value, [.integer]) == ["The f field must be an integer."])
        }
    }
}

@Suite("validation.numeric")
struct NumericContract {
    @Test("passes for int, double and numeric strings such as \"4.5\"")
    func passesForIntDoubleAndNumericStringsSuchAs45() async throws {
        for value: JSONValue in [3, 4.5, "4.5", "-2", "1e3"] {
            #expect(passes(value, [.numeric]))
        }
        for value: JSONValue in ["abc", "inf", true, ["1"]] {
            #expect(messages(value, [.numeric]) == ["The f field must be a number."])
        }
    }
}

@Suite("validation.boolean")
struct BooleanContract {
    @Test("passes for true, false, 1, 0, \"1\", \"0\", \"true\" and \"false\"")
    func passesForTrueFalse1010TrueAndFalse() async throws {
        for value: JSONValue in [true, false, 1, 0, "1", "0", "true", "false"] {
            #expect(passes(value, [.boolean]))
        }
        for value: JSONValue in [2, "yes", 0.5] {
            #expect(messages(value, [.boolean]) == ["The f field must be true or false."])
        }
    }
}

@Suite("validation.array")
struct ArrayContract {
    @Test("fails for scalar values")
    func failsForScalarValues() async throws {
        for value: JSONValue in ["a", 1, 1.5, true, .null] {
            #expect(messages(value, [.array]) == ["The f field must be an array."])
        }
        #expect(passes([1, 2], [.array]))
        #expect(passes(["k": 1], [.array]))
    }
}

@Suite("validation.email")
struct EmailContract {
    @Test("passes for name@example.com and fails for text without one @ and a domain")
    func passesForNameExampleComAndFailsForTextWithoutOneAndADomain() async throws {
        #expect(passes("name@example.com", [.email]))
        for value: JSONValue in ["name", "name@", "@example.com", "a@b@example.com", "a b@example.com", 5] {
            #expect(messages(value, [.email]) == ["The f field must be a valid email address."])
        }
    }
}

@Suite("validation.url")
struct UrlContract {
    @Test("fails for text without a scheme and host")
    func failsForTextWithoutASchemeAndHost() async throws {
        #expect(passes("https://example.com/path?q=1", [.url]))
        #expect(passes("http://localhost:8080", [.url]))
        for value: JSONValue in ["example.com", "https://", "ftp://example.com", "/path", 3] {
            #expect(messages(value, [.url]) == ["The f field must be a valid URL."])
        }
    }
}

@Suite("validation.uuid")
struct UuidContract {
    @Test("passes for the 8-4-4-4-12 hex form in any letter case")
    func passesForThe844412HexFormInAnyLetterCase() async throws {
        #expect(passes("123e4567-e89b-12d3-a456-426614174000", [.uuid]))
        #expect(passes("123E4567-E89B-12D3-A456-426614174000", [.uuid]))
        for value: JSONValue in ["123e4567e89b12d3a456426614174000", "123e4567-e89b-12d3-a456-42661417400g", 1] {
            #expect(messages(value, [.uuid]) == ["The f field must be a valid UUID."])
        }
    }
}

@Suite("validation.accepted")
struct AcceptedContract {
    @Test("fails for a missing field")
    func failsForAMissingField() async throws {
        #expect(messages(nil, [.accepted]) == ["The f field must be accepted."])
        for value: JSONValue in ["yes", "on", "1", 1, true, "true"] {
            #expect(passes(value, [.accepted]))
        }
        for value: JSONValue in ["no", 0, false] {
            #expect(!passes(value, [.accepted]))
        }
    }
}

@Suite("validation.confirmed")
struct ConfirmedContract {
    @Test("fails when the confirmation field is missing or different")
    func failsWhenTheConfirmationFieldIsMissingOrDifferent() async throws {
        let rules: [String: [Rule]] = ["password": [.confirmed]]
        let message = ["password": ["The password field confirmation does not match."]]
        #expect(validate(["password": "secret"], rules: rules) == message)
        #expect(validate(["password": "secret", "password_confirmation": "other"], rules: rules) == message)
        #expect(validate(["password": "secret", "password_confirmation": "secret"], rules: rules).isEmpty)
    }
}

@Suite("validation.min")
struct MinContract {
    @Test("compares characters for text, the value for numbers when the field has integer or numeric, and the count for arrays")
    func comparesCharactersForTextTheValueForNumbersWhenTheFieldHasIn() async throws {
        #expect(passes("abc", [.min(3)]))
        #expect(messages("ab", [.min(3)]) == ["The f field must be at least 3 characters."])
        #expect(passes("10", [.integer, .min(5)]))
        #expect(messages(4, [.numeric, .min(5)]) == ["The f field must be at least 5."])
        #expect(messages(2.5, [.numeric, .min(2.75)]) == ["The f field must be at least 2.75."])
        // Without integer or numeric, "10" is text with 2 characters.
        #expect(!passes("10", [.min(5)]))
        #expect(messages([1], [.array, .min(2)]) == ["The f field must have at least 2 items."])
        #expect(passes([1, 2], [.min(2)]))
    }
}

@Suite("validation.max")
struct MaxContract {
    @Test("uses the same size as min")
    func usesTheSameSizeAsMin() async throws {
        #expect(passes("abc", [.max(3)]))
        #expect(messages("abcd", [.max(3)]) == ["The f field must not be greater than 3 characters."])
        #expect(messages(11, [.integer, .max(10)]) == ["The f field must not be greater than 10."])
        #expect(messages([1, 2, 3], [.max(2)]) == ["The f field must not have more than 2 items."])
    }
}

@Suite("validation.between")
struct BetweenContract {
    @Test("uses the same size as min")
    func usesTheSameSizeAsMin() async throws {
        #expect(passes("abc", [.between(3, 5)]))
        #expect(passes(5, [.integer, .between(3, 5)]))
        #expect(messages("ab", [.between(3, 5)]) == ["The f field must be between 3 and 5 characters."])
        #expect(messages(6, [.integer, .between(3, 5)]) == ["The f field must be between 3 and 5."])
        #expect(messages([1], [.between(2, 4)]) == ["The f field must have between 2 and 4 items."])
    }
}

@Suite("validation.oneOf")
struct OneOfContract {
    @Test("compares the stringValue of the input")
    func comparesTheStringvalueOfTheInput() async throws {
        let rule = Rule.oneOf(["draft", "published", "3"])
        #expect(passes("draft", [rule]))
        #expect(passes(3, [rule]))
        #expect(messages("deleted", [rule]) == ["The selected f is invalid."])
        #expect(!passes(["draft"], [rule]))
    }
}

@Suite("validation.regex")
struct RegexContract {
    @Test("fails for values that are not text")
    func failsForValuesThatAreNotText() async throws {
        #expect(passes("abc123", [.regex("^[a-z]+[0-9]+$")]))
        #expect(messages(123, [.regex("^[0-9]+$")]) == ["The f field format is invalid."])
        #expect(messages("123a", [.regex("^[0-9]+$")]) == ["The f field format is invalid."])
        // An invalid pattern fails the rule.
        #expect(!passes("abc", [.regex("([a-z")]))
    }
}

@Suite("validation.same")
struct SameContract {
    @Test("fails when the other field is different or missing")
    func failsWhenTheOtherFieldIsDifferentOrMissing() async throws {
        let rules: [String: [Rule]] = ["new_email": [.same("account.email")]]
        let message = ["new_email": ["The new email field must match account email."]]
        #expect(validate(["new_email": "a@x.io"], rules: rules) == message)
        #expect(validate(["new_email": "a@x.io", "account": ["email": "b@x.io"]], rules: rules) == message)
        #expect(validate(["new_email": "a@x.io", "account": ["email": "a@x.io"]], rules: rules).isEmpty)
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
        #expect(validate(["page_count": 3], rules: ["page_count": [even]]) == [
            "page_count": ["The page count must be even."],
        ])
        #expect(passes(4, [even]))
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
        #expect(validate(["age": "1"], rules: rules) == [
            "user.first_name": ["Please enter the user first name."],
            "age": ["You must be 18 or older (age)."],
        ])
        // The copy keeps the check.
        #expect(validate(["user": ["first_name": "Ada"]], rules: ["user.first_name": [Rule.required.message("x")]]).isEmpty)
    }
}

@Suite("validation.check")
struct CheckContract {
    @Test("fails with message (\":attribute\" is replaced) when check returns false", .disabled("todo"))
    func failsWithMessageAttributeIsReplacedWhenCheckReturnsFalse() async throws {}

    @Test("is skipped, like the other rules, when the field is missing and not required", .disabled("todo"))
    func isSkippedLikeTheOtherRulesWhenTheFieldIsMissingAndNotRequire() async throws {}
}
