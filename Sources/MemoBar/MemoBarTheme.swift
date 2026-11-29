import AppKit

enum MemoBarTheme {
    // Near-black achromatic surfaces with subtle luminance separation
    static let sidebarBackground = NSColor(srgbRed: 0.055, green: 0.055, blue: 0.062, alpha: 1.0) // #0E0E10
    static let editorBackground = NSColor(srgbRed: 0.082, green: 0.082, blue: 0.090, alpha: 1.0)  // #151517
    static let chromeBackground = NSColor(srgbRed: 0.072, green: 0.072, blue: 0.080, alpha: 1.0)  // #121214

    // Separators & borders
    static let separator = NSColor(white: 1.0, alpha: 0.085)
    static let subtleBorder = NSColor(white: 1.0, alpha: 0.13)

    // Control surfaces
    static let controlTrack = NSColor(white: 1.0, alpha: 0.05)
    static let controlSelectedFill = NSColor(white: 1.0, alpha: 0.17)
    static let rowSelectionFill = NSColor(white: 1.0, alpha: 0.14)
    static let rowSelectionBorder = NSColor(white: 1.0, alpha: 0.09)

    // Text hierarchy (high contrast on near-black)
    static let primaryText = NSColor(srgbRed: 0.95, green: 0.95, blue: 0.96, alpha: 1.0)
    static let secondaryText = NSColor(srgbRed: 0.62, green: 0.62, blue: 0.65, alpha: 1.0)
    static let tertiaryText = NSColor(srgbRed: 0.42, green: 0.42, blue: 0.45, alpha: 1.0)
    static let syntaxText = NSColor(srgbRed: 0.36, green: 0.36, blue: 0.40, alpha: 1.0)
    static let inlineCodeBackground = NSColor(white: 1.0, alpha: 0.10)

    // Subtle status accents
    static let urgentText = NSColor(srgbRed: 0.98, green: 0.46, blue: 0.46, alpha: 1.0)
    static let errorText = NSColor(srgbRed: 0.98, green: 0.44, blue: 0.44, alpha: 1.0)
}

final class AchromaticTableRowView: NSTableRowView {
    override var isEmphasized: Bool {
        get { false }
        set {}
    }

    override func drawSelection(in dirtyRect: NSRect) {
        guard selectionHighlightStyle != .none else { return }
        let insetRect = bounds.insetBy(dx: 4, dy: 1)
        let path = NSBezierPath(roundedRect: insetRect, xRadius: 5, yRadius: 5)
        MemoBarTheme.rowSelectionFill.setFill()
        path.fill()
        MemoBarTheme.rowSelectionBorder.setStroke()
        path.lineWidth = 0.5
        path.stroke()
    }
}

final class HairlineDividerView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.backgroundColor = MemoBarTheme.separator.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
