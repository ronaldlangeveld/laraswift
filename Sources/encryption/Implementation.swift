import Crypto
import CryptoExtras
import Foundation

/// Signs a message with HMAC-SHA256.
public func hmacSHA256(_ message: String, key: [UInt8]) -> String {
    let mac = HMAC<SHA256>.authenticationCode(for: Array(message.utf8), using: SymmetricKey(data: key))
    return hexString(mac)
}

/// Signs a message with HMAC-SHA1.
public func hmacSHA1(_ message: String, key: [UInt8]) -> String {
    let mac = HMAC<Insecure.SHA1>.authenticationCode(for: Array(message.utf8), using: SymmetricKey(data: key))
    return hexString(mac)
}

/// Makes a random string from a secure source, as Str::random does.
public func randomString(length: Int) -> String {
    guard length > 0 else { return "" }
    let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789".utf8)
    // 248 is the largest multiple of 62 that is not more than 256.
    // Bytes at or above 248 are rejected, so each character has the same probability.
    let limit = UInt8(248)
    var generator = SystemRandomNumberGenerator()
    var result: [UInt8] = []
    result.reserveCapacity(length)
    while result.count < length {
        let byte = UInt8.random(in: .min ... .max, using: &generator)
        if byte < limit {
            result.append(alphabet[Int(byte) % alphabet.count])
        }
    }
    return String(decoding: result, as: UTF8.self)
}

/// Compares two secrets in a time that does not depend on where they differ.
public func constantTimeEquals(_ a: String, _ b: String) -> Bool {
    let lhs = Array(a.utf8)
    let rhs = Array(b.utf8)
    var difference: UInt = lhs.count == rhs.count ? 0 : 1
    let count = max(lhs.count, rhs.count)
    // The loop always reads every byte, and it does not stop at the first difference.
    for index in 0..<count {
        let x = index < lhs.count ? lhs[index] : 0
        let y = index < rhs.count ? rhs[index] : 0
        difference |= UInt(x ^ y)
    }
    return difference == 0
}

/// A 32-byte key, as in APP_KEY.
public struct EncryptionKey: Equatable, Sendable {
    private let raw: [UInt8]

    private init(raw: [UInt8]) {
        self.raw = raw
    }

    /// Reads a key in the APP_KEY format.
    public static func parse(_ text: String) throws(InvalidKeyError) -> EncryptionKey {
        let prefix = "base64:"
        let keyBytes: [UInt8]
        if text.hasPrefix(prefix) {
            guard let data = Data(base64Encoded: String(text.dropFirst(prefix.count))) else {
                throw InvalidKeyError()
            }
            keyBytes = Array(data)
        } else {
            keyBytes = Array(text.utf8)
        }
        guard keyBytes.count == 32 else { throw InvalidKeyError() }
        return EncryptionKey(raw: keyBytes)
    }

    /// Makes a new random key.
    public static func generate() -> EncryptionKey {
        EncryptionKey(raw: secureRandomBytes(32))
    }

    /// The key in the APP_KEY format.
    public var text: String {
        "base64:" + Data(raw).base64EncodedString()
    }

    /// The 32 raw key bytes.
    public var bytes: [UInt8] {
        raw
    }

    var symmetricKey: SymmetricKey {
        SymmetricKey(data: raw)
    }
}

/// Encrypts and decrypts Laravel payloads with a current key and previous keys.
public struct Encrypter: Sendable {
    private let key: EncryptionKey
    private let cipher: Cipher
    private let previousKeys: [EncryptionKey]

    /// Makes an encrypter that encrypts with key and decrypts with key or a previous key.
    public init(key: EncryptionKey, cipher: Cipher, previousKeys: [EncryptionKey]) {
        self.key = key
        self.cipher = cipher
        self.previousKeys = previousKeys
    }

    /// The current key, then the previous keys.
    public var allKeys: [EncryptionKey] {
        [key] + previousKeys
    }

    /// Encrypts a string into a Laravel payload.
    public func encryptString(_ value: String) -> String {
        let plaintext = Array(value.utf8)
        let ivBase64: String
        let valueBase64: String
        let mac: String
        let tag: String
        switch cipher {
        case .aes256CBC:
            let iv = secureRandomBytes(16)
            // A 16-byte IV and a 32-byte key are always valid, so these calls cannot fail.
            let ciphertext = try! AES._CBC.encrypt(plaintext, using: key.symmetricKey, iv: AES._CBC.IV(ivBytes: iv))
            ivBase64 = Data(iv).base64EncodedString()
            valueBase64 = Data(ciphertext).base64EncodedString()
            mac = hmacSHA256(ivBase64 + valueBase64, key: key.bytes)
            tag = ""
        case .aes256GCM:
            let nonce = AES.GCM.Nonce()
            // A 32-byte key and a 12-byte nonce are always valid, so this call cannot fail.
            let box = try! AES.GCM.seal(plaintext, using: key.symmetricKey, nonce: nonce)
            ivBase64 = Data(Array(nonce)).base64EncodedString()
            valueBase64 = Data(box.ciphertext).base64EncodedString()
            mac = ""
            tag = Data(box.tag).base64EncodedString()
        }
        let json = "{\"iv\":\(jsonString(ivBase64)),\"value\":\(jsonString(valueBase64)),"
            + "\"mac\":\(jsonString(mac)),\"tag\":\(jsonString(tag))}"
        return Data(json.utf8).base64EncodedString()
    }

    /// Decrypts a Laravel payload into a string.
    public func decryptString(_ payload: String) throws(DecryptError) -> String {
        let fields = try LaravelPayload.parse(payload)
        let plaintext: [UInt8]
        switch cipher {
        case .aes256CBC:
            plaintext = try decryptCBC(fields)
        case .aes256GCM:
            plaintext = try decryptGCM(fields)
        }
        guard let text = String(data: Data(plaintext), encoding: .utf8) else { throw DecryptError() }
        return text
    }

    private func decryptCBC(_ fields: LaravelPayload) throws(DecryptError) -> [UInt8] {
        // Laravel rejects a non-empty tag for a cipher that is not AEAD.
        if let tag = fields.tag, !tag.isEmpty { throw DecryptError() }
        guard fields.iv.count == 16, let mac = fields.mac else { throw DecryptError() }
        let ciphertext = fields.value
        // Laravel checks the MAC of every key, and uses the first key with a valid MAC.
        var matchingKey: EncryptionKey?
        for candidate in allKeys {
            let expected = hmacSHA256(fields.ivText + fields.valueText, key: candidate.bytes)
            if constantTimeEquals(expected, mac), matchingKey == nil {
                matchingKey = candidate
            }
        }
        guard let matchingKey else { throw DecryptError() }
        do {
            let iv = try AES._CBC.IV(ivBytes: fields.iv)
            return Array(try AES._CBC.decrypt(ciphertext, using: matchingKey.symmetricKey, iv: iv))
        } catch {
            throw DecryptError()
        }
    }

    private func decryptGCM(_ fields: LaravelPayload) throws(DecryptError) -> [UInt8] {
        guard fields.iv.count == 12, let tagText = fields.tag,
              let tag = Data(base64Encoded: tagText), tag.count == 16
        else { throw DecryptError() }
        guard let nonce = try? AES.GCM.Nonce(data: fields.iv),
              let box = try? AES.GCM.SealedBox(nonce: nonce, ciphertext: fields.value, tag: tag)
        else { throw DecryptError() }
        for candidate in allKeys {
            if let plaintext = try? AES.GCM.open(box, using: candidate.symmetricKey) {
                return Array(plaintext)
            }
        }
        throw DecryptError()
    }
}
