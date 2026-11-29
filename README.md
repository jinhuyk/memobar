# MemoBar

MemoBar is a macOS menu bar app for editing Markdown notes, organizing them into nested pages, and tracking deadlines.

## Features

- **Menu bar access.** Click the note icon in the macOS menu bar to open the editor.
- **Live Markdown editing.** Headings, bold, italics, strikethrough, lists, checkboxes, inline code, block quotes, and horizontal rules render as you type. The editor preserves the original Markdown and supports copy and paste, undo (`⌘Z`), and Korean IME input. Click a checkbox to toggle its state.
- **Nested pages.** Use the collapsible outline (`목차`) to navigate pages, click `+` to add a page, or right-click a page to add a child page or delete it. Type `/page` or `/page Child page title` on its own line and press Return to create and open a child page.
- **Deadlines.** Set or clear a date and time in the upper-right corner. Use `기한순` in the outline to sort by deadline. A red dot appears on the menu bar icon when any deadline is within an hour or overdue, even when the editor is closed. The dot updates at startup, when deadlines change, periodically while the app is running, and when the Mac wakes. Older date-only deadlines are treated as due at `23:59:59` on that date.
- **Autosave and migration.** Notes are saved to `~/Library/Application Support/MemoBar/workspace.json`. If a legacy `memo.txt` exists in the same directory, MemoBar imports its contents into the first page and keeps the original file as a backup.

## Requirements

- macOS 13.0 or later
- Swift 6.0 or later, provided by Xcode or the Command Line Tools

## Build and run

Run directly from the repository for development or testing.

```bash
swift run MemoBar
```

To build and launch the `.app` bundle, run the following commands.

```bash
./scripts/build-app.sh
open build/MemoBar.app
```

You can also copy `build/MemoBar.app` to `/Applications` and launch it from Finder.

## Run tests

```bash
swift test
```

If you have only the macOS Command Line Tools installed, you can explicitly load the Swift Testing macro plugin.

```bash
swift test -Xswiftc -load-plugin-library -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib
```

## License

MemoBar is available under the [MIT License](LICENSE).
