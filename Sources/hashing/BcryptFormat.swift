/// Parses the modular crypt format of bcrypt: `$2[aby]$NN$` + 53 characters of the bcrypt base64 alphabet.
enum BcryptFormat {
    struct Parsed: Equatable {
        /// The minor version letter: "a", "b" or "y".
        let variant: Character
        /// The cost factor, from 4 to 31.
        let cost: Int
    }

    /// Returns nil when the hash is not a well-formed bcrypt hash.
    static func parse(_ hash: String) -> Parsed? {
        let bytes = Array(hash.utf8)
        guard bytes.count == 60 else { return nil }
        guard bytes[0] == UInt8(ascii: "$"), bytes[1] == UInt8(ascii: "2"),
              bytes[3] == UInt8(ascii: "$"), bytes[6] == UInt8(ascii: "$")
        else { return nil }
        let variant: Character
        switch bytes[2] {
        case UInt8(ascii: "a"): variant = "a"
        case UInt8(ascii: "b"): variant = "b"
        case UInt8(ascii: "y"): variant = "y"
        default: return nil
        }
        guard let tens = digit(bytes[4]), let ones = digit(bytes[5]) else { return nil }
        let cost = tens * 10 + ones
        guard (4...31).contains(cost) else { return nil }
        guard bytes[7...].allSatisfy(isBase64) else { return nil }
        return Parsed(variant: variant, cost: cost)
    }

    /// Replaces the 4-character version prefix (for example "$2b$") of a hash.
    static func withPrefix(_ prefix: String, _ hash: String) -> String {
        prefix + hash.dropFirst(4)
    }

    private static func digit(_ byte: UInt8) -> Int? {
        guard byte >= UInt8(ascii: "0"), byte <= UInt8(ascii: "9") else { return nil }
        return Int(byte - UInt8(ascii: "0"))
    }

    private static func isBase64(_ byte: UInt8) -> Bool {
        switch byte {
        case UInt8(ascii: "."), UInt8(ascii: "/"),
             UInt8(ascii: "A")...UInt8(ascii: "Z"),
             UInt8(ascii: "a")...UInt8(ascii: "z"),
             UInt8(ascii: "0")...UInt8(ascii: "9"):
            return true
        default:
            return false
        }
    }
}
