import Foundation

/// Locale-independent, thread-safe date text: ISO 8601 UTC with 6 fraction digits.
enum SQLDateText {
    private static let microsPerDay: Int64 = 86_400_000_000

    static func format(_ date: Date) -> String {
        let micros = Int64((date.timeIntervalSince1970 * 1_000_000).rounded())
        var days = micros / microsPerDay
        var rest = micros % microsPerDay
        if rest < 0 {
            rest += microsPerDay
            days -= 1
        }
        let (year, month, day) = civil(fromDays: days)
        let seconds = rest / 1_000_000
        let fraction = rest % 1_000_000
        // A year below 1 gets a minus sign, so that parse reads it back.
        return (year < 0 ? "-" : "") + pad(abs(year), 4) + "-" + pad(month, 2) + "-" + pad(day, 2)
            + "T" + pad(seconds / 3600, 2) + ":" + pad(seconds % 3600 / 60, 2) + ":" + pad(seconds % 60, 2)
            + "." + pad(fraction, 6) + "Z"
    }

    /// Parses "YYYY-MM-DD", "YYYY-MM-DD HH:MM[:SS[.f]]" and the "T" form, with an optional Z or offset.
    static func parse(_ text: String) -> Date? {
        let bytes = Array(text.utf8)
        var index = 0

        func digits(_ count: Int) -> Int64? {
            guard index + count <= bytes.count else { return nil }
            var number: Int64 = 0
            for offset in 0..<count {
                let byte = bytes[index + offset]
                guard byte >= 48, byte <= 57 else { return nil }
                number = number * 10 + Int64(byte - 48)
            }
            index += count
            return number
        }
        func eat(_ character: Character) -> Bool {
            guard index < bytes.count, bytes[index] == character.asciiValue else { return false }
            index += 1
            return true
        }

        let negativeYear = eat("-")
        guard var year = digits(4), eat("-"), let month = digits(2), eat("-"), let day = digits(2) else { return nil }
        if negativeYear { year = -year }
        guard (1...12).contains(month), (1...daysInMonth(year: year, month: month)).contains(day) else { return nil }
        var micros = daysFromCivil(year: year, month: month, day: day) * microsPerDay
        if index == bytes.count {
            return Date(timeIntervalSince1970: Double(micros) / 1_000_000)
        }
        guard eat("T") || eat(" ") else { return nil }
        guard let hour = digits(2), eat(":"), let minute = digits(2), hour < 24, minute < 60 else { return nil }
        var second: Int64 = 0
        var fraction: Int64 = 0
        if eat(":") {
            guard let value = digits(2), value < 60 else { return nil }
            second = value
            if eat(".") {
                var count = 0
                var scale: Int64 = 100_000
                while index < bytes.count, bytes[index] >= 48, bytes[index] <= 57 {
                    if count < 6 {
                        fraction += Int64(bytes[index] - 48) * scale
                        scale /= 10
                    }
                    count += 1
                    index += 1
                }
                guard count > 0 else { return nil }
            }
        }
        micros += (hour * 3600 + minute * 60 + second) * 1_000_000 + fraction
        if eat("Z") {
            // UTC
        } else if index < bytes.count, bytes[index] == 43 || bytes[index] == 45 {
            let sign: Int64 = bytes[index] == 45 ? -1 : 1
            index += 1
            guard let offsetHour = digits(2), offsetHour < 24 else { return nil }
            var offsetMinute: Int64 = 0
            if index < bytes.count {
                _ = eat(":")
                guard let value = digits(2), value < 60 else { return nil }
                offsetMinute = value
            }
            micros -= sign * (offsetHour * 3600 + offsetMinute * 60) * 1_000_000
        }
        guard index == bytes.count else { return nil }
        return Date(timeIntervalSince1970: Double(micros) / 1_000_000)
    }

    private static func daysInMonth(year: Int64, month: Int64) -> Int64 {
        switch month {
        case 2:
            let leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
            return leap ? 29 : 28
        case 4, 6, 9, 11: return 30
        default: return 31
        }
    }

    private static func pad(_ value: Int64, _ width: Int) -> String {
        let text = String(value)
        return String(repeating: "0", count: max(0, width - text.count)) + text
    }

    // Howard Hinnant's civil calendar algorithms.
    private static func civil(fromDays days: Int64) -> (Int64, Int64, Int64) {
        let z = days + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let dayOfEra = z - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let mp = (5 * dayOfYear + 2) / 153
        let day = dayOfYear - (153 * mp + 2) / 5 + 1
        let month = mp < 10 ? mp + 3 : mp - 9
        let year = yearOfEra + era * 400 + (month <= 2 ? 1 : 0)
        return (year, month, day)
    }

    private static func daysFromCivil(year: Int64, month: Int64, day: Int64) -> Int64 {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yearOfEra = y - era * 400
        let dayOfYear = (153 * (month > 2 ? month - 3 : month + 9) + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }
}

/// snake_case and camelCase conversion of property and column names.
enum SQLKeyCase {
    static func snake(_ name: String) -> String {
        let characters = Array(name)
        var output = ""
        for (index, character) in characters.enumerated() {
            if character.isUppercase {
                if index > 0, characters[index - 1] != "_" {
                    let previousIsLower = !characters[index - 1].isUppercase
                    let nextIsLower = index + 1 < characters.count && characters[index + 1].isLowercase
                    if previousIsLower || nextIsLower { output += "_" }
                }
                output += character.lowercased()
            } else {
                output.append(character)
            }
        }
        return output
    }

    static func camel(_ name: String) -> String {
        let parts = name.split(separator: "_", omittingEmptySubsequences: true)
        guard let first = parts.first else { return name }
        return String(first) + parts.dropFirst().map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined()
    }
}
