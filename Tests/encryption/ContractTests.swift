// Contract tests for encryption.

import Foundation
import Testing
@testable import LaraswiftEncryption

// Laravel fixture. It was made with the openssl CLI and python3 in Laravel's payload format:
// openssl enc -aes-256-cbc -K <key hex> -iv <iv hex>, then mac = hex(HMAC-SHA256(key, iv_base64 + value_base64)).
// The JSON uses escaped slashes ("\/"), as PHP json_encode does.
enum Fixture {
    /// Key bytes 0x00...0x1f.
    static let key = "base64:AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8="
    static let plaintext = "Hello from Laravel / café"
    static let payload =
        "eyJpdiI6IlpHVm1aMmhwYW10c2JXNXZjSEZ5Y3c9PSIsInZhbHVlIjoiNHhoc1ZCbzM2aDRFTUJaVnVJNlhMcFU5eUE5Umlrc2FtZnY2M1dcL0tWdUk9IiwibWFjIjoiYjAzN2ZlYjk3Njc0MjIwODBmZmU2NTIxZWU4ODBmNmQ4MmZkYjkwMGM4MzljMTc0OWZmMzQ0ZWY3NTVlZjg1ZiIsInRhZyI6IiJ9"
}

/// Decodes a payload into its JSON fields.
func payloadFields(_ payload: String) throws -> [String: String] {
    let data = try #require(Data(base64Encoded: payload))
    let object = try JSONSerialization.jsonObject(with: data)
    return try #require(object as? [String: String])
}

/// Encodes JSON fields into a payload.
func makePayload(_ fields: [String: String]) throws -> String {
    try JSONSerialization.data(withJSONObject: fields).base64EncodedString()
}

/// Decodes a base64 field of a payload.
func decodedField(_ fields: [String: String], _ name: String) throws -> Data {
    let text = try #require(fields[name])
    return try #require(Data(base64Encoded: text))
}

/// Flips one bit in a base64 field.
func tamper(_ base64: String) throws -> String {
    var bytes = [UInt8](try #require(Data(base64Encoded: base64)))
    bytes[0] ^= 0x01
    return Data(bytes).base64EncodedString()
}

@Suite("encryption.parseKey")
struct ParseKeyContract {
    @Test("accepts \"base64:\" followed by the base64 of exactly 32 bytes")
    func acceptsBase64FollowedByTheBase64OfExactly32Bytes() async throws {
        let key = try EncryptionKey.parse(Fixture.key)
        #expect(key.bytes == Array(0..<32))
    }

    @Test("accepts a plain text of exactly 32 bytes")
    func acceptsAPlainTextOfExactly32Bytes() async throws {
        let text = "abcdefghijklmnopqrstuvwxyz012345"
        let key = try EncryptionKey.parse(text)
        #expect(key.bytes == Array(text.utf8))
    }

    @Test("rejects an empty text, invalid base64 and any other length with InvalidKeyError")
    func rejectsAnEmptyTextInvalidBase64AndAnyOtherLengthWithInvalidk() async throws {
        let shortBase64 = "base64:" + Data(repeating: 1, count: 16).base64EncodedString()
        let longBase64 = "base64:" + Data(repeating: 1, count: 33).base64EncodedString()
        for text in ["", "base64:", "base64:!!!not base64!!!", shortBase64, longBase64,
                     "too short", String(repeating: "a", count: 31), String(repeating: "a", count: 33)] {
            #expect(throws: InvalidKeyError.self) { try EncryptionKey.parse(text) }
        }
    }
}

@Suite("encryption.generateKey")
struct GenerateKeyContract {
    @Test("two generated keys are different")
    func twoGeneratedKeysAreDifferent() async throws {
        #expect(EncryptionKey.generate() != EncryptionKey.generate())
    }

    @Test("the text of a generated key parses back to the same key")
    func theTextOfAGeneratedKeyParsesBackToTheSameKey() async throws {
        let key = EncryptionKey.generate()
        #expect(try EncryptionKey.parse(key.text) == key)
    }
}

@Suite("encryption.keyText")
struct KeyTextContract {
    @Test("returns \"base64:\" followed by the base64 of the 32 key bytes")
    func returnsBase64FollowedByTheBase64OfThe32KeyBytes() async throws {
        let key = try EncryptionKey.parse(Fixture.key)
        #expect(key.text == Fixture.key)
        let plain = try EncryptionKey.parse("abcdefghijklmnopqrstuvwxyz012345")
        #expect(plain.text == "base64:" + Data("abcdefghijklmnopqrstuvwxyz012345".utf8).base64EncodedString())
    }
}

@Suite("encryption.keyBytes")
struct KeyBytesContract {
    @Test("returns exactly 32 bytes")
    func returnsExactly32Bytes() async throws {
        #expect(EncryptionKey.generate().bytes.count == 32)
        #expect(try EncryptionKey.parse(Fixture.key).bytes.count == 32)
    }
}

@Suite("encryption.makeEncrypter")
struct MakeEncrypterContract {
    @Test("allKeys returns key first, then previousKeys in the given order")
    func allkeysReturnsKeyFirstThenPreviouskeysInTheGivenOrder() async throws {
        let (a, b, c) = (EncryptionKey.generate(), EncryptionKey.generate(), EncryptionKey.generate())
        let encrypter = Encrypter(key: a, cipher: .aes256CBC, previousKeys: [b, c])
        #expect(encrypter.allKeys == [a, b, c])
    }
}

@Suite("encryption.allKeys")
struct AllKeysContract {
    @Test("returns the current key first")
    func returnsTheCurrentKeyFirst() async throws {
        let key = EncryptionKey.generate()
        #expect(Encrypter(key: key, cipher: .aes256GCM, previousKeys: []).allKeys == [key])
        let withPrevious = Encrypter(key: key, cipher: .aes256GCM, previousKeys: [EncryptionKey.generate()])
        #expect(withPrevious.allKeys.first == key)
    }
}

@Suite("encryption.encryptString")
struct EncryptStringContract {
    @Test("returns the base64 of a JSON object with the keys iv, value, mac and tag, as Laravel encryptString does",
          arguments: Cipher.allCases)
    func returnsTheBase64OfAJsonObjectWithTheKeysIvValueMacAndTagAsLa(cipher: Cipher) async throws {
        let encrypter = Encrypter(key: .generate(), cipher: cipher, previousKeys: [])
        let payload = encrypter.encryptString("secret value")
        let fields = try payloadFields(payload)
        #expect(Set(fields.keys) == ["iv", "value", "mac", "tag"])
        // Laravel writes the keys in the order iv, value, mac, tag.
        let json = String(decoding: try #require(Data(base64Encoded: payload)), as: UTF8.self)
        #expect(json.hasPrefix("{\"iv\":"))
        #expect(!json.contains("/") || json.contains("\\/"))
        let iv = try decodedField(fields, "iv")
        #expect(iv.count == (cipher == .aes256CBC ? 16 : 12))
        _ = try decodedField(fields, "value")
    }

    @Test("with AES-256-CBC, mac is the hex HMAC-SHA256 of iv followed by value, and tag is empty")
    func withAes256CbcMacIsTheHexHmacSha256OfIvFollowedByValueAndTagI() async throws {
        let key = EncryptionKey.generate()
        let fields = try payloadFields(Encrypter(key: key, cipher: .aes256CBC, previousKeys: []).encryptString("x"))
        let iv = try #require(fields["iv"])
        let value = try #require(fields["value"])
        #expect(fields["mac"] == hmacSHA256(iv + value, key: key.bytes))
        #expect(fields["tag"] == "")
        // 1 byte of plaintext gives one 16-byte block with PKCS#7 padding.
        #expect(Data(base64Encoded: value)?.count == 16)
    }

    @Test("with AES-256-GCM, tag holds the base64 authentication tag, and mac is empty")
    func withAes256GcmTagHoldsTheBase64AuthenticationTagAndMacIsEmpty() async throws {
        let fields = try payloadFields(Encrypter(key: .generate(), cipher: .aes256GCM, previousKeys: []).encryptString("abc"))
        #expect(fields["mac"] == "")
        #expect(try decodedField(fields, "tag").count == 16)
        #expect(try decodedField(fields, "value").count == 3)
    }

    @Test("uses a new random IV on each call, so the same value gives a different payload", arguments: Cipher.allCases)
    func usesANewRandomIvOnEachCallSoTheSameValueGivesADifferentPaylo(cipher: Cipher) async throws {
        let encrypter = Encrypter(key: .generate(), cipher: cipher, previousKeys: [])
        let first = encrypter.encryptString("same")
        let second = encrypter.encryptString("same")
        #expect(first != second)
        #expect(try payloadFields(first)["iv"] != payloadFields(second)["iv"])
    }
}

@Suite("encryption.decryptString")
struct DecryptStringContract {
    @Test("returns the value of a payload that Laravel encryptString made with the same key and cipher")
    func returnsTheValueOfAPayloadThatLaravelEncryptstringMadeWithThe() async throws {
        let encrypter = Encrypter(key: try .parse(Fixture.key), cipher: .aes256CBC, previousKeys: [])
        #expect(try encrypter.decryptString(Fixture.payload) == Fixture.plaintext)
    }

    @Test("decrypts a payload made with a previous key", arguments: Cipher.allCases)
    func decryptsAPayloadMadeWithAPreviousKey(cipher: Cipher) async throws {
        let old = EncryptionKey.generate()
        let payload = Encrypter(key: old, cipher: cipher, previousKeys: []).encryptString("rotated")
        let rotated = Encrypter(key: .generate(), cipher: cipher, previousKeys: [.generate(), old])
        #expect(try rotated.decryptString(payload) == "rotated")
        let withoutOld = Encrypter(key: .generate(), cipher: cipher, previousKeys: [])
        #expect(throws: DecryptError.self) { try withoutOld.decryptString(payload) }
    }

    @Test("rejects a payload with a changed value, iv, mac or tag with DecryptError", arguments: Cipher.allCases)
    func rejectsAPayloadWithAChangedValueIvMacOrTagWithDecrypterror(cipher: Cipher) async throws {
        let encrypter = Encrypter(key: .generate(), cipher: cipher, previousKeys: [])
        let fields = try payloadFields(encrypter.encryptString("do not change me"))
        var changes: [[String: String]] = []
        for name in ["iv", "value"] {
            var changed = fields
            let original = try #require(fields[name])
            changed[name] = try tamper(original)
            changes.append(changed)
        }
        switch cipher {
        case .aes256CBC:
            var changedMac = fields
            changedMac["mac"] = String(repeating: "0", count: 64)
            changes.append(changedMac)
            var addedTag = fields
            addedTag["tag"] = Data(repeating: 0, count: 16).base64EncodedString()
            changes.append(addedTag)
        case .aes256GCM:
            var changedTag = fields
            let originalTag = try #require(fields["tag"])
            changedTag["tag"] = try tamper(originalTag)
            changes.append(changedTag)
            var emptyTag = fields
            emptyTag["tag"] = ""
            changes.append(emptyTag)
        }
        for changed in changes {
            let payload = try makePayload(changed)
            #expect(throws: DecryptError.self) { try encrypter.decryptString(payload) }
        }
        // The unchanged fields still decrypt.
        #expect(try encrypter.decryptString(try makePayload(fields)) == "do not change me")
    }

    @Test("rejects text that is not base64 JSON with the keys iv and value with DecryptError", arguments: Cipher.allCases)
    func rejectsTextThatIsNotBase64JsonWithTheKeysIvAndValueWithDecry(cipher: Cipher) async throws {
        let encrypter = Encrypter(key: .generate(), cipher: cipher, previousKeys: [])
        let bad = [
            "",
            "not base64 !!!",
            Data("not json".utf8).base64EncodedString(),
            Data("[1,2,3]".utf8).base64EncodedString(),
            Data("{\"value\":\"AAAA\",\"mac\":\"\",\"tag\":\"\"}".utf8).base64EncodedString(),
            Data("{\"iv\":\"AAAAAAAAAAAAAAAAAAAAAA==\",\"mac\":\"\",\"tag\":\"\"}".utf8).base64EncodedString(),
            Data("{\"iv\":5,\"value\":\"AAAA\",\"mac\":\"\",\"tag\":\"\"}".utf8).base64EncodedString(),
        ]
        for payload in bad {
            #expect(throws: DecryptError.self) { try encrypter.decryptString(payload) }
        }
    }
}

@Suite("encryption.hmacSHA256")
struct HmacSHA256Contract {
    @Test("returns the lowercase hex digest, the same as PHP hash_hmac('sha256', message, key)")
    func returnsTheLowercaseHexDigestTheSameAsPhpHashHmacSha256Messag() async throws {
        // Expected values from python3 hmac, which gives the same digest as PHP hash_hmac.
        #expect(hmacSHA256("The quick brown fox", key: Array("secret-key".utf8))
            == "fb8626bea6af7aca505231f3fa99c27995e34bf32128625aac73ac2a67d8b409")
        // RFC 4231 test case 2.
        #expect(hmacSHA256("what do ya want for nothing?", key: Array("Jefe".utf8))
            == "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843")
    }
}

@Suite("encryption.hmacSHA1")
struct HmacSHA1Contract {
    @Test("returns the lowercase hex digest, the same as PHP hash_hmac('sha1', message, key)")
    func returnsTheLowercaseHexDigestTheSameAsPhpHashHmacSha1MessageK() async throws {
        #expect(hmacSHA1("The quick brown fox", key: Array("secret-key".utf8))
            == "a1227cb668d79ba40f687f384e525074b477397c")
        // RFC 2202 test case 2.
        #expect(hmacSHA1("what do ya want for nothing?", key: Array("Jefe".utf8))
            == "effcdf6ae5eb2fa2d27416d5f184df9c259a7c79")
    }
}

@Suite("encryption.randomString")
struct RandomStringContract {
    @Test("returns exactly length characters from A-Z, a-z and 0-9")
    func returnsExactlyLengthCharactersFromAZAZAnd09() async throws {
        let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789")
        for length in [1, 16, 40, 1000] {
            let value = randomString(length: length)
            #expect(value.count == length)
            #expect(value.allSatisfy { allowed.contains($0) })
        }
        #expect(randomString(length: 32) != randomString(length: 32))
    }

    @Test("returns an empty string when length is 0 or less")
    func returnsAnEmptyStringWhenLengthIs0OrLess() async throws {
        #expect(randomString(length: 0) == "")
        #expect(randomString(length: -5) == "")
    }
}

@Suite("encryption.constantTimeEquals")
struct ConstantTimeEqualsContract {
    @Test("returns true only when a and b have the same bytes")
    func returnsTrueOnlyWhenAAndBHaveTheSameBytes() async throws {
        #expect(constantTimeEquals("", ""))
        #expect(constantTimeEquals("secret", "secret"))
        #expect(!constantTimeEquals("secret", "secreT"))
        #expect(!constantTimeEquals("secret", "Secret"))
        #expect(!constantTimeEquals("secret", "secret!"))
        #expect(!constantTimeEquals("secret", ""))
        #expect(!constantTimeEquals("a\u{0}", "a"))
        // Canonically equal strings with different bytes are not equal.
        #expect(!constantTimeEquals("caf\u{E9}", "cafe\u{301}"))
    }
}

@Suite("encryption invariants")
struct Invariants {
    @Test("A payload that encryptString makes decrypts with decryptString to the same string, for both ciphers.",
          arguments: Cipher.allCases)
    func aPayloadThatEncryptstringMakesDecryptsWithDecryptstringToThe(cipher: Cipher) async throws {
        let encrypter = Encrypter(key: .generate(), cipher: cipher, previousKeys: [])
        for value in ["", "a", "exactly sixteen!", "café ☕️ / \"quoted\" \\ \n", String(repeating: "x", count: 5000)] {
            #expect(try encrypter.decryptString(encrypter.encryptString(value)) == value)
        }
    }
}
