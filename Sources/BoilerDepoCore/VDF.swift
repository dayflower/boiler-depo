import Foundation

/// A node of Valve's text KeyValues format, used by `.vdf` and `.acf` files.
public enum VDFNode: Equatable, Sendable {
    public struct Entry: Equatable, Sendable {
        public let key: String
        public let value: VDFNode
    }

    case string(String)
    case object([Entry])

    public var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    public var entries: [Entry] {
        if case .object(let entries) = self { return entries }
        return []
    }

    /// Keys are case-insensitive in KeyValues files.
    public subscript(key: String) -> VDFNode? {
        entries.first { $0.key.caseInsensitiveCompare(key) == .orderedSame }?.value
    }
}

public enum VDFError: Error, Equatable {
    case unexpectedEnd
    case unexpectedToken
}

public enum VDFParser {
    private enum Token: Equatable {
        case text(String)
        case open
        case close
    }

    public static func parse(_ source: String) throws -> VDFNode {
        var tokens = try tokenize(source)[...]
        return .object(try parseEntries(&tokens, nested: false))
    }

    public static func parse(contentsOf url: URL) throws -> VDFNode {
        try parse(String(decoding: Data(contentsOf: url), as: UTF8.self))
    }

    private static func parseEntries(
        _ tokens: inout ArraySlice<Token>, nested: Bool
    ) throws -> [VDFNode.Entry] {
        var entries: [VDFNode.Entry] = []
        while let token = tokens.popFirst() {
            switch token {
            case .close:
                guard nested else { throw VDFError.unexpectedToken }
                return entries
            case .open:
                throw VDFError.unexpectedToken
            case .text(let key):
                switch tokens.popFirst() {
                case .text(let value):
                    entries.append(.init(key: key, value: .string(value)))
                case .open:
                    let children = try parseEntries(&tokens, nested: true)
                    entries.append(.init(key: key, value: .object(children)))
                case .close:
                    throw VDFError.unexpectedToken
                case nil:
                    throw VDFError.unexpectedEnd
                }
            }
        }
        if nested { throw VDFError.unexpectedEnd }
        return entries
    }

    private static func tokenize(_ source: String) throws -> [Token] {
        // Work on scalars: a CRLF pair is a single Character in Swift.
        let scalars = Array(source.unicodeScalars)
        let whitespace = CharacterSet.whitespacesAndNewlines
        var tokens: [Token] = []
        var index = 0

        while index < scalars.count {
            let scalar = scalars[index]
            if whitespace.contains(scalar) || scalar == "\u{FEFF}" {
                index += 1
            } else if scalar == "{" {
                tokens.append(.open)
                index += 1
            } else if scalar == "}" {
                tokens.append(.close)
                index += 1
            } else if scalar == "/", index + 1 < scalars.count, scalars[index + 1] == "/" {
                while index < scalars.count, scalars[index] != "\n" { index += 1 }
            } else if scalar == "\"" {
                index += 1
                var text = String.UnicodeScalarView()
                while true {
                    guard index < scalars.count else { throw VDFError.unexpectedEnd }
                    let current = scalars[index]
                    index += 1
                    if current == "\"" { break }
                    if current == "\\" {
                        guard index < scalars.count else { throw VDFError.unexpectedEnd }
                        switch scalars[index] {
                        case "n": text.append("\n")
                        case "t": text.append("\t")
                        case let escaped: text.append(escaped)
                        }
                        index += 1
                    } else {
                        text.append(current)
                    }
                }
                tokens.append(.text(String(text)))
            } else {
                var text = String.UnicodeScalarView()
                while index < scalars.count,
                    !whitespace.contains(scalars[index]),
                    !["{", "}", "\""].contains(scalars[index])
                {
                    text.append(scalars[index])
                    index += 1
                }
                tokens.append(.text(String(text)))
            }
        }
        return tokens
    }
}
