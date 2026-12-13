// Parser for the .env file format (phpdotenv rules).

struct DotenvParser {
    let path: String
    let process: [String: String]
    let lines: [String]
    var values: [String: String] = [:]

    init(contents: String, path: String, process: [String: String]) {
        self.path = path
        self.process = process
        self.lines = contents
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { line in
                var text = String(line)
                if text.hasSuffix("\r") { text.removeLast() }
                return text
            }
    }

    mutating func parse() throws(EnvFileError) -> [String: String] {
        var index = 0
        while index < lines.count {
            let lineNumber = index + 1
            let trimmed = lines[index].trimmingWhitespace()
            index += 1
            if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }

            var entry = Substring(trimmed)
            if entry.hasPrefix("export"), let next = entry.dropFirst(6).first, next == " " || next == "\t" {
                entry = entry.dropFirst(6)
            }
            guard let equals = entry.firstIndex(of: "=") else {
                throw error(lineNumber, "The line has no \"=\".")
            }
            let key = String(entry[..<equals]).trimmingWhitespace()
            guard isValidKey(key) else {
                throw error(lineNumber, "The name \"\(key)\" is not a valid variable name.")
            }
            let raw = String(entry[entry.index(after: equals)...])
            let value = try parseValue(raw, startLine: lineNumber, nextIndex: &index)
            values[key] = value
        }
        return values
    }

    // MARK: - Values

    private func parseValue(_ raw: String, startLine: Int, nextIndex: inout Int) throws(EnvFileError) -> String {
        let leading = raw.drop { $0 == " " || $0 == "\t" }
        guard let first = leading.first else { return "" }
        if first == "\"" || first == "'" {
            return try parseQuoted(Array(leading.dropFirst()), quote: first, startLine: startLine, nextIndex: &nextIndex)
        }
        return interpolate(Array(unquotedText(raw)))
    }

    /// Cuts an unquoted value at a # that follows white space, then trims it.
    private func unquotedText(_ raw: String) -> String {
        var result = ""
        var previous: Character? = nil
        for char in raw {
            if char == "#", let previous, previous == " " || previous == "\t" { break }
            result.append(char)
            previous = char
        }
        return result.trimmingWhitespace()
    }

    private func parseQuoted(
        _ start: [Character], quote: Character, startLine: Int, nextIndex: inout Int
    ) throws(EnvFileError) -> String {
        var text = start
        var position = 0
        while true {
            // Look for the closing quote in the text collected so far.
            while position < text.count {
                let char = text[position]
                if quote == "\"" && char == "\\" {
                    position += 2
                    continue
                }
                if char == quote {
                    let rest = String(text[(position + 1)...]).trimmingWhitespace()
                    if !rest.isEmpty && !rest.hasPrefix("#") {
                        throw error(startLine, "Unexpected text after the quoted value.")
                    }
                    let body = Array(text[..<position])
                    return quote == "\"" ? decodeDoubleQuoted(body) : String(body)
                }
                position += 1
            }
            // The value continues on the next line.
            guard nextIndex < lines.count else {
                throw error(startLine, "The quoted value has no closing \(quote).")
            }
            text.append("\n")
            text.append(contentsOf: lines[nextIndex])
            nextIndex += 1
            position = min(position, text.count)
        }
    }

    /// Decodes escapes and replaces ${NAME} in a double-quoted value.
    private func decodeDoubleQuoted(_ body: [Character]) -> String {
        var result = ""
        var index = 0
        while index < body.count {
            let char = body[index]
            if char == "\\", index + 1 < body.count {
                let next = body[index + 1]
                switch next {
                case "n": result.append("\n")
                case "t": result.append("\t")
                case "r": result.append("\r")
                case "\"": result.append("\"")
                case "\\": result.append("\\")
                case "$": result.append("$")
                default:
                    result.append("\\")
                    result.append(next)
                }
                index += 2
                continue
            }
            if let (replacement, end) = interpolation(in: body, at: index) {
                result.append(replacement)
                index = end
                continue
            }
            result.append(char)
            index += 1
        }
        return result
    }

    /// Replaces ${NAME} in an unquoted value.
    private func interpolate(_ text: [Character]) -> String {
        var result = ""
        var index = 0
        while index < text.count {
            if let (replacement, end) = interpolation(in: text, at: index) {
                result.append(replacement)
                index = end
                continue
            }
            result.append(text[index])
            index += 1
        }
        return result
    }

    /// Reads ${NAME} at index. Returns the value and the index after "}".
    private func interpolation(in text: [Character], at index: Int) -> (String, Int)? {
        guard text[index] == "$", index + 1 < text.count, text[index + 1] == "{" else { return nil }
        var end = index + 2
        while end < text.count, text[end] != "}" { end += 1 }
        guard end < text.count else { return nil }
        let name = String(text[(index + 2)..<end])
        guard isValidKey(name) else { return nil }
        let value = process[name] ?? values[name] ?? ""
        return (value, end + 1)
    }

    // MARK: - Helpers

    private func isValidKey(_ key: String) -> Bool {
        guard let first = key.first, first.isLetter || first == "_" else { return false }
        return key.allSatisfy { ($0.isLetter || $0.isNumber || $0 == "_" || $0 == ".") && $0.isASCII }
    }

    private func error(_ line: Int, _ message: String) -> EnvFileError {
        EnvFileError(path: path, line: line, message: message)
    }
}

fileprivate extension String {
    func trimmingWhitespace() -> String {
        var slice = Substring(self)
        while let first = slice.first, first == " " || first == "\t" { slice.removeFirst() }
        while let last = slice.last, last == " " || last == "\t" { slice.removeLast() }
        return String(slice)
    }
}
