// Contract tests for hashing.

import Foundation
import Testing
@testable import LaraswiftHashing

/// Made with Apache `htpasswd -nbBC 4 user secret` (htpasswd writes $2y$, as PHP password_hash does).
private let htpasswdHash = "$2y$04$m7hpePgtnr93ZeF9TfcPAeN8/zq/xbGL6bHjrUR2kNHt1OLNfLlGi"
/// Made with Apache `htpasswd -nbBC 10 user secret`. Same output format as Laravel Hash::make (cost 10).
private let htpasswdHashCost10 = "$2y$10$oJITpgSev3Uf5O3tL34A4.Zu7z/l1DRO8CIC9Ul46bxFDjXfQznIa"
/// Known $2a$ test vector for the password "U*U" (OpenBSD / John the Ripper bcrypt test set).
private let openBSDVector2a = "$2a$05$CCCCCCCCCCCCCCCCCCCCC.E5YPO9kmyuRGyh0XouQYb4YMJKvyOeW"

@Suite("hashing.makeHasher")
struct MakeHasherContract {
    @Test("accepts rounds from 4 to 31")
    func acceptsRoundsFrom4To31() async throws {
        for rounds in 4...31 {
            #expect(throws: Never.self) { _ = try BcryptHasher(rounds: rounds) }
        }
    }

    @Test("rejects other rounds with InvalidRoundsError")
    func rejectsOtherRoundsWithInvalidroundserror() async throws {
        for rounds in [Int.min, -1, 0, 1, 3, 32, 100, Int.max] {
            #expect(throws: InvalidRoundsError()) { _ = try BcryptHasher(rounds: rounds) }
        }
    }
}

@Suite("hashing.make")
struct MakeContract {
    @Test("returns a hash that starts with $2y$ and the configured rounds, as Laravel Hash::make does")
    func returnsAHashThatStartsWith2yAndTheConfiguredRoundsAsLaravelH() async throws {
        let hash4 = await (try BcryptHasher(rounds: 4)).make("secret")
        #expect(hash4.hasPrefix("$2y$04$"))
        #expect(hash4.count == 60)

        let hash10 = await (try BcryptHasher(rounds: 10)).make("secret")
        #expect(hash10.hasPrefix("$2y$10$"))
        #expect(hash10.count == 60)
    }

    @Test("returns a different hash for the same password on each call")
    func returnsADifferentHashForTheSamePasswordOnEachCall() async throws {
        let hasher = try BcryptHasher(rounds: 4)
        let first = await hasher.make("secret")
        let second = await hasher.make("secret")
        #expect(first != second)
        #expect(await hasher.check("secret", against: first))
        #expect(await hasher.check("secret", against: second))
    }
}

@Suite("hashing.check")
struct CheckContract {
    @Test("returns true for the password of a hash that Laravel or PHP password_hash made")
    func returnsTrueForThePasswordOfAHashThatLaravelOrPhpPasswordHash() async throws {
        let hasher = try BcryptHasher(rounds: 4)
        #expect(await hasher.check("secret", against: htpasswdHash))
        // The cost in the hash is used, not the configured rounds.
        #expect(await hasher.check("secret", against: htpasswdHashCost10))
        #expect(await !hasher.check("Secret", against: htpasswdHashCost10))
    }

    @Test("accepts hashes that start with $2y$, $2a$ and $2b$")
    func acceptsHashesThatStartWith2y2aAnd2b() async throws {
        let hasher = try BcryptHasher(rounds: 4)
        #expect(await hasher.check("secret", against: htpasswdHash))
        #expect(await hasher.check("U*U", against: openBSDVector2a))
        // $2y$ and $2b$ are the same algorithm: the same hash with a $2b$ prefix is valid.
        let as2b = "$2b$" + htpasswdHash.dropFirst(4)
        #expect(await hasher.check("secret", against: as2b))
        #expect(await !hasher.check("wrong", against: as2b))
    }

    @Test("returns false for a wrong password, and false (not an error) for a hash that is not bcrypt")
    func returnsFalseForAWrongPasswordAndFalseNotAnErrorForAHashThatI() async throws {
        let hasher = try BcryptHasher(rounds: 4)
        #expect(await !hasher.check("wrong", against: htpasswdHash))
        #expect(await !hasher.check("", against: htpasswdHash))

        let notBcrypt = [
            "",
            "secret",
            "$2y$",
            "$2x$04$m7hpePgtnr93ZeF9TfcPAeN8/zq/xbGL6bHjrUR2kNHt1OLNfLlGi", // unknown variant
            "$2y$03$m7hpePgtnr93ZeF9TfcPAeN8/zq/xbGL6bHjrUR2kNHt1OLNfLlGi", // cost too low
            "$2y$32$m7hpePgtnr93ZeF9TfcPAeN8/zq/xbGL6bHjrUR2kNHt1OLNfLlGi", // cost too high
            "$2y$4a$m7hpePgtnr93ZeF9TfcPAeN8/zq/xbGL6bHjrUR2kNHt1OLNfLlGi", // cost not digits
            "$2y$04$m7hpePgtnr93ZeF9TfcPAeN8/zq/xbGL6bHjrUR2kNHt1OLNfLlG", // too short
            "$2y$04$m7hpePgtnr93ZeF9TfcPAeN8/zq/xbGL6bHjrUR2kNHt1OLNfLlGii", // too long
            "$2y$04$m7hpePgtnr93ZeF9TfcPAeN8/zq/xbGL6bHjrUR2kNHt1OLNfLl+i", // not bcrypt base64
            "$argon2id$v=19$m=65536,t=4,p=1$c29tZXNhbHQ$RdescudvJCsgt3ub+b+dWRWJTmaaJObG",
            "5ebe2294ecd0e0f08eab7690d2a6ee69", // md5
        ]
        for hash in notBcrypt {
            #expect(await !hasher.check("secret", against: hash), "hash: \(hash)")
        }
    }
}

@Suite("hashing.needsRehash")
struct NeedsRehashContract {
    @Test("returns true when the rounds in hash differ from the configured rounds or when hash is not bcrypt")
    func returnsTrueWhenTheRoundsInHashDifferFromTheConfiguredRoundsO() async throws {
        let hasher4 = try BcryptHasher(rounds: 4)
        let hasher10 = try BcryptHasher(rounds: 10)

        #expect(!hasher4.needsRehash(htpasswdHash))
        #expect(hasher10.needsRehash(htpasswdHash))
        #expect(!hasher10.needsRehash(htpasswdHashCost10))
        #expect(hasher4.needsRehash(htpasswdHashCost10))

        let made = await hasher4.make("secret")
        #expect(!hasher4.needsRehash(made))
        #expect(hasher10.needsRehash(made))

        #expect(hasher4.needsRehash(""))
        #expect(hasher4.needsRehash("secret"))
        #expect(hasher4.needsRehash("5ebe2294ecd0e0f08eab7690d2a6ee69"))
        #expect(hasher4.needsRehash("$2y$04$tooShort"))
    }
}

/// Collects the names of the threads that run the bcrypt work.
private final class ThreadNames: @unchecked Sendable {
    private let lock = NSLock()
    private var names: [String] = []

    func record() {
        let name = Thread.current.name ?? ""
        lock.lock()
        names.append(name)
        lock.unlock()
    }

    var all: [String] {
        lock.lock()
        defer { lock.unlock() }
        return names
    }
}

@Suite("hashing invariants")
struct Invariants {
    @Test("make and check run bcrypt on NIOThreadPool, never on a thread of the Swift cooperative pool.")
    func makeAndCheckRunBcryptOnNiothreadpoolNeverOnAThreadOfTheSwift() async throws {
        let threads = ThreadNames()
        let hasher = try BcryptHasher(rounds: 4, onWork: { threads.record() })

        let hash = await hasher.make("secret")
        #expect(await hasher.check("secret", against: hash))
        #expect(await hasher.check("secret", against: htpasswdHash))
        // A malformed hash is rejected before any bcrypt work.
        #expect(await !hasher.check("secret", against: "not-a-hash"))

        let names = threads.all
        #expect(names.count == 3)
        // NIOThreadPool.singleton names its threads "SGLTN-TP-#<n>".
        for name in names {
            #expect(name.hasPrefix("SGLTN-TP-#"), "bcrypt ran on thread \(name)")
        }
    }
}
