import AppKit
import MemoBarCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let workspaceManager: MemoWorkspaceManager
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private var urgencyTimer: Timer?
    private var appearanceObservation: NSKeyValueObservation?
    private var lastUrgentState: Bool?

    private lazy var popoverViewController = MemoPopoverViewController(
        workspaceManager: workspaceManager,
        onQuit: { [weak self] in
            self?.quitApp()
        },
        onRequestClose: { [weak self] in
            self?.closePopover()
        },
        onPreferredSizeChange: { [weak self] newSize in
            self?.popover.contentSize = newSize
        }
    )

    override init() {
        self.workspaceManager = MemoWorkspaceManager(store: FileMemoWorkspaceStore.defaultStore())
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMainMenu()
        setupPopover()
        setupStatusItem()
        setupUrgencyMonitoring()
        updateStatusItemIcon(force: true)
    }

    func applicationWillResignActive(_ notification: Notification) {
        workspaceManager.flush()
    }

    func applicationWillTerminate(_ notification: Notification) {
        urgencyTimer?.invalidate()
        urgencyTimer = nil
        appearanceObservation?.invalidate()
        appearanceObservation = nil
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        NotificationCenter.default.removeObserver(self)
        workspaceManager.flush()
    }

    // MARK: - Setup

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        let quitItem = NSMenuItem(
            title: "MemoBar 종료",
            action: #selector(quitApp),
            keyEquivalent: "q"
        )
        quitItem.target = self
        appMenu.addItem(quitItem)
        appMenuItem.submenu = appMenu

        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "편집")
        editMenu.addItem(withTitle: "실행 취소", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "실행 복귀", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "오려두기", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "복사하기", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "붙여넣기", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "전체 선택", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu

        NSApp.mainMenu = mainMenu
    }

    private func setupPopover() {
        let initialWidth: CGFloat = workspaceManager.workspace.isSidebarVisible ? 520 : 360
        popover.contentSize = NSSize(width: initialWidth, height: 440)
        popover.behavior = .transient
        popover.animates = true
        popover.appearance = NSAppearance(named: .darkAqua)
        popover.delegate = self
        popover.contentViewController = popoverViewController
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.toolTip = "MemoBar"
            button.target = self
            button.action = #selector(handleStatusItemClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            appearanceObservation = button.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in
                    self?.updateStatusItemIcon(force: true)
                }
            }
        }
        statusItem = item
    }

    private func setupUrgencyMonitoring() {
        workspaceManager.onDueDatesChange = { [weak self] in
            self?.updateStatusItemIcon(force: false)
        }

        let timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.updateStatusItemIcon(force: false)
            }
        }
        timer.tolerance = 5
        urgencyTimer = timer

        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(handleSystemWakeOrClockChange),
            name: NSWorkspace.didWakeNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleSystemWakeOrClockChange),
            name: .NSCalendarDayChanged,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleSystemWakeOrClockChange),
            name: .NSSystemClockDidChange,
            object: nil
        )
    }

    @objc private func handleSystemWakeOrClockChange() {
        updateStatusItemIcon(force: true)
    }

    private func updateStatusItemIcon(force: Bool) {
        guard let button = statusItem?.button else { return }
        let isUrgent = workspaceManager.hasUrgentOrOverduePage()
        if !force, lastUrgentState == isUrgent {
            return
        }
        lastUrgentState = isUrgent

        if isUrgent {
            button.image = makeStatusIconWithRedDot(appearance: button.effectiveAppearance)
            button.toolTip = "MemoBar (임박하거나 지난 기한 있음)"
        } else if let image = NSImage(
            systemSymbolName: "note.text",
            accessibilityDescription: "MemoBar"
        ) {
            image.isTemplate = true
            button.image = image
            button.toolTip = "MemoBar"
        } else {
            button.title = "M"
            button.toolTip = "MemoBar"
        }
    }

    private func makeStatusIconWithRedDot(appearance: NSAppearance) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let result = NSImage(size: size, flipped: false) { rect in
            appearance.performAsCurrentDrawingAppearance {
                if let symbol = NSImage(
                    systemSymbolName: "note.text",
                    accessibilityDescription: "MemoBar"
                ) {
                    let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
                    let configured = symbol.withSymbolConfiguration(config) ?? symbol
                    let tinted = NSImage(size: configured.size, flipped: false) { symRect in
                        configured.draw(in: symRect)
                        NSColor.labelColor.set()
                        symRect.fill(using: .sourceAtop)
                        return true
                    }
                    let symSize = tinted.size
                    let drawRect = NSRect(
                        x: (rect.width - symSize.width) / 2 - 1,
                        y: (rect.height - symSize.height) / 2,
                        width: symSize.width,
                        height: symSize.height
                    )
                    tinted.draw(in: drawRect)
                }

                // Small crisp red dot at top-right corner
                let dotDiameter: CGFloat = 5.5
                let dotRect = NSRect(
                    x: rect.maxX - dotDiameter - 0.5,
                    y: rect.maxY - dotDiameter - 1.0,
                    width: dotDiameter,
                    height: dotDiameter
                )
                let dotPath = NSBezierPath(ovalIn: dotRect)
                NSColor.systemRed.setFill()
                dotPath.fill()
            }
            return true
        }
        result.isTemplate = false
        return result
    }

    // MARK: - Actions

    @objc private func handleStatusItemClick(_ sender: AnyObject?) {
        guard let event = NSApp.currentEvent else {
            togglePopover()
            return
        }

        let isRightClick = event.type == .rightMouseUp
            || (event.type == .leftMouseUp && event.modifierFlags.contains(.control))

        if isRightClick {
            showContextMenu()
        } else {
            togglePopover()
        }
    }

    @objc private func togglePopover() {
        if popover.isShown {
            closePopover()
        } else {
            showPopover()
        }
    }

    private func showPopover() {
        guard let button = statusItem?.button else { return }

        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }

        updateStatusItemIcon(force: false)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popoverViewController.focusEditor()
    }

    private func closePopover() {
        workspaceManager.flush()
        popover.performClose(nil)
    }

    private func showContextMenu() {
        guard let statusItem else { return }

        let menu = NSMenu()
        let toggleTitle = popover.isShown ? "메모 닫기" : "메모 열기"
        let toggleItem = NSMenuItem(
            title: toggleTitle,
            action: #selector(togglePopover),
            keyEquivalent: ""
        )
        toggleItem.target = self
        menu.addItem(toggleItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "MemoBar 종료",
            action: #selector(quitApp),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func quitApp() {
        workspaceManager.flush()
        NSApp.terminate(nil)
    }

    // MARK: - NSPopoverDelegate

    func popoverWillClose(_ notification: Notification) {
        workspaceManager.flush()
        updateStatusItemIcon(force: false)
    }
}
