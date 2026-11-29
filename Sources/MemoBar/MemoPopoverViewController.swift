import AppKit
import MemoBarCore

@MainActor
final class MemoPopoverViewController: NSViewController, NSTextViewDelegate, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    private static let expandedWidth: CGFloat = 520
    private static let collapsedWidth: CGFloat = 360
    private static let popoverHeight: CGFloat = 440
    private static let sidebarExpandedWidth: CGFloat = 176

    private let workspaceManager: MemoWorkspaceManager
    private let onQuit: () -> Void
    private let onRequestClose: () -> Void
    private let onPreferredSizeChange: (NSSize) -> Void

    private var collapsedPageIDs = Set<UUID>()
    private var outlineItems: [MemoWorkspaceManager.OutlineItem] = []
    private var isSyncingUI = false

    // Sidebar
    private let sidebarContainer = NSView()
    private let sidebarSeparator = HairlineDividerView()
    private var sidebarWidthConstraint: NSLayoutConstraint!
    private let sortButton = NSButton(title: "기한순", target: nil, action: nil)
    private let addRootPageButton = NSButton()
    private let outlineScrollView = NSScrollView()
    private let outlineTableView = NSTableView()

    // Right Pane & Top Bar
    private let rightContainer = NSView()
    private let sidebarToggleButton = NSButton()
    private let addDueDateButton = NSButton(title: "기한 없음", target: nil, action: nil)
    private let dueDatePicker = NSDatePicker()
    private let clearDueDateButton = NSButton()

    // Breadcrumb & Title
    private let breadcrumbStack = NSStackView()
    private var breadcrumbHeightConstraint: NSLayoutConstraint!
    private let titleField = NSTextField()

    // Unified Live Markdown Editor
    private let editorScrollView = NSScrollView()
    private let editorTextView = LiveMarkdownTextView()

    // Footer
    private let statusLabel = NSTextField(labelWithString: "저장됨")
    private let addSubpageButton = NSButton(title: "+ 하위 페이지", target: nil, action: nil)
    private let quitButton = NSButton(title: "종료", target: nil, action: nil)

    private static let shortDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.dateFormat = "M/d"
        return formatter
    }()

    private static let timeOnlyFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static let fullDateTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.dateFormat = "yyyy. M. d. HH:mm"
        return formatter
    }()

    init(
        workspaceManager: MemoWorkspaceManager,
        onQuit: @escaping () -> Void,
        onRequestClose: @escaping () -> Void,
        onPreferredSizeChange: @escaping (NSSize) -> Void
    ) {
        self.workspaceManager = workspaceManager
        self.onQuit = onQuit
        self.onRequestClose = onRequestClose
        self.onPreferredSizeChange = onPreferredSizeChange
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        let initialWidth = workspaceManager.workspace.isSidebarVisible ? Self.expandedWidth : Self.collapsedWidth
        let rootView = NSView(frame: NSRect(x: 0, y: 0, width: initialWidth, height: Self.popoverHeight))
        rootView.appearance = NSAppearance(named: .darkAqua)
        rootView.wantsLayer = true
        rootView.layer?.backgroundColor = MemoBarTheme.editorBackground.cgColor
        view = rootView

        configureSidebar()
        configureRightHeader()
        configureBreadcrumbAndTitle()
        configureEditor()
        configureFooter()
        layoutUI()
        bindManager()

        reloadOutlineAndEditor(selectCurrentInTable: true)
        applySidebarVisibility(workspaceManager.workspace.isSidebarVisible, notifySize: false)
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        applyDarkPopoverWindowChrome()
    }

    private func applyDarkPopoverWindowChrome() {
        guard let window = view.window else { return }
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = MemoBarTheme.chromeBackground
        if let frameView = window.contentView?.superview {
            frameView.wantsLayer = true
            frameView.layer?.backgroundColor = MemoBarTheme.chromeBackground.cgColor
        }
    }

    func focusEditor() {
        view.window?.makeFirstResponder(editorTextView)
    }

    override func cancelOperation(_ sender: Any?) {
        onRequestClose()
    }

    // MARK: - Configuration

    private func configureSidebar() {
        sidebarContainer.translatesAutoresizingMaskIntoConstraints = false
        sidebarContainer.wantsLayer = true
        sidebarContainer.layer?.backgroundColor = MemoBarTheme.sidebarBackground.cgColor

        sortButton.target = self
        sortButton.action = #selector(handleToggleSort)
        sortButton.isBordered = false
        sortButton.wantsLayer = true
        sortButton.layer?.cornerRadius = 4.5
        sortButton.toolTip = "같은 부모 아래에서 기한순으로 정렬 (기한 없음은 뒤로)"
        sortButton.setAccessibilityLabel("기한순 정렬 전환")
        sortButton.translatesAutoresizingMaskIntoConstraints = false

        addRootPageButton.target = self
        addRootPageButton.action = #selector(handleAddRootPage)
        addRootPageButton.isBordered = false
        addRootPageButton.image = NSImage(systemSymbolName: "plus", accessibilityDescription: "새 페이지")
        addRootPageButton.contentTintColor = MemoBarTheme.secondaryText
        addRootPageButton.toolTip = "새 페이지 추가"
        addRootPageButton.setAccessibilityLabel("새 페이지 추가")
        addRootPageButton.translatesAutoresizingMaskIntoConstraints = false

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("OutlineColumn"))
        column.resizingMask = .autoresizingMask
        outlineTableView.addTableColumn(column)
        outlineTableView.headerView = nil
        outlineTableView.backgroundColor = .clear
        outlineTableView.rowHeight = 28
        outlineTableView.intercellSpacing = NSSize(width: 0, height: 2)
        outlineTableView.selectionHighlightStyle = .regular
        outlineTableView.style = .plain
        outlineTableView.dataSource = self
        outlineTableView.delegate = self

        let menu = NSMenu()
        let addSubItem = NSMenuItem(title: "하위 페이지 추가", action: #selector(handleContextAddSubpage), keyEquivalent: "")
        addSubItem.target = self
        menu.addItem(addSubItem)
        let deleteItem = NSMenuItem(title: "페이지 삭제", action: #selector(handleContextDeletePage), keyEquivalent: "")
        deleteItem.target = self
        menu.addItem(deleteItem)
        outlineTableView.menu = menu

        outlineScrollView.documentView = outlineTableView
        outlineScrollView.hasVerticalScroller = true
        outlineScrollView.hasHorizontalScroller = false
        outlineScrollView.autohidesScrollers = true
        outlineScrollView.drawsBackground = false
        outlineScrollView.borderType = .noBorder
        outlineScrollView.translatesAutoresizingMaskIntoConstraints = false
    }

    private func configureRightHeader() {
        rightContainer.translatesAutoresizingMaskIntoConstraints = false
        rightContainer.wantsLayer = true
        rightContainer.layer?.backgroundColor = MemoBarTheme.editorBackground.cgColor

        sidebarToggleButton.target = self
        sidebarToggleButton.action = #selector(handleToggleSidebar)
        sidebarToggleButton.isBordered = false
        sidebarToggleButton.image = NSImage(systemSymbolName: "sidebar.left", accessibilityDescription: "목차 열기/접기")
        sidebarToggleButton.contentTintColor = MemoBarTheme.secondaryText
        sidebarToggleButton.toolTip = "페이지 목차 열기/접기"
        sidebarToggleButton.setAccessibilityLabel("페이지 목차 열기 또는 접기")
        sidebarToggleButton.translatesAutoresizingMaskIntoConstraints = false

        addDueDateButton.target = self
        addDueDateButton.action = #selector(handleAddDueDate)
        addDueDateButton.isBordered = false
        addDueDateButton.wantsLayer = true
        addDueDateButton.layer?.cornerRadius = 5
        addDueDateButton.layer?.backgroundColor = MemoBarTheme.controlTrack.cgColor
        addDueDateButton.layer?.borderWidth = 0.75
        addDueDateButton.layer?.borderColor = MemoBarTheme.subtleBorder.cgColor
        addDueDateButton.image = NSImage(systemSymbolName: "calendar", accessibilityDescription: "기한 선택")
        addDueDateButton.imagePosition = .imageLeading
        addDueDateButton.contentTintColor = MemoBarTheme.secondaryText
        addDueDateButton.attributedTitle = NSAttributedString(
            string: " 기한 없음 ",
            attributes: [
                .font: NSFont.systemFont(ofSize: 11, weight: .regular),
                .foregroundColor: MemoBarTheme.secondaryText
            ]
        )
        addDueDateButton.toolTip = "페이지 기한(날짜 및 시간) 설정"
        addDueDateButton.setAccessibilityLabel("기한 설정")
        addDueDateButton.translatesAutoresizingMaskIntoConstraints = false

        dueDatePicker.datePickerStyle = .textFieldAndStepper
        dueDatePicker.datePickerElements = [.yearMonthDay, .hourMinute]
        dueDatePicker.controlSize = .small
        dueDatePicker.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        dueDatePicker.textColor = MemoBarTheme.primaryText
        dueDatePicker.backgroundColor = MemoBarTheme.controlTrack
        dueDatePicker.drawsBackground = true
        dueDatePicker.isBezeled = true
        dueDatePicker.locale = Locale(identifier: "ko_KR")
        dueDatePicker.target = self
        dueDatePicker.action = #selector(handleDueDateChanged)
        dueDatePicker.translatesAutoresizingMaskIntoConstraints = false

        clearDueDateButton.target = self
        clearDueDateButton.action = #selector(handleClearDueDate)
        clearDueDateButton.isBordered = false
        clearDueDateButton.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "기한 해제")
        clearDueDateButton.contentTintColor = MemoBarTheme.tertiaryText
        clearDueDateButton.toolTip = "기한 해제"
        clearDueDateButton.setAccessibilityLabel("기한 해제")
        clearDueDateButton.translatesAutoresizingMaskIntoConstraints = false
    }

    private func configureBreadcrumbAndTitle() {
        breadcrumbStack.orientation = .horizontal
        breadcrumbStack.alignment = .centerY
        breadcrumbStack.spacing = 4
        breadcrumbStack.translatesAutoresizingMaskIntoConstraints = false

        titleField.placeholderAttributedString = NSAttributedString(
            string: "페이지 제목",
            attributes: [
                .font: NSFont.systemFont(ofSize: 16, weight: .semibold),
                .foregroundColor: MemoBarTheme.tertiaryText
            ]
        )
        titleField.isBordered = false
        titleField.drawsBackground = false
        titleField.focusRingType = .none
        titleField.font = NSFont.systemFont(ofSize: 16, weight: .semibold)
        titleField.textColor = MemoBarTheme.primaryText
        titleField.delegate = self
        titleField.translatesAutoresizingMaskIntoConstraints = false
    }

    private func configureEditor() {
        editorTextView.delegate = self
        editorTextView.placeholderText = "메모를 입력하세요...\n# 제목 · **굵게** · - [ ] 체크박스 · `코드`\n/page 제목 + Enter로 하위 페이지 생성"
        editorTextView.font = NSFont.systemFont(ofSize: 13.5, weight: .regular)
        editorTextView.textColor = MemoBarTheme.primaryText
        editorTextView.insertionPointColor = MemoBarTheme.primaryText
        editorTextView.selectedTextAttributes = [
            .backgroundColor: NSColor(white: 1.0, alpha: 0.22),
            .foregroundColor: NSColor.white
        ]
        editorTextView.drawsBackground = false
        editorTextView.isRichText = false
        editorTextView.allowsUndo = true
        editorTextView.isAutomaticQuoteSubstitutionEnabled = false
        editorTextView.isAutomaticDashSubstitutionEnabled = false
        editorTextView.isAutomaticSpellingCorrectionEnabled = false
        editorTextView.textContainerInset = NSSize(width: 14, height: 10)
        editorTextView.isVerticallyResizable = true
        editorTextView.isHorizontallyResizable = false
        editorTextView.autoresizingMask = [.width]
        editorTextView.minSize = NSSize(width: 0, height: 0)
        editorTextView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        editorTextView.textContainer?.widthTracksTextView = true
        editorTextView.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)

        editorScrollView.documentView = editorTextView
        editorScrollView.hasVerticalScroller = true
        editorScrollView.hasHorizontalScroller = false
        editorScrollView.autohidesScrollers = true
        editorScrollView.borderType = .noBorder
        editorScrollView.drawsBackground = false
        editorScrollView.translatesAutoresizingMaskIntoConstraints = false
    }

    private func configureFooter() {
        statusLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        statusLabel.textColor = MemoBarTheme.tertiaryText
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        addSubpageButton.target = self
        addSubpageButton.action = #selector(handleAddSubpageButton)
        addSubpageButton.isBordered = false
        addSubpageButton.attributedTitle = NSAttributedString(
            string: "+ 하위 페이지",
            attributes: [
                .font: NSFont.systemFont(ofSize: 11, weight: .medium),
                .foregroundColor: MemoBarTheme.secondaryText
            ]
        )
        addSubpageButton.toolTip = "현재 페이지 아래 하위 페이지 만들기 (/page)"
        addSubpageButton.translatesAutoresizingMaskIntoConstraints = false

        quitButton.target = self
        quitButton.action = #selector(handleQuitClicked)
        quitButton.isBordered = false
        quitButton.attributedTitle = NSAttributedString(
            string: "종료",
            attributes: [
                .font: NSFont.systemFont(ofSize: 11, weight: .medium),
                .foregroundColor: MemoBarTheme.secondaryText
            ]
        )
        quitButton.toolTip = "MemoBar 종료 (⌘Q)"
        quitButton.translatesAutoresizingMaskIntoConstraints = false
    }

    private func layoutUI() {
        // Sidebar internals
        let sidebarHeader = NSView()
        sidebarHeader.translatesAutoresizingMaskIntoConstraints = false

        let sidebarTitle = NSTextField(labelWithString: "목차")
        sidebarTitle.font = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
        sidebarTitle.textColor = MemoBarTheme.secondaryText
        sidebarTitle.translatesAutoresizingMaskIntoConstraints = false

        let sidebarHeaderDivider = HairlineDividerView()

        sidebarHeader.addSubview(sidebarTitle)
        sidebarHeader.addSubview(sortButton)
        sidebarHeader.addSubview(addRootPageButton)

        sidebarContainer.addSubview(sidebarHeader)
        sidebarContainer.addSubview(sidebarHeaderDivider)
        sidebarContainer.addSubview(outlineScrollView)

        // Right pane
        let topBar = NSView()
        topBar.translatesAutoresizingMaskIntoConstraints = false

        let dueDateStack = NSStackView(views: [addDueDateButton, dueDatePicker, clearDueDateButton])
        dueDateStack.orientation = .horizontal
        dueDateStack.alignment = .centerY
        dueDateStack.spacing = 4
        dueDateStack.translatesAutoresizingMaskIntoConstraints = false

        topBar.addSubview(sidebarToggleButton)
        topBar.addSubview(dueDateStack)

        let topDivider = HairlineDividerView()
        let titleDivider = HairlineDividerView()
        let footerDivider = HairlineDividerView()

        let footerView = NSView()
        footerView.translatesAutoresizingMaskIntoConstraints = false
        footerView.addSubview(statusLabel)
        footerView.addSubview(addSubpageButton)
        footerView.addSubview(quitButton)

        rightContainer.addSubview(topBar)
        rightContainer.addSubview(topDivider)
        rightContainer.addSubview(breadcrumbStack)
        rightContainer.addSubview(titleField)
        rightContainer.addSubview(titleDivider)
        rightContainer.addSubview(editorScrollView)
        rightContainer.addSubview(footerDivider)
        rightContainer.addSubview(footerView)

        view.addSubview(sidebarContainer)
        view.addSubview(sidebarSeparator)
        view.addSubview(rightContainer)

        sidebarWidthConstraint = sidebarContainer.widthAnchor.constraint(equalToConstant: Self.sidebarExpandedWidth)
        breadcrumbHeightConstraint = breadcrumbStack.heightAnchor.constraint(equalToConstant: 0)

        NSLayoutConstraint.activate([
            // Root split
            sidebarContainer.topAnchor.constraint(equalTo: view.topAnchor),
            sidebarContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            sidebarContainer.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            sidebarWidthConstraint,

            sidebarSeparator.topAnchor.constraint(equalTo: view.topAnchor),
            sidebarSeparator.leadingAnchor.constraint(equalTo: sidebarContainer.trailingAnchor),
            sidebarSeparator.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            sidebarSeparator.widthAnchor.constraint(equalToConstant: 1),

            rightContainer.topAnchor.constraint(equalTo: view.topAnchor),
            rightContainer.leadingAnchor.constraint(equalTo: sidebarSeparator.trailingAnchor),
            rightContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            rightContainer.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            // Sidebar header & outline
            sidebarHeader.topAnchor.constraint(equalTo: sidebarContainer.topAnchor),
            sidebarHeader.leadingAnchor.constraint(equalTo: sidebarContainer.leadingAnchor),
            sidebarHeader.trailingAnchor.constraint(equalTo: sidebarContainer.trailingAnchor),
            sidebarHeader.heightAnchor.constraint(equalToConstant: 36),

            sidebarTitle.leadingAnchor.constraint(equalTo: sidebarHeader.leadingAnchor, constant: 10),
            sidebarTitle.centerYAnchor.constraint(equalTo: sidebarHeader.centerYAnchor),

            addRootPageButton.trailingAnchor.constraint(equalTo: sidebarHeader.trailingAnchor, constant: -8),
            addRootPageButton.centerYAnchor.constraint(equalTo: sidebarHeader.centerYAnchor),
            addRootPageButton.widthAnchor.constraint(equalToConstant: 20),
            addRootPageButton.heightAnchor.constraint(equalToConstant: 20),

            sortButton.trailingAnchor.constraint(equalTo: addRootPageButton.leadingAnchor, constant: -6),
            sortButton.centerYAnchor.constraint(equalTo: sidebarHeader.centerYAnchor),
            sortButton.heightAnchor.constraint(equalToConstant: 20),

            sidebarHeaderDivider.topAnchor.constraint(equalTo: sidebarHeader.bottomAnchor),
            sidebarHeaderDivider.leadingAnchor.constraint(equalTo: sidebarContainer.leadingAnchor),
            sidebarHeaderDivider.trailingAnchor.constraint(equalTo: sidebarContainer.trailingAnchor),
            sidebarHeaderDivider.heightAnchor.constraint(equalToConstant: 1),

            outlineScrollView.topAnchor.constraint(equalTo: sidebarHeaderDivider.bottomAnchor, constant: 4),
            outlineScrollView.leadingAnchor.constraint(equalTo: sidebarContainer.leadingAnchor, constant: 4),
            outlineScrollView.trailingAnchor.constraint(equalTo: sidebarContainer.trailingAnchor, constant: -4),
            outlineScrollView.bottomAnchor.constraint(equalTo: sidebarContainer.bottomAnchor, constant: -4),

            // Right top bar
            topBar.topAnchor.constraint(equalTo: rightContainer.topAnchor),
            topBar.leadingAnchor.constraint(equalTo: rightContainer.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: rightContainer.trailingAnchor),
            topBar.heightAnchor.constraint(equalToConstant: 36),

            sidebarToggleButton.leadingAnchor.constraint(equalTo: topBar.leadingAnchor, constant: 10),
            sidebarToggleButton.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            sidebarToggleButton.widthAnchor.constraint(equalToConstant: 22),
            sidebarToggleButton.heightAnchor.constraint(equalToConstant: 22),

            addDueDateButton.heightAnchor.constraint(equalToConstant: 22),

            dueDateStack.leadingAnchor.constraint(equalTo: sidebarToggleButton.trailingAnchor, constant: 8),
            dueDateStack.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            dueDateStack.trailingAnchor.constraint(lessThanOrEqualTo: topBar.trailingAnchor, constant: -10),

            topDivider.topAnchor.constraint(equalTo: topBar.bottomAnchor),
            topDivider.leadingAnchor.constraint(equalTo: rightContainer.leadingAnchor),
            topDivider.trailingAnchor.constraint(equalTo: rightContainer.trailingAnchor),
            topDivider.heightAnchor.constraint(equalToConstant: 1),

            // Breadcrumb & Title
            breadcrumbStack.topAnchor.constraint(equalTo: topDivider.bottomAnchor, constant: 6),
            breadcrumbStack.leadingAnchor.constraint(equalTo: rightContainer.leadingAnchor, constant: 14),
            breadcrumbStack.trailingAnchor.constraint(lessThanOrEqualTo: rightContainer.trailingAnchor, constant: -14),
            breadcrumbHeightConstraint,

            titleField.topAnchor.constraint(equalTo: breadcrumbStack.bottomAnchor, constant: 4),
            titleField.leadingAnchor.constraint(equalTo: rightContainer.leadingAnchor, constant: 14),
            titleField.trailingAnchor.constraint(equalTo: rightContainer.trailingAnchor, constant: -14),

            titleDivider.topAnchor.constraint(equalTo: titleField.bottomAnchor, constant: 8),
            titleDivider.leadingAnchor.constraint(equalTo: rightContainer.leadingAnchor, constant: 14),
            titleDivider.trailingAnchor.constraint(equalTo: rightContainer.trailingAnchor, constant: -14),
            titleDivider.heightAnchor.constraint(equalToConstant: 1),

            // Unified Live Markdown Editor
            editorScrollView.topAnchor.constraint(equalTo: titleDivider.bottomAnchor, constant: 4),
            editorScrollView.leadingAnchor.constraint(equalTo: rightContainer.leadingAnchor),
            editorScrollView.trailingAnchor.constraint(equalTo: rightContainer.trailingAnchor),
            editorScrollView.bottomAnchor.constraint(equalTo: footerDivider.topAnchor),

            // Footer
            footerDivider.leadingAnchor.constraint(equalTo: rightContainer.leadingAnchor),
            footerDivider.trailingAnchor.constraint(equalTo: rightContainer.trailingAnchor),
            footerDivider.bottomAnchor.constraint(equalTo: footerView.topAnchor),
            footerDivider.heightAnchor.constraint(equalToConstant: 1),

            footerView.leadingAnchor.constraint(equalTo: rightContainer.leadingAnchor),
            footerView.trailingAnchor.constraint(equalTo: rightContainer.trailingAnchor),
            footerView.bottomAnchor.constraint(equalTo: rightContainer.bottomAnchor),
            footerView.heightAnchor.constraint(equalToConstant: 30),

            statusLabel.leadingAnchor.constraint(equalTo: footerView.leadingAnchor, constant: 14),
            statusLabel.centerYAnchor.constraint(equalTo: footerView.centerYAnchor),

            addSubpageButton.centerYAnchor.constraint(equalTo: footerView.centerYAnchor),
            addSubpageButton.trailingAnchor.constraint(equalTo: quitButton.leadingAnchor, constant: -12),

            quitButton.trailingAnchor.constraint(equalTo: footerView.trailingAnchor, constant: -12),
            quitButton.centerYAnchor.constraint(equalTo: footerView.centerYAnchor)
        ])
    }

    private func bindManager() {
        workspaceManager.onStateChange = { [weak self] state in
            self?.updateStatusLabel(for: state)
        }
        workspaceManager.onWorkspaceChange = { [weak self] in
            self?.reloadOutlineAndEditor(selectCurrentInTable: true)
        }
    }

    // MARK: - Sync UI

    private func reloadOutlineAndEditor(selectCurrentInTable: Bool) {
        isSyncingUI = true
        defer { isSyncingUI = false }

        // Sort button appearance
        let isSorted = workspaceManager.workspace.sortByDueDate
        sortButton.attributedTitle = NSAttributedString(
            string: isSorted ? " 기한순 ✓ " : " 기한순 ",
            attributes: [
                .font: NSFont.systemFont(ofSize: 10.5, weight: isSorted ? .semibold : .regular),
                .foregroundColor: isSorted ? MemoBarTheme.primaryText : MemoBarTheme.secondaryText
            ]
        )
        sortButton.layer?.backgroundColor = isSorted
            ? MemoBarTheme.controlSelectedFill.cgColor
            : NSColor.clear.cgColor
        sortButton.layer?.borderWidth = isSorted ? 0.5 : 0
        sortButton.layer?.borderColor = isSorted
            ? MemoBarTheme.subtleBorder.cgColor
            : NSColor.clear.cgColor

        // Outline
        outlineItems = workspaceManager.flattenedOutline(collapsedIDs: collapsedPageIDs)
        outlineTableView.reloadData()

        let currentPage = workspaceManager.selectedPage
        if selectCurrentInTable,
           let row = outlineItems.firstIndex(where: { $0.page.id == currentPage.id }) {
            outlineTableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }

        // Due date + time controls
        if let effectiveDate = currentPage.effectiveDueDate() {
            addDueDateButton.isHidden = true
            dueDatePicker.isHidden = false
            clearDueDateButton.isHidden = false
            dueDatePicker.dateValue = effectiveDate
        } else {
            addDueDateButton.isHidden = false
            dueDatePicker.isHidden = true
            clearDueDateButton.isHidden = true
        }

        // Breadcrumb
        updateBreadcrumb(for: currentPage)

        // Title & Body
        if titleField.stringValue != currentPage.title {
            titleField.stringValue = currentPage.title
        }
        if editorTextView.string != currentPage.body {
            editorTextView.string = currentPage.body
            editorTextView.applyLiveMarkdownStyling()
            editorTextView.needsDisplay = true
        }
    }

    private func updateBreadcrumb(for page: MemoPage) {
        for arranged in breadcrumbStack.arrangedSubviews {
            breadcrumbStack.removeArrangedSubview(arranged)
            arranged.removeFromSuperview()
        }

        let path = workspaceManager.breadcrumbPath(for: page.id)
        guard path.count > 1 else {
            breadcrumbHeightConstraint.constant = 0
            breadcrumbStack.isHidden = true
            return
        }

        breadcrumbStack.isHidden = false
        breadcrumbHeightConstraint.constant = 18

        for (index, item) in path.dropLast().enumerated() {
            if index > 0 {
                let sep = NSTextField(labelWithString: "›")
                sep.font = NSFont.systemFont(ofSize: 11)
                sep.textColor = MemoBarTheme.tertiaryText
                breadcrumbStack.addArrangedSubview(sep)
            }
            let button = NSButton(title: item.displayTitle, target: self, action: #selector(handleBreadcrumbClick(_:)))
            button.isBordered = false
            button.attributedTitle = NSAttributedString(
                string: item.displayTitle,
                attributes: [
                    .font: NSFont.systemFont(ofSize: 11, weight: .regular),
                    .foregroundColor: MemoBarTheme.secondaryText
                ]
            )
            button.identifier = NSUserInterfaceItemIdentifier(item.id.uuidString)
            breadcrumbStack.addArrangedSubview(button)
        }
    }

    private func applySidebarVisibility(_ visible: Bool, notifySize: Bool) {
        sidebarContainer.isHidden = !visible
        sidebarSeparator.isHidden = !visible
        sidebarWidthConstraint.constant = visible ? Self.sidebarExpandedWidth : 0
        sidebarToggleButton.contentTintColor = visible ? MemoBarTheme.primaryText : MemoBarTheme.secondaryText

        if notifySize {
            let width = visible ? Self.expandedWidth : Self.collapsedWidth
            onPreferredSizeChange(NSSize(width: width, height: Self.popoverHeight))
        }
    }

    private func updateStatusLabel(for state: MemoWorkspaceManager.SaveState) {
        switch state {
        case .saved:
            statusLabel.stringValue = "저장됨"
            statusLabel.textColor = MemoBarTheme.tertiaryText
            statusLabel.toolTip = workspaceManager.workspaceFileURL.path
        case .saving:
            statusLabel.stringValue = "저장 중…"
            statusLabel.textColor = MemoBarTheme.secondaryText
            statusLabel.toolTip = nil
        case .failed(let message):
            statusLabel.stringValue = "저장 실패"
            statusLabel.textColor = MemoBarTheme.errorText
            statusLabel.toolTip = message
        }
    }

    // MARK: - Actions

    @objc private func handleToggleSidebar() {
        let next = !workspaceManager.workspace.isSidebarVisible
        workspaceManager.setSidebarVisible(next)
        applySidebarVisibility(next, notifySize: true)
    }

    @objc private func handleToggleSort() {
        workspaceManager.setSortByDueDate(!workspaceManager.workspace.sortByDueDate)
    }

    @objc private func handleAddRootPage() {
        workspaceManager.createPage(parentID: nil, title: "새 페이지", body: "", select: true)
        focusTitleField()
    }

    @objc private func handleAddSubpageButton() {
        let parentID = workspaceManager.selectedPage.id
        collapsedPageIDs.remove(parentID)
        workspaceManager.createPage(parentID: parentID, title: "새 하위 페이지", body: "", select: true)
        focusTitleField()
    }

    @objc private func handleContextAddSubpage() {
        let clickedRow = outlineTableView.clickedRow
        let parentID: UUID
        if clickedRow >= 0, clickedRow < outlineItems.count {
            parentID = outlineItems[clickedRow].page.id
        } else {
            parentID = workspaceManager.selectedPage.id
        }
        collapsedPageIDs.remove(parentID)
        workspaceManager.createPage(parentID: parentID, title: "새 하위 페이지", body: "", select: true)
        focusTitleField()
    }

    @objc private func handleContextDeletePage() {
        let clickedRow = outlineTableView.clickedRow
        guard clickedRow >= 0, clickedRow < outlineItems.count else { return }
        let target = outlineItems[clickedRow].page
        workspaceManager.deletePage(id: target.id)
    }

    @objc private func handleBreadcrumbClick(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue,
              let targetID = UUID(uuidString: raw) else { return }
        workspaceManager.selectPage(id: targetID)
    }

    @objc private func handleAddDueDate() {
        let now = Date()
        let calendar = Calendar.current
        // Default to end of today (23:59) if more than 1 hour away; otherwise 2 hours from now
        let endOfToday = calendar.date(bySettingHour: 23, minute: 59, second: 0, of: now) ?? now.addingTimeInterval(7200)
        let defaultDue = endOfToday.timeIntervalSince(now) > DueDateUrgency.defaultThreshold
            ? endOfToday
            : now.addingTimeInterval(7200)
        workspaceManager.updateDueDate(defaultDue, hasTime: true, for: workspaceManager.selectedPage.id)
    }

    @objc private func handleDueDateChanged() {
        guard !isSyncingUI else { return }
        workspaceManager.updateDueDate(dueDatePicker.dateValue, hasTime: true, for: workspaceManager.selectedPage.id)
    }

    @objc private func handleClearDueDate() {
        workspaceManager.updateDueDate(nil, hasTime: false, for: workspaceManager.selectedPage.id)
    }

    @objc private func handleDisclosureToggle(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue,
              let pageID = UUID(uuidString: raw) else { return }
        if collapsedPageIDs.contains(pageID) {
            collapsedPageIDs.remove(pageID)
        } else {
            collapsedPageIDs.insert(pageID)
        }
        reloadOutlineAndEditor(selectCurrentInTable: true)
    }

    @objc private func handleQuitClicked() {
        onQuit()
    }

    private func focusTitleField() {
        view.window?.makeFirstResponder(titleField)
        titleField.selectText(nil)
    }

    // MARK: - NSTextFieldDelegate (Title)

    func controlTextDidChange(_ obj: Notification) {
        guard !isSyncingUI else { return }
        guard let field = obj.object as? NSTextField, field === titleField else { return }
        workspaceManager.updateTitle(titleField.stringValue, for: workspaceManager.selectedPage.id)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            view.window?.makeFirstResponder(editorTextView)
            return true
        }
        return false
    }

    // MARK: - NSTextViewDelegate (Unified Live Markdown Editor)

    func textDidChange(_ notification: Notification) {
        guard !isSyncingUI else { return }
        guard let tv = notification.object as? LiveMarkdownTextView, tv === editorTextView else { return }
        workspaceManager.updateBody(editorTextView.string, for: workspaceManager.selectedPage.id)
        if !editorTextView.hasMarkedText() {
            editorTextView.applyLiveMarkdownStyling()
        }
        editorTextView.needsDisplay = true
    }

    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard textView === editorTextView else { return false }
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            let currentBody = editorTextView.string
            let cursor = editorTextView.selectedRange().location
            if let parsed = SlashPageCommand.parse(body: currentBody, cursorLocation: cursor) {
                let parentID = workspaceManager.selectedPage.id
                workspaceManager.updateBody(parsed.updatedBody, for: parentID)
                collapsedPageIDs.remove(parentID)
                workspaceManager.createPage(
                    parentID: parentID,
                    title: parsed.title,
                    body: "",
                    select: true
                )
                if parsed.title == "새 하위 페이지" {
                    focusTitleField()
                } else {
                    focusEditor()
                }
                return true
            }
        }
        return false
    }

    // MARK: - NSTableViewDataSource & Delegate (Outline)

    func numberOfRows(in tableView: NSTableView) -> Int {
        outlineItems.count
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        AchromaticTableRowView()
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row >= 0, row < outlineItems.count else { return nil }
        let item = outlineItems[row]
        let isSelected = item.page.id == workspaceManager.selectedPage.id
        let cell = NSTableCellView()

        let leadingIndent = CGFloat(item.depth) * 14 + 6

        let disclosureButton = NSButton()
        disclosureButton.isBordered = false
        disclosureButton.translatesAutoresizingMaskIntoConstraints = false
        if item.hasChildren {
            let isCollapsed = collapsedPageIDs.contains(item.page.id)
            let symbolName = isCollapsed ? "chevron.right" : "chevron.down"
            disclosureButton.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)
            disclosureButton.contentTintColor = isSelected ? MemoBarTheme.primaryText : MemoBarTheme.secondaryText
            disclosureButton.target = self
            disclosureButton.action = #selector(handleDisclosureToggle(_:))
            disclosureButton.identifier = NSUserInterfaceItemIdentifier(item.page.id.uuidString)
        } else {
            disclosureButton.isHidden = true
        }

        let titleLabel = NSTextField(labelWithString: item.page.displayTitle)
        titleLabel.font = NSFont.systemFont(
            ofSize: 12.5,
            weight: isSelected ? .semibold : (item.depth == 0 ? .medium : .regular)
        )
        titleLabel.textColor = isSelected ? NSColor.white : MemoBarTheme.primaryText.withAlphaComponent(0.82)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        cell.addSubview(disclosureButton)
        cell.addSubview(titleLabel)

        var constraints: [NSLayoutConstraint] = [
            disclosureButton.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: leadingIndent),
            disclosureButton.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            disclosureButton.widthAnchor.constraint(equalToConstant: 14),
            disclosureButton.heightAnchor.constraint(equalToConstant: 14),

            titleLabel.leadingAnchor.constraint(equalTo: disclosureButton.trailingAnchor, constant: 2),
            titleLabel.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
        ]

        if let effectiveDue = item.page.effectiveDueDate() {
            let isToday = Calendar.current.isDateInToday(effectiveDue)
            let labelText = isToday
                ? Self.timeOnlyFormatter.string(from: effectiveDue)
                : Self.shortDateFormatter.string(from: effectiveDue)
            let dueLabel = NSTextField(labelWithString: labelText)
            dueLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
            dueLabel.textColor = dueDateColor(for: item.page)
            dueLabel.toolTip = Self.fullDateTimeFormatter.string(from: effectiveDue)
            dueLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
            dueLabel.setContentHuggingPriority(.required, for: .horizontal)
            dueLabel.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(dueLabel)

            constraints.append(contentsOf: [
                dueLabel.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -8),
                dueLabel.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: dueLabel.leadingAnchor, constant: -4)
            ])
        } else {
            constraints.append(
                titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -8)
            )
        }

        NSLayoutConstraint.activate(constraints)
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isSyncingUI else { return }
        let row = outlineTableView.selectedRow
        guard row >= 0, row < outlineItems.count else { return }
        let targetID = outlineItems[row].page.id
        workspaceManager.selectPage(id: targetID)
    }

    private func dueDateColor(for page: MemoPage) -> NSColor {
        switch DueDateUrgency.status(for: page) {
        case .overdue, .imminent:
            return MemoBarTheme.urgentText
        case .normal:
            if let deadline = page.effectiveDueDate(), Calendar.current.isDateInToday(deadline) {
                return MemoBarTheme.primaryText
            }
            return MemoBarTheme.secondaryText
        case .none:
            return MemoBarTheme.secondaryText
        }
    }
}

@MainActor
private final class LiveMarkdownTextView: NSTextView {
    var placeholderText: String = "" {
        didSet { needsDisplay = true }
    }

    private var cachedCheckboxes: [MarkdownCheckboxToken] = []
    private var isStyling = false

    private static let defaultParagraphStyle: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 3.5
        style.paragraphSpacing = 2
        return style
    }()

    private static let bodyFont = NSFont.systemFont(ofSize: 13.5, weight: .regular)
    private static let boldFont = NSFont.systemFont(ofSize: 13.5, weight: .bold)
    private static let italicFont = NSFontManager.shared.convert(bodyFont, toHaveTrait: .italicFontMask)
    private static let codeFont = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)

    func applyLiveMarkdownStyling() {
        guard !isStyling, !hasMarkedText(), let storage = textStorage else { return }
        isStyling = true
        defer { isStyling = false }

        let savedRanges = selectedRanges
        let fullRange = NSRange(location: 0, length: storage.length)

        let baseAttributes: [NSAttributedString.Key: Any] = [
            .font: Self.bodyFont,
            .foregroundColor: MemoBarTheme.primaryText,
            .paragraphStyle: Self.defaultParagraphStyle
        ]

        let analysis = LiveMarkdownAnalyzer.analyze(storage.string)
        cachedCheckboxes = analysis.checkboxes

        storage.beginEditing()
        if fullRange.length > 0 {
            storage.setAttributes(baseAttributes, range: fullRange)

            for span in analysis.spans {
                guard span.range.location + span.range.length <= fullRange.length else { continue }
                apply(span: span, to: storage)
            }
        }
        storage.endEditing()

        selectedRanges = savedRanges
        typingAttributes = baseAttributes
    }

    private func apply(span: MarkdownStyleSpan, to storage: NSTextStorage) {
        switch span.kind {
        case .heading(let level):
            let size: CGFloat = switch level {
            case 1: 18
            case 2: 15.5
            default: 14
            }
            let style = NSMutableParagraphStyle()
            style.paragraphSpacingBefore = level == 1 ? 6 : 4
            style.paragraphSpacing = 3
            storage.addAttributes([
                .font: NSFont.systemFont(ofSize: size, weight: .bold),
                .foregroundColor: NSColor.white,
                .paragraphStyle: style
            ], range: span.range)

        case .syntaxMarker:
            storage.addAttribute(.foregroundColor, value: MemoBarTheme.syntaxText, range: span.range)

        case .listMarker:
            storage.addAttributes([
                .foregroundColor: MemoBarTheme.secondaryText,
                .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
            ], range: span.range)

        case .checkboxMarker(let checked):
            storage.addAttributes([
                .foregroundColor: checked ? MemoBarTheme.primaryText : MemoBarTheme.secondaryText,
                .font: NSFont.monospacedSystemFont(ofSize: 12.5, weight: .semibold)
            ], range: span.range)

        case .checkedTaskBody:
            storage.addAttributes([
                .foregroundColor: MemoBarTheme.tertiaryText,
                .strikethroughStyle: NSUnderlineStyle.single.rawValue
            ], range: span.range)

        case .blockquoteBody:
            storage.addAttribute(.foregroundColor, value: MemoBarTheme.secondaryText, range: span.range)

        case .divider:
            storage.addAttribute(.foregroundColor, value: MemoBarTheme.tertiaryText, range: span.range)

        case .bold:
            let existingFont = (storage.attribute(.font, at: span.range.location, effectiveRange: nil) as? NSFont) ?? Self.bodyFont
            let bolded = NSFontManager.shared.convert(existingFont, toHaveTrait: .boldFontMask)
            storage.addAttributes([
                .font: bolded,
                .foregroundColor: NSColor.white
            ], range: span.range)

        case .italic:
            let existingFont = (storage.attribute(.font, at: span.range.location, effectiveRange: nil) as? NSFont) ?? Self.bodyFont
            let italicized = NSFontManager.shared.convert(existingFont, toHaveTrait: .italicFontMask)
            storage.addAttribute(.font, value: italicized, range: span.range)

        case .inlineCode:
            storage.addAttributes([
                .font: Self.codeFont,
                .foregroundColor: MemoBarTheme.primaryText,
                .backgroundColor: MemoBarTheme.inlineCodeBackground
            ], range: span.range)

        case .strikethrough:
            storage.addAttributes([
                .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                .foregroundColor: MemoBarTheme.secondaryText
            ], range: span.range)
        }
    }

    override func mouseDown(with event: NSEvent) {
        // Clicking directly on a [ ] / [x] checkbox bracket toggles it cleanly in-place (with full Undo support)
        if event.clickCount == 1, !hasMarkedText() {
            let point = convert(event.locationInWindow, from: nil)
            let charIndex = characterIndexForInsertion(at: point)
            if let token = cachedCheckboxes.first(where: { NSLocationInRange(charIndex, $0.bracketRange) }) {
                let replacement = token.checked ? "[ ]" : "[x]"
                if shouldChangeText(in: token.bracketRange, replacementString: replacement) {
                    textStorage?.replaceCharacters(in: token.bracketRange, with: replacement)
                    didChangeText()
                    setSelectedRange(NSRange(location: token.bracketRange.location + token.bracketRange.length, length: 0))
                    return
                }
            }
        }
        super.mouseDown(with: event)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        guard string.isEmpty, !hasMarkedText(), !placeholderText.isEmpty else {
            return
        }

        let padding = textContainer?.lineFragmentPadding ?? 5
        let origin = NSPoint(
            x: textContainerInset.width + padding,
            y: textContainerInset.height
        )
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 4
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font ?? Self.bodyFont,
            .foregroundColor: MemoBarTheme.tertiaryText,
            .paragraphStyle: style
        ]
        let rect = NSRect(
            x: origin.x,
            y: origin.y,
            width: max(0, bounds.width - origin.x - textContainerInset.width),
            height: max(0, bounds.height - origin.y)
        )
        placeholderText.draw(in: rect, withAttributes: attributes)
    }

    override func setMarkedText(
        _ string: Any,
        selectedRange: NSRange,
        replacementRange: NSRange
    ) {
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        needsDisplay = true
    }

    override func unmarkText() {
        super.unmarkText()
        applyLiveMarkdownStyling()
        needsDisplay = true
    }
}
