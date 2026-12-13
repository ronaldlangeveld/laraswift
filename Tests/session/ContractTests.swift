// Contract tests for session.

import Foundation
import LaraswiftClock
import LaraswiftEncryption
import LaraswiftHttp
import Testing
@testable import LaraswiftSession

private let start = Date(timeIntervalSince1970: 1_700_000_000)

private func isAlphanumeric(_ text: String) -> Bool {
    text.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) && $0.isASCII }
}

/// Ends the request and starts the next one with the stored record.
private func nextRequest(_ session: Session) -> Session {
    Session(record: session.record(expiresAt: start.addingTimeInterval(3600)))
}

private func makeEncrypter() -> Encrypter {
    Encrypter(key: EncryptionKey.generate(), cipher: .aes256CBC, previousKeys: [])
}

@Suite("session.makeSession")
struct MakeSessionContract {
    @Test("with nil, makes a new 40-character id and empty data")
    func withNilMakesANew40CharacterIdAndEmptyData() async throws {
        let session = Session(record: nil)
        #expect(session.id.count == 40)
        #expect(session.all.isEmpty)
        #expect(session.record(expiresAt: start).data.allSatisfy { $0.key == "_flash" })
    }

    @Test("with a record, keeps its id and data")
    func withARecordKeepsItsIdAndData() async throws {
        let record = SessionRecord(id: "abc", data: ["name": "Taylor"], expiresAt: start)
        let session = Session(record: record)
        #expect(session.id == "abc")
        #expect(session.all == ["name": "Taylor"])
    }
}

@Suite("session.id")
struct IdContract {
    @Test("is 40 letters and digits for a new session")
    func is40LettersAndDigitsForANewSession() async throws {
        let a = Session(record: nil)
        let b = Session(record: nil)
        #expect(a.id.count == 40)
        #expect(isAlphanumeric(a.id))
        #expect(a.id != b.id)
    }
}

@Suite("session.all")
struct AllContract {
    @Test("leaves out _token, _flash, _old_input and errors")
    func leavesOutTokenFlashOldInputAndErrors() async throws {
        let session = Session(record: nil)
        session.put("name", "Taylor")
        _ = session.token
        session.flash("status", "Saved")
        session.flashInput(["email": "a@b.c"])
        session.flashErrors(["email": ["Required"]], bag: "default")
        #expect(session.all == ["name": "Taylor", "status": "Saved"])
    }
}

@Suite("session.get")
struct GetContract {
    @Test("returns nil for a missing key")
    func returnsNilForAMissingKey() async throws {
        let session = Session(record: nil)
        session.put("user", ["name": "Taylor"])
        #expect(session.get("missing") == nil)
        #expect(session.get("user.missing") == nil)
        #expect(session.get("user.name") == "Taylor")
    }
}

@Suite("session.put")
struct PutContract {
    @Test("makes the parent objects of a dot path when they are missing")
    func makesTheParentObjectsOfADotPathWhenTheyAreMissing() async throws {
        let session = Session(record: nil)
        session.put("a.b.c", 1)
        #expect(session.get("a") == ["b": ["c": 1]])
        #expect(session.get("a.b.c") == 1)
        session.put("a.b.d", 2)
        #expect(session.get("a.b") == ["c": 1, "d": 2])
    }
}

@Suite("session.forget")
struct ForgetContract {
    @Test("does nothing for a missing key")
    func doesNothingForAMissingKey() async throws {
        let session = Session(record: nil)
        session.put("user.name", "Taylor")
        session.forget("missing")
        session.forget("user.missing")
        session.forget("other.deep.key")
        #expect(session.all == ["user": ["name": "Taylor"]])
        session.forget("user.name")
        #expect(session.get("user.name") == nil)
    }
}

@Suite("session.pull")
struct PullContract {
    @Test("get returns nil for key after the call")
    func getReturnsNilForKeyAfterTheCall() async throws {
        let session = Session(record: nil)
        session.put("code", "1234")
        #expect(session.pull("code") == "1234")
        #expect(session.get("code") == nil)
        #expect(session.pull("code") == nil)
    }
}

@Suite("session.flash")
struct FlashContract {
    @Test("the value is in the next request and is gone in the request after it")
    func theValueIsInTheNextRequestAndIsGoneInTheRequestAfterIt() async throws {
        let first = Session(record: nil)
        first.flash("status", "Saved")
        #expect(first.get("status") == "Saved")
        let second = nextRequest(first)
        #expect(second.get("status") == "Saved")
        let third = nextRequest(second)
        #expect(third.get("status") == nil)
    }
}

@Suite("session.flashInput")
struct FlashInputContract {
    @Test("old returns these values in the next request")
    func oldReturnsTheseValuesInTheNextRequest() async throws {
        let first = Session(record: nil)
        first.flashInput(["email": "a@b.c", "address": ["city": "Oslo"]])
        let second = nextRequest(first)
        #expect(second.old("email") == "a@b.c")
        #expect(second.old("address.city") == "Oslo")
        #expect(nextRequest(second).old("email") == nil)
    }
}

@Suite("session.old")
struct OldContract {
    @Test("returns nil when no input was flashed")
    func returnsNilWhenNoInputWasFlashed() async throws {
        let session = Session(record: nil)
        #expect(session.old("email") == nil)
    }
}

@Suite("session.flashErrors")
struct FlashErrorsContract {
    @Test("errors(bag:) returns them in the next request")
    func errorsBagReturnsThemInTheNextRequest() async throws {
        let first = Session(record: nil)
        first.flashErrors(["email": ["The email is required."]], bag: "default")
        first.flashErrors(["name": ["Too short."]], bag: "login")
        let second = nextRequest(first)
        #expect(second.errors(bag: "default") == ["email": ["The email is required."]])
        #expect(second.errors(bag: "login") == ["name": ["Too short."]])
        #expect(nextRequest(second).errors(bag: "default").isEmpty)
    }
}

@Suite("session.errors")
struct ErrorsContract {
    @Test("returns an empty dictionary when there are none")
    func returnsAnEmptyDictionaryWhenThereAreNone() async throws {
        let session = Session(record: nil)
        #expect(session.errors(bag: "default").isEmpty)
        session.flashErrors(["email": ["x"]], bag: "default")
        #expect(session.errors(bag: "other").isEmpty)
    }
}

@Suite("session.token")
struct TokenContract {
    @Test("makes and stores a 40-character token the first time")
    func makesAndStoresA40CharacterTokenTheFirstTime() async throws {
        let session = Session(record: nil)
        let token = session.token
        #expect(token.count == 40)
        #expect(isAlphanumeric(token))
        let record = session.record(expiresAt: start)
        #expect(record.data["_token"] == .string(token))
    }

    @Test("returns the same token until regenerateToken")
    func returnsTheSameTokenUntilRegeneratetoken() async throws {
        let session = Session(record: nil)
        let token = session.token
        #expect(session.token == token)
        #expect(nextRequest(session).token == token)
    }
}

@Suite("session.regenerateToken")
struct RegenerateTokenContract {
    @Test("token returns a different value after the call")
    func tokenReturnsADifferentValueAfterTheCall() async throws {
        let session = Session(record: nil)
        let token = session.token
        session.regenerateToken()
        #expect(session.token != token)
        #expect(session.token.count == 40)
    }
}

@Suite("session.record")
struct RecordContract {
    @Test("removes the flash data of the previous request and keeps the flash data of this request for the next one")
    func removesTheFlashDataOfThePreviousRequestAndKeepsTheFlashDataO() async throws {
        let first = Session(record: nil)
        first.flash("a", 1)
        let second = nextRequest(first)
        second.flash("b", 2)
        let record = second.record(expiresAt: start)
        #expect(record.data["a"] == nil)
        #expect(record.data["b"] == 2)
        #expect(record.data["_flash"] == ["new": [], "old": ["b"]])
    }

    @Test("returns the id, the data and expiresAt")
    func returnsTheIdTheDataAndExpiresat() async throws {
        let session = Session(record: SessionRecord(id: "xyz", data: [:], expiresAt: start))
        session.put("name", "Taylor")
        let expires = start.addingTimeInterval(7200)
        let record = session.record(expiresAt: expires)
        #expect(record.id == "xyz")
        #expect(record.data["name"] == "Taylor")
        #expect(record.expiresAt == expires)
    }
}

@Suite("session.requestSession")
struct RequestSessionContract {
    @Test("returns the Session attached as a request attribute")
    func returnsTheSessionAttachedAsARequestAttribute() async throws {
        var request = Request(method: .get, uri: "/", headers: [:], body: [], services: Services())
        let session = Session(record: nil)
        request.setAttribute(session)
        #expect(request.session === session)
        let copy = request
        copy.session.put("shared", true)
        #expect(session.get("shared") == true)
    }

    @Test("stops the program with a message to add the web middleware when there is none (a programming error)")
    func stopsTheProgramWithAMessageToAddTheWebMiddlewareWhenThereIsN() async throws {
        await #expect(processExitsWith: .failure) {
            let request = Request(method: .get, uri: "/", headers: [:], body: [], services: Services())
            _ = request.session
        }
    }
}

@Suite("session.makeMemoryStore")
struct MakeMemoryStoreContract {
    @Test("read returns nil for any token")
    func readReturnsNilForAnyToken() async throws {
        let store = MemorySessionStore(clock: TestClock(start))
        #expect(try await store.read("anything") == nil)
        #expect(try await store.read("") == nil)
    }
}

@Suite("session.memoryRead")
struct MemoryReadContract {
    @Test("returns the record written for the id")
    func returnsTheRecordWrittenForTheId() async throws {
        let store = MemorySessionStore(clock: TestClock(start))
        let record = SessionRecord(id: "id1", data: ["a": 1], expiresAt: start.addingTimeInterval(60))
        let token = try await store.write(record)
        #expect(try await store.read(token) == record)
    }

    @Test("returns nil when the record has expired by clock.now()")
    func returnsNilWhenTheRecordHasExpiredByClockNow() async throws {
        let clock = TestClock(start)
        let store = MemorySessionStore(clock: clock)
        let record = SessionRecord(id: "id1", data: [:], expiresAt: start.addingTimeInterval(60))
        _ = try await store.write(record)
        clock.advance(by: 61)
        #expect(try await store.read("id1") == nil)
    }
}

@Suite("session.memoryWrite")
struct MemoryWriteContract {
    @Test("returns the record id as the token")
    func returnsTheRecordIdAsTheToken() async throws {
        let store = MemorySessionStore(clock: TestClock(start))
        let record = SessionRecord(id: "my-id", data: [:], expiresAt: start.addingTimeInterval(60))
        #expect(try await store.write(record) == "my-id")
    }
}

@Suite("session.memoryDestroy")
struct MemoryDestroyContract {
    @Test("read returns nil for the token after the call")
    func readReturnsNilForTheTokenAfterTheCall() async throws {
        let store = MemorySessionStore(clock: TestClock(start))
        let token = try await store.write(SessionRecord(id: "x", data: [:], expiresAt: start.addingTimeInterval(60)))
        try await store.destroy(token)
        #expect(try await store.read(token) == nil)
    }
}

@Suite("session.makeCookieStore")
struct MakeCookieStoreContract {
    @Test("uses the encrypter for every token")
    func usesTheEncrypterForEveryToken() async throws {
        let encrypter = makeEncrypter()
        let store = CookieSessionStore(encrypter: encrypter, clock: TestClock(start))
        let record = SessionRecord(id: "id", data: ["a": 1], expiresAt: start.addingTimeInterval(60))
        let token = try await store.write(record)
        let json = try encrypter.decryptString(token)
        #expect(json.contains("\"id\":\"id\""))
        let other = CookieSessionStore(encrypter: makeEncrypter(), clock: TestClock(start))
        #expect(try await other.read(token) == nil)
    }
}

@Suite("session.cookieRead")
struct CookieReadContract {
    @Test("returns the record that write encoded")
    func returnsTheRecordThatWriteEncoded() async throws {
        let store = CookieSessionStore(encrypter: makeEncrypter(), clock: TestClock(start))
        let record = SessionRecord(
            id: "id",
            data: ["user": ["name": "Taylor", "admin": true], "n": 3],
            expiresAt: start.addingTimeInterval(120)
        )
        let token = try await store.write(record)
        #expect(try await store.read(token) == record)
    }

    @Test("returns nil for a token that does not decrypt, and for an expired record")
    func returnsNilForATokenThatDoesNotDecryptAndForAnExpiredRecord() async throws {
        let clock = TestClock(start)
        let store = CookieSessionStore(encrypter: makeEncrypter(), clock: clock)
        #expect(try await store.read("not-a-payload") == nil)
        let token = try await store.write(SessionRecord(id: "id", data: [:], expiresAt: start.addingTimeInterval(60)))
        clock.advance(by: 61)
        #expect(try await store.read(token) == nil)
    }
}

@Suite("session.cookieWrite")
struct CookieWriteContract {
    @Test("returns an encrypted token")
    func returnsAnEncryptedToken() async throws {
        let store = CookieSessionStore(encrypter: makeEncrypter(), clock: TestClock(start))
        let token = try await store.write(SessionRecord(id: "id", data: ["secret": "value"], expiresAt: start.addingTimeInterval(60)))
        #expect(!token.contains("secret"))
        #expect(!token.contains("value"))
        #expect(!token.isEmpty)
    }

    @Test("rejects a token longer than 4096 bytes with SessionTooLargeError")
    func rejectsATokenLongerThan4096BytesWithSessiontoolargeerror() async throws {
        let store = CookieSessionStore(encrypter: makeEncrypter(), clock: TestClock(start))
        let big = String(repeating: "x", count: 4096)
        await #expect(throws: SessionTooLargeError()) {
            _ = try await store.write(SessionRecord(id: "id", data: ["big": .string(big)], expiresAt: start.addingTimeInterval(60)))
        }
    }
}

@Suite("session.cookieDestroy")
struct CookieDestroyContract {
    @Test("does not fail")
    func doesNotFail() async throws {
        let store = CookieSessionStore(encrypter: makeEncrypter(), clock: TestClock(start))
        try await store.destroy("anything")
    }
}

@Suite("session invariants")
struct Invariants {
    @Test("Session is safe to read and change from many tasks at the same time.")
    func sessionIsSafeToReadAndChangeFromManyTasksAtTheSameTime() async throws {
        let session = Session(record: nil)
        await withTaskGroup(of: Void.self) { group in
            for index in 0..<200 {
                group.addTask {
                    session.put("items.k\(index)", .int(index))
                    _ = session.get("items")
                    _ = session.token
                    session.flash("f\(index % 10)", .int(index))
                }
            }
        }
        guard case .object(let items)? = session.get("items") else {
            Issue.record("items is not an object")
            return
        }
        #expect(items.count == 200)
    }
}
