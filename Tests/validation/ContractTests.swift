// Contract tests for validation. Turn each disabled ("todo") test into a real one before you implement.

import Testing
@testable import LaraswiftValidation

@Suite("validation.validate")
struct ValidateContract {
    @Test("returns an empty dictionary when every rule passes", .disabled("todo"))
    func returnsAnEmptyDictionaryWhenEveryRulePasses() async throws {}

    @Test("returns the failed messages for each field, in rule order", .disabled("todo"))
    func returnsTheFailedMessagesForEachFieldInRuleOrder() async throws {}

    @Test("applies a rule for \"items.*.name\" to each element and reports the field as \"items.0.name\"", .disabled("todo"))
    func appliesARuleForItemsNameToEachElementAndReportsTheFieldAsIte() async throws {}

    @Test("skips the other rules of a field that is missing unless the field has required or accepted", .disabled("todo"))
    func skipsTheOtherRulesOfAFieldThatIsMissingUnlessTheFieldHasRequ() async throws {}

    @Test("uses Laravel's English messages and the field name with _ and . as spaces (\"The first name field is required.\")", .disabled("todo"))
    func usesLaravelSEnglishMessagesAndTheFieldNameWithAndAsSpacesThe() async throws {}
}

@Suite("validation.validateRequest")
struct ValidateRequestContract {
    @Test("throws ValidationError with all messages when a rule fails", .disabled("todo"))
    func throwsValidationerrorWithAllMessagesWhenARuleFails() async throws {}

    @Test("returns the decoded T when all rules pass", .disabled("todo"))
    func returnsTheDecodedTWhenAllRulesPass() async throws {}
}

@Suite("validation.required")
struct RequiredContract {
    @Test("fails for a missing value, null, an empty or blank string and an empty array", .disabled("todo"))
    func failsForAMissingValueNullAnEmptyOrBlankStringAndAnEmptyArray() async throws {}
}

@Suite("validation.nullable")
struct NullableContract {
    @Test("skips the other rules when the value is null or an empty string", .disabled("todo"))
    func skipsTheOtherRulesWhenTheValueIsNullOrAnEmptyString() async throws {}
}

@Suite("validation.sometimes")
struct SometimesContract {
    @Test("skips all rules when the field is missing, also required", .disabled("todo"))
    func skipsAllRulesWhenTheFieldIsMissingAlsoRequired() async throws {}
}

@Suite("validation.string")
struct StringContract {
    @Test("fails for numbers, Booleans, arrays and objects in JSON input", .disabled("todo"))
    func failsForNumbersBooleansArraysAndObjectsInJsonInput() async throws {}
}

@Suite("validation.integer")
struct IntegerContract {
    @Test("passes for an int and for a string such as \"42\" or \"-3\"", .disabled("todo"))
    func passesForAnIntAndForAStringSuchAs42Or3() async throws {}
}

@Suite("validation.numeric")
struct NumericContract {
    @Test("passes for int, double and numeric strings such as \"4.5\"", .disabled("todo"))
    func passesForIntDoubleAndNumericStringsSuchAs45() async throws {}
}

@Suite("validation.boolean")
struct BooleanContract {
    @Test("passes for true, false, 1, 0, \"1\", \"0\", \"true\" and \"false\"", .disabled("todo"))
    func passesForTrueFalse1010TrueAndFalse() async throws {}
}

@Suite("validation.array")
struct ArrayContract {
    @Test("fails for scalar values", .disabled("todo"))
    func failsForScalarValues() async throws {}
}

@Suite("validation.email")
struct EmailContract {
    @Test("passes for name@example.com and fails for text without one @ and a domain", .disabled("todo"))
    func passesForNameExampleComAndFailsForTextWithoutOneAndADomain() async throws {}
}

@Suite("validation.url")
struct UrlContract {
    @Test("fails for text without a scheme and host", .disabled("todo"))
    func failsForTextWithoutASchemeAndHost() async throws {}
}

@Suite("validation.uuid")
struct UuidContract {
    @Test("passes for the 8-4-4-4-12 hex form in any letter case", .disabled("todo"))
    func passesForThe844412HexFormInAnyLetterCase() async throws {}
}

@Suite("validation.accepted")
struct AcceptedContract {
    @Test("fails for a missing field", .disabled("todo"))
    func failsForAMissingField() async throws {}
}

@Suite("validation.confirmed")
struct ConfirmedContract {
    @Test("fails when the confirmation field is missing or different", .disabled("todo"))
    func failsWhenTheConfirmationFieldIsMissingOrDifferent() async throws {}
}

@Suite("validation.min")
struct MinContract {
    @Test("compares characters for text, the value for numbers when the field has integer or numeric, and the count for arrays", .disabled("todo"))
    func comparesCharactersForTextTheValueForNumbersWhenTheFieldHasIn() async throws {}
}

@Suite("validation.max")
struct MaxContract {
    @Test("uses the same size as min", .disabled("todo"))
    func usesTheSameSizeAsMin() async throws {}
}

@Suite("validation.between")
struct BetweenContract {
    @Test("uses the same size as min", .disabled("todo"))
    func usesTheSameSizeAsMin() async throws {}
}

@Suite("validation.oneOf")
struct OneOfContract {
    @Test("compares the stringValue of the input", .disabled("todo"))
    func comparesTheStringvalueOfTheInput() async throws {}
}

@Suite("validation.regex")
struct RegexContract {
    @Test("fails for values that are not text", .disabled("todo"))
    func failsForValuesThatAreNotText() async throws {}
}

@Suite("validation.same")
struct SameContract {
    @Test("fails when the other field is different or missing", .disabled("todo"))
    func failsWhenTheOtherFieldIsDifferentOrMissing() async throws {}
}

@Suite("validation.custom")
struct CustomContract {
    @Test("fails with message (\":attribute\" is replaced) when check returns false", .disabled("todo"))
    func failsWithMessageAttributeIsReplacedWhenCheckReturnsFalse() async throws {}
}

@Suite("validation.withMessage")
struct WithMessageContract {
    @Test("replaces :attribute with the field name", .disabled("todo"))
    func replacesAttributeWithTheFieldName() async throws {}
}
