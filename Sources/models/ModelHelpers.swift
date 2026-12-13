import Foundation
import LaraswiftSql

extension Model {

    /// Sets updatedAt, and createdAt on an insert, when the model is Timestamped.
    mutating func stampTimestamps(now: Date, isInsert: Bool) {
        guard var stamped = self as? any Timestamped else { return }
        stamped.updatedAt = now
        if isInsert, stamped.createdAt == nil {
            stamped.createdAt = now
        }
        if let updated = stamped as? Self {
            self = updated
        }
    }
}

/// The integer value of a foreign key column of a model, or nil when the column is null or not an integer.
func foreignKeyValue<M: Model>(of model: M, _ column: String) throws -> Int? {
    guard case .int(let value)? = try encodeColumns(model)[column] else { return nil }
    return value
}

/// The default table name: the plural snake_case of a type name (BlogPost becomes blog_posts).
func tableName(forType name: String) -> String {
    let typeName = name.split(separator: ".").last.map(String.init) ?? name
    return pluralize(snakeCase(typeName))
}

private func snakeCase(_ name: String) -> String {
    let characters = Array(name)
    var result = ""
    for (index, character) in characters.enumerated() {
        if character.isUppercase, index > 0 {
            let previous = characters[index - 1]
            let next = index + 1 < characters.count ? characters[index + 1] : nil
            if previous.isLowercase || previous.isNumber || (previous.isUppercase && next?.isLowercase == true) {
                result.append("_")
            }
        }
        result.append(contentsOf: character.lowercased())
    }
    return result
}

private let irregularPlurals: [String: String] = [
    "person": "people", "child": "children", "man": "men", "woman": "women",
]

private func pluralize(_ name: String) -> String {
    let lastStart = name.lastIndex(of: "_").map { name.index(after: $0) } ?? name.startIndex
    let head = String(name[..<lastStart])
    let word = String(name[lastStart...])
    if let plural = irregularPlurals[word] { return head + plural }
    if word.hasSuffix("y"), let before = word.dropLast().last, !"aeiou".contains(before) {
        return head + word.dropLast() + "ies"
    }
    if ["s", "x", "z", "ch", "sh"].contains(where: { word.hasSuffix($0) }) {
        return head + word + "es"
    }
    return head + word + "s"
}

/// The most keys in one whereIn query of a loader.
let loaderChunkSize = 10_000

/// Splits keys into chunks of at most loaderChunkSize.
func chunks(of keys: [Int]) -> [[Int]] {
    stride(from: 0, to: keys.count, by: loaderChunkSize).map { start in
        Array(keys[start..<Swift.min(start + loaderChunkSize, keys.count)])
    }
}
