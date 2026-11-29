import Foundation

public indirect enum JSONValue: Equatable, Sendable {
    case object([JSONMember])
    case array([JSONValue])
    case scalar(String)

    public static func string(_ text: String) -> JSONValue {
        .scalar(quoted(text))
    }

    private static func quoted(_ text: String) -> String {
        var raw = "\""
        for character in text.unicodeScalars {
            if character == "\"" { raw += "\\\"" }
            else if character == "\\" { raw += "\\\\" }
            else if character == "\n" { raw += "\\n" }
            else if character == "\r" { raw += "\\r" }
            else if character == "\t" { raw += "\\t" }
            else if character == "\u{8}" { raw += "\\b" }
            else if character == "\u{c}" { raw += "\\f" }
            else if character.value < 0x20 { raw += String(format: "\\u%04x", character.value) }
            else { raw.unicodeScalars.append(character) }
        }
        return raw + "\""
    }

    public var string: String? {
        guard case .scalar(let raw) = self, raw.hasPrefix("\"") else { return nil }
        guard raw.contains("\\") else { return String(raw.dropFirst().dropLast()) }
        return try? JSONDecoder().decode(String.self, from: Data(raw.utf8))
    }

    public subscript(key: String) -> JSONValue? {
        get {
            guard case .object(let members) = self else { return nil }
            return members.first { JSONValue.scalar($0.key).string == key }?.value
        }
        set {
            guard case .object(var members) = self else { return }
            let index = members.firstIndex { JSONValue.scalar($0.key).string == key }
            if let index, let newValue {
                members[index].value = newValue
            } else if let index {
                members.remove(at: index)
            } else if let newValue {
                members.append(JSONMember(key: Self.quoted(key), value: newValue))
            }
            self = .object(members)
        }
    }
}

public struct JSONMember: Equatable, Sendable {
    public var key: String
    public var value: JSONValue

    public init(key: String, value: JSONValue) {
        self.key = key
        self.value = value
    }
}

public struct JSONDocumentError: Error, Equatable {}

// Strings and numbers keep their source text, so a file in JSON.stringify(value, null, 2) layout renders back byte for byte.
public struct JSONDocument: Equatable, Sendable {
    public var root: JSONValue
    private let indent: String
    private let trailing: String

    public init(root: JSONValue) {
        self.root = root
        indent = "  "
        trailing = "\n"
    }

    public init(_ data: Data) throws(JSONDocumentError) {
        var parser = JSONParser(bytes: Array(data))
        root = try parser.value()
        let end = parser.index
        parser.skipWhitespace()
        guard parser.index == parser.bytes.count else { throw JSONDocumentError() }

        let text = String(decoding: data, as: UTF8.self)
        let firstIndent = text.split(separator: "\n", maxSplits: 1).dropFirst().first?.prefix { $0 == " " || $0 == "\t" }
        indent = firstIndent.map(String.init).flatMap { $0.isEmpty ? nil : $0 } ?? "  "
        trailing = String(decoding: parser.bytes[end...], as: UTF8.self)
    }

    public var data: Data {
        Data((render(root, depth: 0) + trailing).utf8)
    }

    private func render(_ value: JSONValue, depth: Int) -> String {
        let inner = String(repeating: indent, count: depth + 1)
        let outer = String(repeating: indent, count: depth)
        if case .array(let items) = value, !items.isEmpty {
            return "[\n" + items.map { inner + render($0, depth: depth + 1) }.joined(separator: ",\n") + "\n" + outer + "]"
        }
        if case .object(let members) = value, !members.isEmpty {
            return "{\n" + members.map { inner + $0.key + ": " + render($0.value, depth: depth + 1) }.joined(separator: ",\n") + "\n" + outer + "}"
        }
        if case .scalar(let raw) = value { return raw }
        if case .array = value { return "[]" }
        return "{}"
    }
}

private struct JSONParser {
    let bytes: [UInt8]
    var index = 0

    mutating func value() throws(JSONDocumentError) -> JSONValue {
        skipWhitespace()
        if at("{") { return try object() }
        if at("[") { return try array() }
        if at("\"") { return .scalar(try string()) }
        for literal in ["true", "false", "null"] where bytes[index...].starts(with: literal.utf8) {
            index += literal.utf8.count
            return .scalar(literal)
        }
        return .scalar(try number())
    }

    mutating func skipWhitespace() {
        while at(" ") || at("\t") || at("\n") || at("\r") { index += 1 }
    }

    private mutating func object() throws(JSONDocumentError) -> JSONValue {
        index += 1
        var members: [JSONMember] = []
        if consume("}") { return .object(members) }

        repeat {
            skipWhitespace()
            guard at("\"") else { throw JSONDocumentError() }
            let key = try string()
            guard consume(":") else { throw JSONDocumentError() }
            members.append(JSONMember(key: key, value: try value()))
        } while consume(",")
        guard consume("}") else { throw JSONDocumentError() }
        return .object(members)
    }

    private mutating func array() throws(JSONDocumentError) -> JSONValue {
        index += 1
        var items: [JSONValue] = []
        if consume("]") { return .array(items) }

        repeat { items.append(try value()) } while consume(",")
        guard consume("]") else { throw JSONDocumentError() }
        return .array(items)
    }

    private mutating func string() throws(JSONDocumentError) -> String {
        let start = index
        index += 1
        while !at("\"") {
            guard index < bytes.count, bytes[index] >= 0x20 else { throw JSONDocumentError() }
            guard at("\\") else {
                index += 1
                continue
            }
            index += 1
            if at("u") {
                let hex = bytes[(index + 1)...].prefix(4)
                guard hex.count == 4, hex.allSatisfy({ $0 < 0x80 && Character(Unicode.Scalar($0)).isHexDigit }) else { throw JSONDocumentError() }
                index += 5
            } else {
                guard index < bytes.count, "\"\\/bfnrt".utf8.contains(bytes[index]) else { throw JSONDocumentError() }
                index += 1
            }
        }
        index += 1
        return String(decoding: bytes[start..<index], as: UTF8.self)
    }

    private mutating func number() throws(JSONDocumentError) -> String {
        let start = index
        if at("-") { index += 1 }
        if at("0") {
            index += 1
        } else {
            guard digits() > 0 else { throw JSONDocumentError() }
        }
        if at(".") {
            index += 1
            guard digits() > 0 else { throw JSONDocumentError() }
        }
        if at("e") || at("E") {
            index += 1
            if at("+") || at("-") { index += 1 }
            guard digits() > 0 else { throw JSONDocumentError() }
        }
        return String(decoding: bytes[start..<index], as: UTF8.self)
    }

    private mutating func digits() -> Int {
        let start = index
        while index < bytes.count, (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(bytes[index]) { index += 1 }
        return index - start
    }

    private mutating func consume(_ character: Unicode.Scalar) -> Bool {
        skipWhitespace()
        guard at(character) else { return false }
        index += 1
        return true
    }

    private func at(_ character: Unicode.Scalar) -> Bool {
        index < bytes.count && bytes[index] == UInt8(ascii: character)
    }
}
