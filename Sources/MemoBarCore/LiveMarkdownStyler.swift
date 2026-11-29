import Foundation

public enum MarkdownStyleKind: Equatable, Sendable {
    case heading(level: Int)
    case syntaxMarker
    case listMarker
    case checkboxMarker(checked: Bool)
    case checkedTaskBody
    case blockquoteBody
    case divider
    case bold
    case italic
    case inlineCode
    case strikethrough
}

public struct MarkdownStyleSpan: Equatable, Sendable {
    public let range: NSRange
    public let kind: MarkdownStyleKind

    public init(range: NSRange, kind: MarkdownStyleKind) {
        self.range = range
        self.kind = kind
    }
}

public struct MarkdownCheckboxToken: Equatable, Sendable {
    public let bracketRange: NSRange
    public let lineIndex: Int
    public let checked: Bool

    public init(bracketRange: NSRange, lineIndex: Int, checked: Bool) {
        self.bracketRange = bracketRange
        self.lineIndex = lineIndex
        self.checked = checked
    }
}

public enum LiveMarkdownAnalyzer {
    public struct Analysis: Equatable, Sendable {
        public let spans: [MarkdownStyleSpan]
        public let checkboxes: [MarkdownCheckboxToken]

        public init(spans: [MarkdownStyleSpan], checkboxes: [MarkdownCheckboxToken]) {
            self.spans = spans
            self.checkboxes = checkboxes
        }
    }

    public static func analyze(_ text: String) -> Analysis {
        let nsText = text as NSString
        let totalLength = nsText.length
        var spans: [MarkdownStyleSpan] = []
        var checkboxes: [MarkdownCheckboxToken] = []

        var location = 0
        var lineIndex = 0

        while location <= totalLength {
            let lineRange = nsText.lineRange(for: NSRange(location: location, length: 0))
            let rawLine = nsText.substring(with: lineRange)
            let contentLength = rawLine.hasSuffix("\n") ? max(0, lineRange.length - 1) : lineRange.length
            let contentRange = NSRange(location: lineRange.location, length: contentLength)
            let line = nsText.substring(with: contentRange)

            analyzeLine(
                line,
                lineRange: contentRange,
                lineIndex: lineIndex,
                spans: &spans,
                checkboxes: &checkboxes
            )

            let nextLocation = lineRange.location + lineRange.length
            if nextLocation >= totalLength {
                break
            }
            location = nextLocation
            lineIndex += 1
        }

        return Analysis(spans: spans, checkboxes: checkboxes)
    }

    private static func analyzeLine(
        _ line: String,
        lineRange: NSRange,
        lineIndex: Int,
        spans: inout [MarkdownStyleSpan],
        checkboxes: inout [MarkdownCheckboxToken]
    ) {
        guard lineRange.length > 0 else { return }
        let nsLine = line as NSString

        // Count leading spaces/tabs (UTF-16 units)
        var leadingSpaces = 0
        while leadingSpaces < nsLine.length {
            let ch = nsLine.character(at: leadingSpaces)
            if ch == 0x20 || ch == 0x09 {
                leadingSpaces += 1
            } else {
                break
            }
        }
        let trimmedStart = leadingSpaces
        let trimmed = nsLine.substring(from: trimmedStart)
        guard !trimmed.isEmpty else { return }

        // Divider: --- / *** / ___
        let trimmedBoth = trimmed.trimmingCharacters(in: .whitespaces)
        if trimmedBoth == "---" || trimmedBoth == "***" || trimmedBoth == "___" {
            spans.append(MarkdownStyleSpan(range: lineRange, kind: .divider))
            return
        }

        // Heading: #, ##, ### followed by space
        if let headingLevel = matchHeadingLevel(trimmed) {
            let markerLen = headingLevel + 1 // hashes + space
            let markerRange = NSRange(location: lineRange.location + trimmedStart, length: markerLen)
            let bodyStart = markerRange.location + markerRange.length
            let bodyLen = max(0, (lineRange.location + lineRange.length) - bodyStart)

            spans.append(MarkdownStyleSpan(range: lineRange, kind: .heading(level: headingLevel)))
            spans.append(MarkdownStyleSpan(range: markerRange, kind: .syntaxMarker))
            if bodyLen > 0 {
                analyzeInlines(
                    in: nsLine.substring(from: trimmedStart + markerLen),
                    baseLocation: bodyStart,
                    spans: &spans
                )
            }
            return
        }

        // Checkbox: - [ ] / - [x] / - [X] / * [ ] / * [x]
        if let (checked, prefixLen, bracketOffsetInTrimmed) = matchCheckbox(trimmed) {
            let prefixRange = NSRange(location: lineRange.location + trimmedStart, length: prefixLen)
            let bracketRange = NSRange(location: lineRange.location + trimmedStart + bracketOffsetInTrimmed, length: 3)
            checkboxes.append(MarkdownCheckboxToken(
                bracketRange: bracketRange,
                lineIndex: lineIndex,
                checked: checked
            ))
            spans.append(MarkdownStyleSpan(range: prefixRange, kind: .checkboxMarker(checked: checked)))

            let bodyStart = prefixRange.location + prefixRange.length
            let bodyLen = max(0, (lineRange.location + lineRange.length) - bodyStart)
            if bodyLen > 0 {
                let bodyRange = NSRange(location: bodyStart, length: bodyLen)
                if checked {
                    spans.append(MarkdownStyleSpan(range: bodyRange, kind: .checkedTaskBody))
                }
                analyzeInlines(
                    in: nsLine.substring(from: trimmedStart + prefixLen),
                    baseLocation: bodyStart,
                    spans: &spans
                )
            }
            return
        }

        // Bullet list: - item / * item
        if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
            let markerRange = NSRange(location: lineRange.location + trimmedStart, length: 2)
            spans.append(MarkdownStyleSpan(range: markerRange, kind: .listMarker))
            let bodyStart = markerRange.location + markerRange.length
            if bodyStart < lineRange.location + lineRange.length {
                analyzeInlines(
                    in: nsLine.substring(from: trimmedStart + 2),
                    baseLocation: bodyStart,
                    spans: &spans
                )
            }
            return
        }

        // Ordered list: 1. item
        if let numberPrefixLen = matchOrderedListPrefix(trimmed) {
            let markerRange = NSRange(location: lineRange.location + trimmedStart, length: numberPrefixLen)
            spans.append(MarkdownStyleSpan(range: markerRange, kind: .listMarker))
            let bodyStart = markerRange.location + markerRange.length
            if bodyStart < lineRange.location + lineRange.length {
                analyzeInlines(
                    in: nsLine.substring(from: trimmedStart + numberPrefixLen),
                    baseLocation: bodyStart,
                    spans: &spans
                )
            }
            return
        }

        // Blockquote: > text
        if trimmed.hasPrefix("> ") {
            let markerRange = NSRange(location: lineRange.location + trimmedStart, length: 2)
            let bodyStart = markerRange.location + markerRange.length
            let bodyLen = max(0, (lineRange.location + lineRange.length) - bodyStart)
            spans.append(MarkdownStyleSpan(range: markerRange, kind: .syntaxMarker))
            if bodyLen > 0 {
                spans.append(MarkdownStyleSpan(
                    range: NSRange(location: bodyStart, length: bodyLen),
                    kind: .blockquoteBody
                ))
                analyzeInlines(
                    in: nsLine.substring(from: trimmedStart + 2),
                    baseLocation: bodyStart,
                    spans: &spans
                )
            }
            return
        }

        // Regular paragraph line
        analyzeInlines(in: line, baseLocation: lineRange.location, spans: &spans)
    }

    private static func matchHeadingLevel(_ trimmed: String) -> Int? {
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
        return rest.first == " " ? hashes : nil
    }

    private static func matchCheckbox(_ trimmed: String) -> (checked: Bool, prefixLen: Int, bracketOffset: Int)? {
        let candidates: [(String, Bool)] = [
            ("- [ ] ", false),
            ("- [x] ", true),
            ("- [X] ", true),
            ("* [ ] ", false),
            ("* [x] ", true),
            ("* [X] ", true)
        ]
        for (prefix, checked) in candidates where trimmed.hasPrefix(prefix) {
            return (checked, prefix.utf16.count, 2)
        }
        let bareCandidates: [(String, Bool)] = [
            ("- [ ]", false),
            ("- [x]", true),
            ("- [X]", true),
            ("* [ ]", false),
            ("* [x]", true),
            ("* [X]", true)
        ]
        for (prefix, checked) in bareCandidates where trimmed == prefix {
            return (checked, prefix.utf16.count, 2)
        }
        return nil
    }

    private static func matchOrderedListPrefix(_ trimmed: String) -> Int? {
        guard let dotIdx = trimmed.firstIndex(of: ".") else { return nil }
        let digits = trimmed[..<dotIdx]
        guard !digits.isEmpty, digits.allSatisfy(\.isNumber) else { return nil }
        let afterDot = trimmed.index(after: dotIdx)
        guard afterDot < trimmed.endIndex, trimmed[afterDot] == " " else { return nil }
        return digits.utf16.count + 2 // digits + ". "
    }

    private static func analyzeInlines(
        in text: String,
        baseLocation: Int,
        spans: inout [MarkdownStyleSpan]
    ) {
        let ns = text as NSString
        let len = ns.length
        var i = 0

        while i < len {
            let ch = ns.character(at: i)

            // Inline code: `...`
            if ch == 0x60 { // `
                let searchRange = NSRange(location: i + 1, length: len - (i + 1))
                let closing = ns.range(of: "`", options: [], range: searchRange)
                if closing.location != NSNotFound, closing.location > i + 1 {
                    let openRange = NSRange(location: baseLocation + i, length: 1)
                    let codeRange = NSRange(location: baseLocation + i + 1, length: closing.location - (i + 1))
                    let closeRange = NSRange(location: baseLocation + closing.location, length: 1)
                    spans.append(MarkdownStyleSpan(range: openRange, kind: .syntaxMarker))
                    spans.append(MarkdownStyleSpan(range: codeRange, kind: .inlineCode))
                    spans.append(MarkdownStyleSpan(range: closeRange, kind: .syntaxMarker))
                    i = closing.location + 1
                    continue
                }
            }

            // Bold: **...**
            if ch == 0x2A, i + 1 < len, ns.character(at: i + 1) == 0x2A {
                let searchRange = NSRange(location: i + 2, length: len - (i + 2))
                let closing = ns.range(of: "**", options: [], range: searchRange)
                if closing.location != NSNotFound, closing.location > i + 2 {
                    let openRange = NSRange(location: baseLocation + i, length: 2)
                    let bodyRange = NSRange(location: baseLocation + i + 2, length: closing.location - (i + 2))
                    let closeRange = NSRange(location: baseLocation + closing.location, length: 2)
                    spans.append(MarkdownStyleSpan(range: openRange, kind: .syntaxMarker))
                    spans.append(MarkdownStyleSpan(range: bodyRange, kind: .bold))
                    spans.append(MarkdownStyleSpan(range: closeRange, kind: .syntaxMarker))
                    i = closing.location + 2
                    continue
                }
            }

            // Strikethrough: ~~...~~
            if ch == 0x7E, i + 1 < len, ns.character(at: i + 1) == 0x7E {
                let searchRange = NSRange(location: i + 2, length: len - (i + 2))
                let closing = ns.range(of: "~~", options: [], range: searchRange)
                if closing.location != NSNotFound, closing.location > i + 2 {
                    let openRange = NSRange(location: baseLocation + i, length: 2)
                    let bodyRange = NSRange(location: baseLocation + i + 2, length: closing.location - (i + 2))
                    let closeRange = NSRange(location: baseLocation + closing.location, length: 2)
                    spans.append(MarkdownStyleSpan(range: openRange, kind: .syntaxMarker))
                    spans.append(MarkdownStyleSpan(range: bodyRange, kind: .strikethrough))
                    spans.append(MarkdownStyleSpan(range: closeRange, kind: .syntaxMarker))
                    i = closing.location + 2
                    continue
                }
            }

            // Italic: *...*
            if ch == 0x2A, i + 1 < len, ns.character(at: i + 1) != 0x20, ns.character(at: i + 1) != 0x2A {
                let searchRange = NSRange(location: i + 1, length: len - (i + 1))
                let closing = ns.range(of: "*", options: [], range: searchRange)
                if closing.location != NSNotFound, closing.location > i + 1 {
                    let openRange = NSRange(location: baseLocation + i, length: 1)
                    let bodyRange = NSRange(location: baseLocation + i + 1, length: closing.location - (i + 1))
                    let closeRange = NSRange(location: baseLocation + closing.location, length: 1)
                    spans.append(MarkdownStyleSpan(range: openRange, kind: .syntaxMarker))
                    spans.append(MarkdownStyleSpan(range: bodyRange, kind: .italic))
                    spans.append(MarkdownStyleSpan(range: closeRange, kind: .syntaxMarker))
                    i = closing.location + 1
                    continue
                }
            }

            i += 1
        }
    }
}
