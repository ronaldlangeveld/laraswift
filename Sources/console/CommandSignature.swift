/// A parsed Laravel-style command signature: `name:sub {arg} {arg?} {arg=default} {--flag} {--option=} {--option=default}`.
struct CommandSignature: Sendable {
    struct Argument: Sendable {
        let name: String
        let isRequired: Bool
        let defaultValue: String?
        let description: String
    }

    struct Option: Sendable {
        let name: String
        let takesValue: Bool
        let defaultValue: String?
        let description: String
    }

    let name: String
    let arguments: [Argument]
    let options: [Option]

    /// The command name: the signature text before the first whitespace.
    static func commandName(of signature: String) -> String {
        let trimmed = signature.drop { $0.isWhitespace }
        return String(trimmed.prefix { !$0.isWhitespace })
    }

    static func parse(_ signature: String) throws(CommandError) -> CommandSignature {
        let name = commandName(of: signature)
        guard !name.isEmpty, !name.contains("{"), !name.contains("}") else {
            throw .invalidSignature("missing command name in \"\(signature)\"")
        }
        var rest = Substring(signature.drop { $0.isWhitespace }.dropFirst(name.count))
        var tokens: [Substring] = []
        while true {
            rest = rest.drop { $0.isWhitespace }
            guard let first = rest.first else { break }
            guard first == "{", let close = rest.firstIndex(of: "}") else {
                throw .invalidSignature("unbalanced braces in \"\(signature)\"")
            }
            let body = rest[rest.index(after: rest.startIndex)..<close]
            if body.contains("{") {
                throw .invalidSignature("unbalanced braces in \"\(signature)\"")
            }
            tokens.append(body)
            rest = rest[rest.index(after: close)...]
        }

        var arguments: [Argument] = []
        var options: [Option] = []
        var names: Set<String> = []
        for token in tokens {
            var definition = Substring(token)
            var description = ""
            if let separator = token.indices.first(where: { token[$0...].hasPrefix(" : ") }) {
                definition = token[..<separator]
                description = token[token.index(separator, offsetBy: 3)...].trimmingSpaces()
            }
            let text = definition.trimmingSpaces()
            if text.hasPrefix("--") {
                let body = text.dropFirst(2)
                let option: Option
                if let equals = body.firstIndex(of: "=") {
                    let value = String(body[body.index(after: equals)...])
                    option = Option(name: String(body[..<equals]), takesValue: true,
                                    defaultValue: value.isEmpty ? nil : value, description: description)
                } else {
                    option = Option(name: String(body), takesValue: false, defaultValue: nil, description: description)
                }
                try check(option.name, in: &names, signature: signature)
                options.append(option)
            } else {
                let argument: Argument
                if text.hasSuffix("?") {
                    argument = Argument(name: String(text.dropLast()), isRequired: false, defaultValue: nil, description: description)
                } else if let equals = text.firstIndex(of: "=") {
                    argument = Argument(name: String(text[..<equals]), isRequired: false,
                                        defaultValue: String(text[text.index(after: equals)...]), description: description)
                } else {
                    argument = Argument(name: text, isRequired: true, defaultValue: nil, description: description)
                }
                try check(argument.name, in: &names, signature: signature)
                if argument.isRequired, arguments.contains(where: { !$0.isRequired }) {
                    throw .invalidSignature("required argument \"\(argument.name)\" after an optional argument in \"\(signature)\"")
                }
                arguments.append(argument)
            }
        }
        return CommandSignature(name: name, arguments: arguments, options: options)
    }

    private static func check(_ name: String, in names: inout Set<String>, signature: String) throws(CommandError) {
        let allowed = name.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" || $0 == ":" || $0 == "." }
        guard !name.isEmpty, allowed else {
            throw .invalidSignature("invalid parameter name \"\(name)\" in \"\(signature)\"")
        }
        guard names.insert(name).inserted else {
            throw .invalidSignature("duplicate parameter \"\(name)\" in \"\(signature)\"")
        }
    }

    /// Parses command-line arguments (without the command name) against this signature.
    func parseInput(_ input: [String]) throws(CommandError) -> CommandInput {
        var positional: [String] = []
        var values: [String: String] = [:]
        var flags: Set<String> = []
        var index = 0
        var optionsEnded = false
        while index < input.count {
            let item = input[index]
            index += 1
            if optionsEnded || !item.hasPrefix("--") {
                positional.append(item)
                continue
            }
            if item == "--" {
                optionsEnded = true
                continue
            }
            let body = item.dropFirst(2)
            let name: String
            var value: String?
            if let equals = body.firstIndex(of: "=") {
                name = String(body[..<equals])
                value = String(body[body.index(after: equals)...])
            } else {
                name = String(body)
            }
            guard let option = options.first(where: { $0.name == name }) else {
                throw .unknownOption(name)
            }
            if !option.takesValue {
                // A flag takes no value: "--force=1" is not a known option.
                if value != nil { throw .unknownOption(String(body)) }
                flags.insert(name)
                continue
            }
            if value == nil {
                guard index < input.count, !input[index].hasPrefix("--") else {
                    throw .missingArgument("--" + name)
                }
                value = input[index]
                index += 1
            }
            values[name] = value
        }

        var assigned: [String: String] = [:]
        for (position, argument) in arguments.enumerated() {
            if position < positional.count {
                assigned[argument.name] = positional[position]
            } else if argument.isRequired {
                throw .missingArgument(argument.name)
            }
        }
        return CommandInput(definition: self, arguments: assigned, options: values, flags: flags)
    }
}

extension StringProtocol {
    func trimmingSpaces() -> String {
        String(drop { $0.isWhitespace }.reversed().drop { $0.isWhitespace }.reversed())
    }
}
