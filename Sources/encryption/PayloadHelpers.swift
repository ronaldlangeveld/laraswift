import Foundation

/// The decoded fields of a Laravel payload.
struct LaravelPayload {
    /// The iv field as it is in the JSON (base64 text).
    let ivText: String
    /// The value field as it is in the JSON (base64 text).
    let valueText: String
    let iv: [UInt8]
    let value: [UInt8]
    let mac: String?
    let tag: String?

    /// Reads base64(JSON {"iv", "value", "mac", "tag"}). JSON decoding accepts "\/" and "/".
    static func parse(_ payload: String) throws(DecryptError) -> LaravelPayload {
        guard let jsonData = Data(base64Encoded: payload),
              let object = try? JSONSerialization.jsonObject(with: jsonData),
              let dictionary = object as? [String: Any],
              let ivText = dictionary["iv"] as? String,
              let valueText = dictionary["value"] as? String,
              let iv = Data(base64Encoded: ivText),
              let value = Data(base64Encoded: valueText)
        else { throw DecryptError() }
        let mac = dictionary["mac"] as? String
        let tag = dictionary["tag"] as? String
        // A present mac or tag must be a string.
        if dictionary["mac"] != nil, mac == nil, !(dictionary["mac"] is NSNull) { throw DecryptError() }
        if dictionary["tag"] != nil, tag == nil, !(dictionary["tag"] is NSNull) { throw DecryptError() }
        return LaravelPayload(
            ivText: ivText, valueText: valueText, iv: Array(iv), value: Array(value), mac: mac, tag: tag
        )
    }
}

/// Encodes a string as a JSON string literal, with "/" escaped as "\/", as PHP json_encode does.
func jsonString(_ text: String) -> String {
    var result = "\""
    for scalar in text.unicodeScalars {
        switch scalar {
        case "\"": result += "\\\""
        case "\\": result += "\\\\"
        case "/": result += "\\/"
        case "\n": result += "\\n"
        case "\r": result += "\\r"
        case "\t": result += "\\t"
        default:
            if scalar.value < 0x20 {
                result += String(format: "\\u%04x", scalar.value)
            } else {
                result.unicodeScalars.append(scalar)
            }
        }
    }
    return result + "\""
}

/// Lowercase hex of a byte sequence, as PHP bin2hex.
func hexString<Bytes: Sequence>(_ bytes: Bytes) -> String where Bytes.Element == UInt8 {
    let digits = Array("0123456789abcdef".utf8)
    var result: [UInt8] = []
    for byte in bytes {
        result.append(digits[Int(byte >> 4)])
        result.append(digits[Int(byte & 0x0f)])
    }
    return String(decoding: result, as: UTF8.self)
}

/// Bytes from the system secure random source.
func secureRandomBytes(_ count: Int) -> [UInt8] {
    var generator = SystemRandomNumberGenerator()
    return (0..<count).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
}
