// Contract tests for session. Turn each disabled ("todo") test into a real one before you implement.

import Testing
@testable import LaraswiftSession

@Suite("session.makeSession")
struct MakeSessionContract {
    @Test("with nil, makes a new 40-character id and empty data", .disabled("todo"))
    func withNilMakesANew40CharacterIdAndEmptyData() async throws {}

    @Test("with a record, keeps its id and data", .disabled("todo"))
    func withARecordKeepsItsIdAndData() async throws {}
}

@Suite("session.id")
struct IdContract {
    @Test("is 40 letters and digits for a new session", .disabled("todo"))
    func is40LettersAndDigitsForANewSession() async throws {}
}

@Suite("session.all")
struct AllContract {
    @Test("leaves out _token, _flash, _old_input and errors", .disabled("todo"))
    func leavesOutTokenFlashOldInputAndErrors() async throws {}
}

@Suite("session.get")
struct GetContract {
    @Test("returns nil for a missing key", .disabled("todo"))
    func returnsNilForAMissingKey() async throws {}
}

@Suite("session.put")
struct PutContract {
    @Test("makes the parent objects of a dot path when they are missing", .disabled("todo"))
    func makesTheParentObjectsOfADotPathWhenTheyAreMissing() async throws {}
}

@Suite("session.forget")
struct ForgetContract {
    @Test("does nothing for a missing key", .disabled("todo"))
    func doesNothingForAMissingKey() async throws {}
}

@Suite("session.pull")
struct PullContract {
    @Test("get returns nil for key after the call", .disabled("todo"))
    func getReturnsNilForKeyAfterTheCall() async throws {}
}

@Suite("session.flash")
struct FlashContract {
    @Test("the value is in the next request and is gone in the request after it", .disabled("todo"))
    func theValueIsInTheNextRequestAndIsGoneInTheRequestAfterIt() async throws {}
}

@Suite("session.flashInput")
struct FlashInputContract {
    @Test("old returns these values in the next request", .disabled("todo"))
    func oldReturnsTheseValuesInTheNextRequest() async throws {}
}

@Suite("session.old")
struct OldContract {
    @Test("returns nil when no input was flashed", .disabled("todo"))
    func returnsNilWhenNoInputWasFlashed() async throws {}
}

@Suite("session.flashErrors")
struct FlashErrorsContract {
    @Test("errors(bag:) returns them in the next request", .disabled("todo"))
    func errorsBagReturnsThemInTheNextRequest() async throws {}
}

@Suite("session.errors")
struct ErrorsContract {
    @Test("returns an empty dictionary when there are none", .disabled("todo"))
    func returnsAnEmptyDictionaryWhenThereAreNone() async throws {}
}

@Suite("session.token")
struct TokenContract {
    @Test("makes and stores a 40-character token the first time", .disabled("todo"))
    func makesAndStoresA40CharacterTokenTheFirstTime() async throws {}

    @Test("returns the same token until regenerateToken", .disabled("todo"))
    func returnsTheSameTokenUntilRegeneratetoken() async throws {}
}

@Suite("session.regenerateToken")
struct RegenerateTokenContract {
    @Test("token returns a different value after the call", .disabled("todo"))
    func tokenReturnsADifferentValueAfterTheCall() async throws {}
}

@Suite("session.record")
struct RecordContract {
    @Test("removes the flash data of the previous request and keeps the flash data of this request for the next one", .disabled("todo"))
    func removesTheFlashDataOfThePreviousRequestAndKeepsTheFlashDataO() async throws {}

    @Test("returns the id, the data and expiresAt", .disabled("todo"))
    func returnsTheIdTheDataAndExpiresat() async throws {}
}

@Suite("session.requestSession")
struct RequestSessionContract {
    @Test("returns the Session attached as a request attribute", .disabled("todo"))
    func returnsTheSessionAttachedAsARequestAttribute() async throws {}

    @Test("stops the program with a message to add the web middleware when there is none (a programming error)", .disabled("todo"))
    func stopsTheProgramWithAMessageToAddTheWebMiddlewareWhenThereIsN() async throws {}
}

@Suite("session.makeMemoryStore")
struct MakeMemoryStoreContract {
    @Test("read returns nil for any token", .disabled("todo"))
    func readReturnsNilForAnyToken() async throws {}
}

@Suite("session.memoryRead")
struct MemoryReadContract {
    @Test("returns the record written for the id", .disabled("todo"))
    func returnsTheRecordWrittenForTheId() async throws {}

    @Test("returns nil when the record has expired by clock.now()", .disabled("todo"))
    func returnsNilWhenTheRecordHasExpiredByClockNow() async throws {}
}

@Suite("session.memoryWrite")
struct MemoryWriteContract {
    @Test("returns the record id as the token", .disabled("todo"))
    func returnsTheRecordIdAsTheToken() async throws {}
}

@Suite("session.memoryDestroy")
struct MemoryDestroyContract {
    @Test("read returns nil for the token after the call", .disabled("todo"))
    func readReturnsNilForTheTokenAfterTheCall() async throws {}
}

@Suite("session.makeCookieStore")
struct MakeCookieStoreContract {
    @Test("uses the encrypter for every token", .disabled("todo"))
    func usesTheEncrypterForEveryToken() async throws {}
}

@Suite("session.cookieRead")
struct CookieReadContract {
    @Test("returns the record that write encoded", .disabled("todo"))
    func returnsTheRecordThatWriteEncoded() async throws {}

    @Test("returns nil for a token that does not decrypt, and for an expired record", .disabled("todo"))
    func returnsNilForATokenThatDoesNotDecryptAndForAnExpiredRecord() async throws {}
}

@Suite("session.cookieWrite")
struct CookieWriteContract {
    @Test("returns an encrypted token", .disabled("todo"))
    func returnsAnEncryptedToken() async throws {}

    @Test("rejects a token longer than 4096 bytes with SessionTooLargeError", .disabled("todo"))
    func rejectsATokenLongerThan4096BytesWithSessiontoolargeerror() async throws {}
}

@Suite("session.cookieDestroy")
struct CookieDestroyContract {
    @Test("does not fail", .disabled("todo"))
    func doesNotFail() async throws {}
}

@Suite("session invariants")
struct Invariants {
    @Test("Session is safe to read and change from many tasks at the same time.", .disabled("todo"))
    func sessionIsSafeToReadAndChangeFromManyTasksAtTheSameTime() async throws {}
}
