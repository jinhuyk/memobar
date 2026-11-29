import Foundation
import Testing
@testable import MemoBarCore

struct MemoWorkspaceTests {
    private func makeTempDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("MemoBarWorkspaceTests-\(UUID().uuidString)", isDirectory: true)
    }

    private func cleanup(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
    }

    private func makeDate(year: Int, month: Int, day: Int) -> Date {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.calendar = Calendar(identifier: .gregorian)
        components.timeZone = TimeZone(secondsFromGMT: 0)
        return components.date!
    }

    // MARK: - Migration & Persistence

    @Test
    func migratesLegacyMemoTxtLosslesslyIntoFirstPage() throws {
        let dir = makeTempDirectory()
        defer { cleanup(dir) }

        let legacyURL = dir.appendingPathComponent("memo.txt")
        let workspaceURL = dir.appendingPathComponent("workspace.json")

        let legacyContent = "# 기존 메모\n- [ ] 할 일 1\n- `code` 테스트 🎉\n둘째 줄 그대로 유지"
        let legacyStore = FileMemoStore(fileURL: legacyURL)
        try legacyStore.save(legacyContent)

        let workspaceStore = FileMemoWorkspaceStore(
            workspaceFileURL: workspaceURL,
            legacyMemoFileURL: legacyURL
        )

        let migrated = try workspaceStore.loadOrMigrate()
        #expect(migrated.pages.count == 1)
        #expect(migrated.pages[0].parentID == nil)
        #expect(migrated.pages[0].body == legacyContent)
        #expect(migrated.selectedPageID == migrated.pages[0].id)
        #expect(FileManager.default.fileExists(atPath: workspaceURL.path))
        // Original memo.txt remains untouched as a safe backup
        #expect(try String(contentsOf: legacyURL, encoding: .utf8) == legacyContent)
    }

    @Test
    @MainActor
    func persistsAndRestoresHierarchyBodiesDueDatesAndPreferences() throws {
        let dir = makeTempDirectory()
        defer { cleanup(dir) }

        let store = FileMemoWorkspaceStore(
            workspaceFileURL: dir.appendingPathComponent("workspace.json"),
            legacyMemoFileURL: dir.appendingPathComponent("memo.txt")
        )

        let manager = MemoWorkspaceManager(store: store, debounceInterval: 10.0)
        let root = manager.selectedPage
        manager.updateTitle("프로젝트 홈", for: root.id)
        manager.updateBody("# 개요\n**중요** 내용", for: root.id)
        let rootDue = makeDate(year: 2026, month: 12, day: 10)
        manager.updateDueDate(rootDue, for: root.id)

        let child = manager.createPage(
            parentID: root.id,
            title: "세부 계획",
            body: "- [ ] 1단계\n- [x] 완료",
            dueDate: makeDate(year: 2026, month: 12, day: 5)
        )
        manager.setSortByDueDate(true)
        manager.setSidebarVisible(false)
        manager.flush()

        // Relaunch
        let restored = MemoWorkspaceManager(store: store)
        #expect(restored.workspace.pages.count == 2)
        #expect(restored.workspace.sortByDueDate == true)
        #expect(restored.workspace.isSidebarVisible == false)
        #expect(restored.selectedPage.id == child.id)
        #expect(restored.selectedPage.title == "세부 계획")
        #expect(restored.selectedPage.body == "- [ ] 1단계\n- [x] 완료")
        #expect(restored.selectedPage.parentID == root.id)
        #expect(restored.page(for: root.id)?.dueDate == rootDue)
    }

    // MARK: - Hierarchy & Due-Date Sorting

    @Test
    @MainActor
    func dueDateSortingPreservesHierarchyAndPlacesUndatedItemsLast() {
        let dir = makeTempDirectory()
        defer { cleanup(dir) }

        let store = FileMemoWorkspaceStore(
            workspaceFileURL: dir.appendingPathComponent("workspace.json"),
            legacyMemoFileURL: dir.appendingPathComponent("memo.txt")
        )
        let manager = MemoWorkspaceManager(store: store, debounceInterval: 10.0)

        // Root A: no due date
        let rootA = manager.selectedPage
        manager.updateTitle("루트 A (기한 없음)", for: rootA.id)

        // Root B: due 2026-12-20
        let rootB = manager.createPage(
            parentID: nil,
            title: "루트 B (12/20)",
            dueDate: makeDate(year: 2026, month: 12, day: 20)
        )

        // Root C: due 2026-12-05
        let rootC = manager.createPage(
            parentID: nil,
            title: "루트 C (12/05)",
            dueDate: makeDate(year: 2026, month: 12, day: 5)
        )

        // Children under Root B (including one earlier than Root C, to verify hierarchy is preserved!)
        let childBNoDue = manager.createPage(parentID: rootB.id, title: "B-기한없음", dueDate: nil)
        let childBLate = manager.createPage(
            parentID: rootB.id,
            title: "B-12/15",
            dueDate: makeDate(year: 2026, month: 12, day: 15)
        )
        let childBEarly = manager.createPage(
            parentID: rootB.id,
            title: "B-12/01",
            dueDate: makeDate(year: 2026, month: 12, day: 1)
        )

        // Enable due-date sorting
        manager.setSortByDueDate(true)
        let outline = manager.flattenedOutline()
        let orderedIDs = outline.map(\.page.id)
        let depths = outline.map(\.depth)

        // Expected order:
        // 1. Root C (12/05) [depth 0]
        // 2. Root B (12/20) [depth 0]
        //    2a. B-12/01    [depth 1]  <- stays under Root B even though 12/01 < Root C's 12/05!
        //    2b. B-12/15    [depth 1]
        //    2c. B-기한없음  [depth 1]  <- nil dueDate placed last among Root B's children
        // 3. Root A (nil)   [depth 0]  <- nil dueDate placed last among roots
        #expect(orderedIDs == [
            rootC.id,
            rootB.id,
            childBEarly.id,
            childBLate.id,
            childBNoDue.id,
            rootA.id
        ])
        #expect(depths == [0, 0, 1, 1, 1, 0])

        // Disabling due-date sorting restores creation order
        manager.setSortByDueDate(false)
        let manualOrder = manager.flattenedOutline().map(\.page.id)
        #expect(manualOrder == [
            rootA.id,
            rootB.id,
            childBNoDue.id,
            childBLate.id,
            childBEarly.id,
            rootC.id
        ])
    }

    @Test
    @MainActor
    func deletingParentRemovesDescendantsAndKeepsValidSelection() {
        let dir = makeTempDirectory()
        defer { cleanup(dir) }

        let store = FileMemoWorkspaceStore(
            workspaceFileURL: dir.appendingPathComponent("workspace.json"),
            legacyMemoFileURL: dir.appendingPathComponent("memo.txt")
        )
        let manager = MemoWorkspaceManager(store: store, debounceInterval: 10.0)
        let root = manager.selectedPage
        let child = manager.createPage(parentID: root.id, title: "하위", select: true)
        let grandChild = manager.createPage(parentID: child.id, title: "손자", select: true)

        #expect(manager.breadcrumbPath(for: grandChild.id).map(\.id) == [root.id, child.id, grandChild.id])

        manager.deletePage(id: child.id)
        #expect(manager.workspace.pages.map(\.id) == [root.id])
        #expect(manager.selectedPage.id == root.id)
    }

    // MARK: - /page Slash Command

    @Test
    func slashPageCommandParsesTitleAndStripsCommandLine() {
        let body = "상위 메모\n/page 회의록 정리\n다음 줄"
        let cursor = ("상위 메모\n/page 회의록 정리" as NSString).length

        let parsed = SlashPageCommand.parse(body: body, cursorLocation: cursor)
        #expect(parsed?.title == "회의록 정리")
        #expect(parsed?.updatedBody == "상위 메모\n다음 줄")
    }

    @Test
    func slashPageCommandUsesDefaultTitleWhenBlank() {
        let body = "메모\n/page"
        let parsed = SlashPageCommand.parse(body: body, cursorLocation: (body as NSString).length)
        #expect(parsed?.title == "새 하위 페이지")
        #expect(parsed?.updatedBody == "메모")
    }

    @Test
    func slashPageCommandIgnoresNonMatchingLines() {
        #expect(SlashPageCommand.parse(body: "/pages 목록", cursorLocation: 5) == nil)
        #expect(SlashPageCommand.parse(body: "일반 텍스트", cursorLocation: 3) == nil)
    }

    // MARK: - Markdown Parser & Checkbox Toggle

    @Test
    func parsesBasicMarkdownBlocksAndInlines() {
        let md = """
        # 제목 1
        ## 제목 2
        - **굵게** 그리고 `inline_code`
        1. 첫 번째
        - [ ] 미완료 항목
        - [x] 완료 항목
        """

        let blocks = MarkdownParser.parse(md)
        #expect(blocks.count == 6)
        #expect(blocks[0] == .heading(level: 1, inlines: [.text("제목 1")]))
        #expect(blocks[1] == .heading(level: 2, inlines: [.text("제목 2")]))
        #expect(blocks[2] == .bulletItem(inlines: [
            .bold("굵게"),
            .text(" 그리고 "),
            .code("inline_code")
        ]))
        #expect(blocks[3] == .numberedItem(number: "1", inlines: [.text("첫 번째")]))
        #expect(blocks[4] == .checkbox(checked: false, lineIndex: 4, inlines: [.text("미완료 항목")]))
        #expect(blocks[5] == .checkbox(checked: true, lineIndex: 5, inlines: [.text("완료 항목")]))

        let toggled = MarkdownParser.togglingCheckbox(in: md, atLine: 4)
        #expect(toggled.components(separatedBy: "\n")[4] == "- [x] 미완료 항목")

        let untoggled = MarkdownParser.togglingCheckbox(in: toggled, atLine: 5)
        #expect(untoggled.components(separatedBy: "\n")[5] == "- [ ] 완료 항목")
    }

    // MARK: - Due Date Time, Urgency (1h Red Dot) & Legacy Date-Only Compatibility

    @Test
    func urgencyDetectsImminentAndOverdueAcrossHierarchyAndIgnoresUndated() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = makeDateTime(year: 2026, month: 11, day: 28, hour: 10, minute: 0, calendar: calendar)

        let undated = MemoPage(title: "기한 없음", dueDate: nil)
        let farFuture = MemoPage(
            title: "여유 있음",
            dueDate: now.addingTimeInterval(3601),
            hasDueTime: true
        )
        let exactOneHour = MemoPage(
            title: "1시간 이내",
            dueDate: now.addingTimeInterval(3600),
            hasDueTime: true
        )
        let overdue = MemoPage(
            title: "지난 기한",
            dueDate: now.addingTimeInterval(-600),
            hasDueTime: true
        )

        #expect(DueDateUrgency.status(for: undated, now: now, calendar: calendar) == .none)
        #expect(DueDateUrgency.status(for: farFuture, now: now, calendar: calendar) == .normal)
        #expect(DueDateUrgency.status(for: exactOneHour, now: now, calendar: calendar) == .imminent)
        #expect(DueDateUrgency.status(for: overdue, now: now, calendar: calendar) == .overdue)

        #expect(DueDateUrgency.hasUrgentOrOverduePage(in: [undated, farFuture], now: now, calendar: calendar) == false)
        #expect(DueDateUrgency.hasUrgentOrOverduePage(in: [undated, farFuture, exactOneHour], now: now, calendar: calendar) == true)
        #expect(DueDateUrgency.hasUrgentOrOverduePage(in: [undated, overdue], now: now, calendar: calendar) == true)
    }

    @Test
    func legacyDateOnlyPageDecodesWithoutHasDueTimeAndResolvesToEndOfDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!

        // Simulate legacy workspace.json without `hasDueTime`
        let json = """
        {
          "isSidebarVisible": true,
          "pages": [
            {
              "body": "기존 기한 메모",
              "createdAt": "2026-11-27T00:00:00Z",
              "dueDate": "2026-11-28T00:00:00Z",
              "id": "11111111-1111-1111-1111-111111111111",
              "order": 0,
              "title": "기존 페이지",
              "updatedAt": "2026-11-27T00:00:00Z"
            }
          ],
          "schemaVersion": 1,
          "selectedPageID": "11111111-1111-1111-1111-111111111111",
          "sortByDueDate": false
        }
        """

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let workspace = try decoder.decode(MemoWorkspace.self, from: Data(json.utf8))
        let page = try #require(workspace.pages.first)

        #expect(page.hasDueTime == false)
        let effective = try #require(page.effectiveDueDate(calendar: calendar))
        let expectedEndOfDay = makeDateTime(year: 2026, month: 11, day: 28, hour: 23, minute: 59, second: 59, calendar: calendar)
        #expect(effective == expectedEndOfDay)

        // At 22:30 -> normal; at 23:10 -> imminent (< 1h); next day 00:05 -> overdue
        let at2230 = makeDateTime(year: 2026, month: 11, day: 28, hour: 22, minute: 30, calendar: calendar)
        let at2310 = makeDateTime(year: 2026, month: 11, day: 28, hour: 23, minute: 10, calendar: calendar)
        let nextDay = makeDateTime(year: 2026, month: 11, day: 29, hour: 0, minute: 5, calendar: calendar)

        #expect(DueDateUrgency.status(for: page, now: at2230, calendar: calendar) == .normal)
        #expect(DueDateUrgency.status(for: page, now: at2310, calendar: calendar) == .imminent)
        #expect(DueDateUrgency.status(for: page, now: nextDay, calendar: calendar) == .overdue)
    }

    @Test
    @MainActor
    func updatingOrClearingSubpageDueDateRefreshesUrgencyState() {
        let dir = makeTempDirectory()
        defer { cleanup(dir) }

        let store = FileMemoWorkspaceStore(
            workspaceFileURL: dir.appendingPathComponent("workspace.json"),
            legacyMemoFileURL: dir.appendingPathComponent("memo.txt")
        )
        let manager = MemoWorkspaceManager(store: store, debounceInterval: 10.0)
        var dueChangeCount = 0
        manager.onDueDatesChange = { dueChangeCount += 1 }

        let now = Date()
        let root = manager.selectedPage
        let child = manager.createPage(parentID: root.id, title: "하위 할 일")

        #expect(manager.hasUrgentOrOverduePage(now: now) == false)

        // Set overdue due date on subpage -> urgent ON
        manager.updateDueDate(now.addingTimeInterval(-300), hasTime: true, for: child.id)
        #expect(manager.hasUrgentOrOverduePage(now: now) == true)
        #expect(dueChangeCount == 1)

        // Move > 1 hour into future -> urgent OFF
        manager.updateDueDate(now.addingTimeInterval(7200), hasTime: true, for: child.id)
        #expect(manager.hasUrgentOrOverduePage(now: now) == false)
        #expect(dueChangeCount == 2)

        // Set imminent (30m) then clear -> urgent ON then OFF
        manager.updateDueDate(now.addingTimeInterval(1800), hasTime: true, for: child.id)
        #expect(manager.hasUrgentOrOverduePage(now: now) == true)
        manager.updateDueDate(nil, hasTime: false, for: child.id)
        #expect(manager.hasUrgentOrOverduePage(now: now) == false)
    }

    // MARK: - Live Markdown Analyzer

    @Test
    func liveMarkdownAnalyzerFindsSpansAndCheckboxTokensWithoutMutatingText() {
        let sample = """
        # 한글 제목 🚀
        **굵게** 그리고 `code`
        - [ ] 할 일
        - [x] 끝난 일
        """

        let analysis = LiveMarkdownAnalyzer.analyze(sample)
        let nsSample = sample as NSString

        // Heading span present
        #expect(analysis.spans.contains(where: { $0.kind == .heading(level: 1) }))
        // Bold & inline code spans match exact substrings
        let boldSpans = analysis.spans.filter { $0.kind == .bold }
        #expect(boldSpans.count == 1)
        #expect(nsSample.substring(with: boldSpans[0].range) == "굵게")

        let codeSpans = analysis.spans.filter { $0.kind == .inlineCode }
        #expect(codeSpans.count == 1)
        #expect(nsSample.substring(with: codeSpans[0].range) == "code")

        // Checkboxes detected with exact [ ] / [x] bracket ranges
        #expect(analysis.checkboxes.count == 2)
        #expect(analysis.checkboxes[0].checked == false)
        #expect(nsSample.substring(with: analysis.checkboxes[0].bracketRange) == "[ ]")
        #expect(analysis.checkboxes[1].checked == true)
        #expect(nsSample.substring(with: analysis.checkboxes[1].bracketRange) == "[x]")
        #expect(analysis.spans.contains(where: { $0.kind == .checkedTaskBody }))
    }

    private func makeDateTime(
        year: Int,
        month: Int,
        day: Int,
        hour: Int,
        minute: Int,
        second: Int = 0,
        calendar: Calendar
    ) -> Date {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.second = second
        components.calendar = calendar
        components.timeZone = calendar.timeZone
        return components.date!
    }
}
