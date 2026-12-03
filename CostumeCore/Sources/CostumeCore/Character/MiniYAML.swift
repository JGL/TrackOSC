//
//  MiniYAML.swift
//  CostumeCore
//
//  A small YAML reader: enough for the `char_cfg.yaml` files of Meta's
//  Animated Drawings and no more. Block mappings and sequences (including
//  PyYAML's habit of not indenting a sequence under its key), one-line
//  flow lists and maps, quoted and plain scalars, comments. Anchors,
//  tags, block scalars and tabs are refused with the line they are on.
//

import Foundation

public indirect enum YAMLValue: Sendable, Equatable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case sequence([YAMLValue])
    case mapping([YAMLPair])

    public subscript(key: String) -> YAMLValue? {
        if case .mapping(let pairs) = self { return pairs.first { $0.key == key }?.value }
        return nil
    }

    public var number: Double? {
        switch self {
        case .int(let i): Double(i)
        case .double(let d): d
        default: nil
        }
    }

    public var text: String? {
        switch self {
        case .string(let s): s
        case .int(let i): String(i)
        case .double(let d): String(d)
        case .bool(let b): b ? "true" : "false"
        default: nil
        }
    }

    public var items: [YAMLValue]? {
        if case .sequence(let items) = self { return items }
        return nil
    }
}

public struct YAMLPair: Sendable, Equatable {
    public var key: String
    public var value: YAMLValue
}

public struct YAMLError: Error, LocalizedError, Equatable {
    public var line: Int
    public var message: String
    public var errorDescription: String? { "YAML line \(line): \(message)" }
}

public enum MiniYAML {
    private struct Line {
        var indent: Int
        var text: String
        var number: Int
    }

    public static func parse(_ source: String) throws -> YAMLValue {
        var lines: [Line] = []
        var sawDocumentStart = false
        for (index, raw) in source.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            let number = index + 1
            let leading = raw.prefix { $0 == " " || $0 == "\t" }
            if leading.contains("\t") { throw YAMLError(line: number, message: "tabs cannot be used to indent") }
            let text = stripComment(String(raw.dropFirst(leading.count))).trimmingCharacters(in: .whitespaces)
            if text.isEmpty { continue }
            if text == "---" {
                if sawDocumentStart || !lines.isEmpty { throw YAMLError(line: number, message: "only one document is supported") }
                sawDocumentStart = true
                continue
            }
            if text == "..." { break }
            lines.append(Line(indent: leading.count, text: text, number: number))
        }
        guard !lines.isEmpty else { return .null }
        var index = 0
        let value = try node(&lines, &index, indent: lines[0].indent)
        if index < lines.count { throw YAMLError(line: lines[index].number, message: "unexpected indentation") }
        return value
    }

    private static func stripComment(_ text: String) -> String {
        var quote: Character?
        var previous: Character = " "
        for (offset, c) in text.enumerated() {
            if let q = quote { if c == q { quote = nil } }
            else if c == "\"" || c == "'" { quote = c }
            else if c == "#", previous == " " || offset == 0 { return String(text.prefix(offset)) }
            previous = c
        }
        return text
    }

    private static func isSequenceItem(_ text: String) -> Bool { text == "-" || text.hasPrefix("- ") }

    /// The offset of the colon that ends a mapping key, if the text starts a mapping entry.
    private static func keyColon(_ text: String) -> Int? {
        var quote: Character?
        let chars = Array(text)
        for (i, c) in chars.enumerated() {
            if let q = quote { if c == q { quote = nil }; continue }
            if c == "\"" || c == "'" { quote = c; continue }
            if c == "[" || c == "{" { return nil }
            if c == ":", i == chars.count - 1 || chars[i + 1] == " " { return i }
        }
        return nil
    }

    private static func node(_ lines: inout [Line], _ index: inout Int, indent: Int) throws -> YAMLValue {
        isSequenceItem(lines[index].text) ? try sequence(&lines, &index, indent: indent) : try mapping(&lines, &index, indent: indent)
    }

    private static func sequence(_ lines: inout [Line], _ index: inout Int, indent: Int) throws -> YAMLValue {
        var items: [YAMLValue] = []
        while index < lines.count, lines[index].indent == indent, isSequenceItem(lines[index].text) {
            let line = lines[index]
            let afterDash = line.text.dropFirst()
            let spaces = afterDash.prefix { $0 == " " }.count
            let rest = String(afterDash.dropFirst(spaces))
            if rest.isEmpty {
                index += 1
                if index < lines.count, lines[index].indent > indent {
                    items.append(try node(&lines, &index, indent: lines[index].indent))
                } else {
                    items.append(.null)
                }
            } else if isSequenceItem(rest) || keyColon(rest) != nil {
                // "- key: value" or "- - x": the rest of the line is a block of its own, indented past the dash.
                lines[index] = Line(indent: indent + 1 + spaces, text: rest, number: line.number)
                items.append(try node(&lines, &index, indent: indent + 1 + spaces))
            } else {
                items.append(try scalarOrFlow(rest, line: line.number))
                index += 1
            }
        }
        if index < lines.count, lines[index].indent > indent { throw YAMLError(line: lines[index].number, message: "unexpected indentation") }
        return .sequence(items)
    }

    private static func mapping(_ lines: inout [Line], _ index: inout Int, indent: Int) throws -> YAMLValue {
        var pairs: [YAMLPair] = []
        while index < lines.count, lines[index].indent == indent, !isSequenceItem(lines[index].text) {
            let line = lines[index]
            guard let colon = keyColon(line.text) else { throw YAMLError(line: line.number, message: "expected \u{201C}key: value\u{201D}") }
            let key = unquote(String(line.text.prefix(colon)).trimmingCharacters(in: .whitespaces))
            let valueText = String(line.text.dropFirst(colon + 1)).trimmingCharacters(in: .whitespaces)
            index += 1
            let value: YAMLValue
            if valueText.isEmpty {
                if index < lines.count, lines[index].indent > indent {
                    value = try node(&lines, &index, indent: lines[index].indent)
                } else if index < lines.count, lines[index].indent == indent, isSequenceItem(lines[index].text) {
                    // PyYAML writes a sequence at the same indent as its key.
                    value = try sequence(&lines, &index, indent: indent)
                } else {
                    value = .null
                }
            } else {
                value = try scalarOrFlow(valueText, line: line.number)
            }
            if pairs.contains(where: { $0.key == key }) { throw YAMLError(line: line.number, message: "the key \u{201C}\(key)\u{201D} appears twice") }
            pairs.append(YAMLPair(key: key, value: value))
        }
        if index < lines.count, lines[index].indent > indent { throw YAMLError(line: lines[index].number, message: "unexpected indentation") }
        return .mapping(pairs)
    }

    private static func unquote(_ text: String) -> String {
        if text.count >= 2, let first = text.first, first == "\"" || first == "'", text.last == first {
            return String(text.dropFirst().dropLast())
        }
        return text
    }

    private static func scalarOrFlow(_ text: String, line: Int) throws -> YAMLValue {
        guard let first = text.first else { return .null }
        switch first {
        case "&", "*": throw YAMLError(line: line, message: "anchors and aliases are not supported")
        case "!": throw YAMLError(line: line, message: "tags are not supported")
        case "|", ">": throw YAMLError(line: line, message: "block text is not supported")
        case "[", "{":
            var chars = Array(text)[...]
            let value = try flow(&chars, line: line)
            guard chars.allSatisfy({ $0 == " " }) else { throw YAMLError(line: line, message: "unexpected text after a list or map") }
            return value
        default:
            return scalar(text)
        }
    }

    private static func flow(_ chars: inout ArraySlice<Character>, line: Int) throws -> YAMLValue {
        func skipSpaces(_ c: inout ArraySlice<Character>) { c = c.drop { $0 == " " } }
        skipSpaces(&chars)
        guard let open = chars.first else { throw YAMLError(line: line, message: "unfinished list or map") }
        if open == "[" {
            chars = chars.dropFirst()
            var items: [YAMLValue] = []
            while true {
                skipSpaces(&chars)
                guard let c = chars.first else { throw YAMLError(line: line, message: "a list is not closed; lists must be on one line") }
                if c == "]" { chars = chars.dropFirst(); return .sequence(items) }
                if c == "," { chars = chars.dropFirst(); continue }
                if c == "[" || c == "{" { items.append(try flow(&chars, line: line)); continue }
                let token = chars.prefix { $0 != "," && $0 != "]" }
                chars = chars.dropFirst(token.count)
                items.append(scalar(String(token).trimmingCharacters(in: .whitespaces)))
            }
        }
        if open == "{" {
            chars = chars.dropFirst()
            var pairs: [YAMLPair] = []
            while true {
                skipSpaces(&chars)
                guard let c = chars.first else { throw YAMLError(line: line, message: "a map is not closed; maps must be on one line") }
                if c == "}" { chars = chars.dropFirst(); return .mapping(pairs) }
                if c == "," { chars = chars.dropFirst(); continue }
                let keyToken = chars.prefix { $0 != ":" && $0 != "}" && $0 != "," }
                chars = chars.dropFirst(keyToken.count)
                guard chars.first == ":" else { throw YAMLError(line: line, message: "expected \u{201C}key: value\u{201D} inside { }") }
                chars = chars.dropFirst()
                skipSpaces(&chars)
                let value: YAMLValue
                if let n = chars.first, n == "[" || n == "{" {
                    value = try flow(&chars, line: line)
                } else {
                    let token = chars.prefix { $0 != "," && $0 != "}" }
                    chars = chars.dropFirst(token.count)
                    value = scalar(String(token).trimmingCharacters(in: .whitespaces))
                }
                pairs.append(YAMLPair(key: unquote(String(keyToken).trimmingCharacters(in: .whitespaces)), value: value))
            }
        }
        throw YAMLError(line: line, message: "expected a list or a map")
    }

    private static func scalar(_ text: String) -> YAMLValue {
        if text.isEmpty || text == "~" || text == "null" || text == "Null" || text == "NULL" { return .null }
        if text.count >= 2, let first = text.first, first == "\"" || first == "'", text.last == first { return .string(String(text.dropFirst().dropLast())) }
        switch text {
        case "true", "True", "TRUE": return .bool(true)
        case "false", "False", "FALSE": return .bool(false)
        default: break
        }
        if let i = Int(text) { return .int(i) }
        if let d = Double(text), text.first.map({ $0.isNumber || $0 == "-" || $0 == "+" || $0 == "." }) ?? false { return .double(d) }
        return .string(text)
    }
}
