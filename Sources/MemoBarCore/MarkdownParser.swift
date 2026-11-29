import Foundation

public enum MarkdownInline: Equatable, Sendable {
    case text(String)
    case bold(String)
    case italic(String)
    case code(String)
    case strikethrough(String)
}

public enum MarkdownBlock: Equatable, Sendable {
    case heading(level: Int, inlines: [MarkdownInline])
    case checkbox(checked: Bool, lineIndex: Int, inlines: [MarkdownInline])
    case bulletItem(inlines: [MarkdownInline])
    case numberedItem(number: String, inlines: [MarkdownInline])
    case blockquote(inlines: [MarkdownInline])
    case divider
    case paragraph(inlines: [MarkdownInline])
    case blank
}

public enum MarkdownParser {
    public static func parse(_ markdown: String) -> [MarkdownBlock] {
        let lines = markdown.components(separatedBy: "\n")
        return lines.enumerated().map { index, rawLine in
            parseLine(rawLine, lineIndex: index)
        }
    }

    private static func parseLine(_ rawLine: String, lineIndex: Int) -> MarkdownBlock {
        let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            return .blank
        }

        if trimmed == "---" || trimmed == "***" || trimmed == "___" {
            return .divider
        }

        // Headings (#, ##, ###)
        if let heading = parseHeading(trimmed) {
            return heading
        }

        // Checkboxes (- [ ] / - [x] / * [ ] / * [x])
        if let checkbox = parseCheckbox(trimmed, lineIndex: lineIndex) {
            return checkbox
        }

        // Bullet list (- item / * item)
        if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
            let content = String(trimmed.dropFirst(2))
            return .bulletItem(inlines: parseInlines(content))
        }

        // Ordered list (1. item)
        if let ordered = parseNumberedItem(trimmed) {
            return ordered
        }

        // Blockquote (> text)
        if trimmed.hasPrefix("> ") {
            let content = String(trimmed.dropFirst(2))
            return .blockquote(inlines: parseInlines(content))
        }

        return .paragraph(inlines: parseInlines(rawLine))
    }

    private static func parseHeading(_ trimmed: String) -> MarkdownBlock? {
        var hashes = 0
        for ch in trimmed {
            if ch == "#" {
                hashes += 1
            } else {
                break
            }
        }
        guard (1...3).contains(hashes) else { return nil }
        let rest = trimmed.dropFirst(hashes)
        guard rest.first == " " else { return nil }
        let content = String(rest.dropFirst()).trimmingCharacters(in: .whitespaces)
        return .heading(level: hashes, inlines: parseInlines(content))
    }

    private static func parseCheckbox(_ trimmed: String, lineIndex: Int) -> MarkdownBlock? {
        let prefixes: [(String, Bool)] = [
            ("- [ ] ", false),
            ("- [x] ", true),
            ("- [X] ", true),
            ("* [ ] ", false),
            ("* [x] ", true),
            ("* [X] ", true)
        ]
        for (prefix, checked) in prefixes {
            if trimmed.hasPrefix(prefix) {
                let content = String(trimmed.dropFirst(prefix.count))
                return .checkbox(checked: checked, lineIndex: lineIndex, inlines: parseInlines(content))
            }
        }
        // Handle bare checkbox without trailing text
        if trimmed == "- [ ]" || trimmed == "* [ ]" {
            return .checkbox(checked: false, lineIndex: lineIndex, inlines: [])
        }
        if trimmed == "- [x]" || trimmed == "- [X]" || trimmed == "* [x]" || trimmed == "* [X]" {
            return .checkbox(checked: true, lineIndex: lineIndex, inlines: [])
        }
        return nil
    }

    private static func parseNumberedItem(_ trimmed: String) -> MarkdownBlock? {
        guard let dotIndex = trimmed.firstIndex(of: ".") else { return nil }
        let numberPart = trimmed[..<dotIndex]
        guard !numberPart.isEmpty, numberPart.allSatisfy(\.isNumber) else { return nil }
        let afterDot = trimmed.index(after: dotIndex)
        guard afterDot < trimmed.endIndex, trimmed[afterDot] == " " else { return nil }
        let contentStart = trimmed.index(after: afterDot)
        let content = String(trimmed[contentStart...])
        return .numberedItem(number: String(numberPart), inlines: parseInlines(content))
    }

    public static func parseInlines(_ text: String) -> [MarkdownInline] {
        var result: [MarkdownInline] = []
        var buffer = ""
        var index = text.startIndex

        func flushBuffer() {
            if !buffer.isEmpty {
                result.append(.text(buffer))
                buffer = ""
            }
        }

        while index < text.endIndex {
            // Inline code: `...`
            if text[index] == "`" {
                let next = text.index(after: index)
                if let closing = text[next...].firstIndex(of: "`") {
                    flushBuffer()
                    result.append(.code(String(text[next..<closing])))
                    index = text.index(after: closing)
                    continue
                }
            }

            // Bold: **...**
            if text[index...].hasPrefix("**") {
                let contentStart = text.index(index, offsetBy: 2)
                if let closingRange = text[contentStart...].range(of: "**"),
                   closingRange.lowerBound > contentStart {
                    flushBuffer()
                    result.append(.bold(String(text[contentStart..<closingRange.lowerBound])))
                    index = closingRange.upperBound
                    continue
                }
            }

            // Strikethrough: ~~...~~
            if text[index...].hasPrefix("~~") {
                let contentStart = text.index(index, offsetBy: 2)
                if let closingRange = text[contentStart...].range(of: "~~"),
                   closingRange.lowerBound > contentStart {
                    flushBuffer()
                    result.append(.strikethrough(String(text[contentStart..<closingRange.lowerBound])))
                    index = closingRange.upperBound
                    continue
                }
            }

            // Italic: *...*
            if text[index] == "*" {
                let contentStart = text.index(after: index)
                if contentStart < text.endIndex,
                   text[contentStart] != " ",
                   let closing = text[contentStart...].firstIndex(of: "*"),
                   closing > contentStart {
                    flushBuffer()
                    result.append(.italic(String(text[contentStart..<closing])))
                    index = text.index(after: closing)
                    continue
                }
            }

            buffer.append(text[index])
            index = text.index(after: index)
        }

        flushBuffer()
        return result
    }

    public static func togglingCheckbox(in markdown: String, atLine lineIndex: Int) -> String {
        var lines = markdown.components(separatedBy: "\n")
        guard lines.indices.contains(lineIndex) else { return markdown }
        let line = lines[lineIndex]

        if let range = line.range(of: "[ ]") {
            lines[lineIndex] = line.replacingCharacters(in: range, with: "[x]")
        } else if let range = line.range(of: "[x]") {
            lines[lineIndex] = line.replacingCharacters(in: range, with: "[ ]")
        } else if let range = line.range(of: "[X]") {
            lines[lineIndex] = line.replacingCharacters(in: range, with: "[ ]")
        }

        return lines.joined(separator: "\n")
    }
}
