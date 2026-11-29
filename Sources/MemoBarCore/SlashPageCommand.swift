import Foundation

public enum SlashPageCommand {
    public struct ParseResult: Equatable, Sendable {
        public let title: String
        public let updatedBody: String
        public let replacementCursorLocation: Int

        public init(title: String, updatedBody: String, replacementCursorLocation: Int) {
            self.title = title
            self.updatedBody = updatedBody
            self.replacementCursorLocation = replacementCursorLocation
        }
    }

    public static func parse(body: String, cursorLocation: Int) -> ParseResult? {
        let nsBody = body as NSString
        let clampedLocation = max(0, min(cursorLocation, nsBody.length))
        let lineRange = nsBody.lineRange(for: NSRange(location: clampedLocation, length: 0))
        let rawLine = nsBody.substring(with: lineRange)
        let lineWithoutNewline = rawLine.trimmingCharacters(in: .newlines)
        let trimmed = lineWithoutNewline.trimmingCharacters(in: .whitespaces)

        let lowered = trimmed.lowercased()
        let extractedTitle: String

        if lowered == "/page" {
            extractedTitle = "새 하위 페이지"
        } else if lowered.hasPrefix("/page ") {
            let suffix = String(trimmed.dropFirst("/page".count))
                .trimmingCharacters(in: .whitespaces)
            extractedTitle = suffix.isEmpty ? "새 하위 페이지" : suffix
        } else {
            return nil
        }

        let updatedBody = nsBody.replacingCharacters(in: lineRange, with: "")
        let cleanedBody: String
        if updatedBody.hasSuffix("\n"), lineRange.location + lineRange.length == nsBody.length {
            cleanedBody = String(updatedBody.dropLast())
        } else {
            cleanedBody = updatedBody
        }

        let newCursor = min(lineRange.location, (cleanedBody as NSString).length)
        return ParseResult(
            title: extractedTitle,
            updatedBody: cleanedBody,
            replacementCursorLocation: newCursor
        )
    }
}
