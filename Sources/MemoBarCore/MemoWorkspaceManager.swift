import Foundation

@MainActor
public final class MemoWorkspaceManager {
    public struct OutlineItem: Equatable, Sendable {
        public let page: MemoPage
        public let depth: Int
        public let hasChildren: Bool

        public init(page: MemoPage, depth: Int, hasChildren: Bool) {
            self.page = page
            self.depth = depth
            self.hasChildren = hasChildren
        }
    }

    public enum SaveState: Equatable, Sendable {
        case saved
        case saving
        case failed(String)
    }

    private let store: any MemoWorkspaceStoring
    private let debounceInterval: TimeInterval
    private var pendingTask: Task<Void, Never>?
    private var lastSavedWorkspace: MemoWorkspace

    public private(set) var workspace: MemoWorkspace
    public var onStateChange: ((SaveState) -> Void)?
    public var onWorkspaceChange: (() -> Void)?
    public var onDueDatesChange: (() -> Void)?

    public init(
        store: any MemoWorkspaceStoring,
        debounceInterval: TimeInterval = 0.4
    ) {
        self.store = store
        self.debounceInterval = debounceInterval
        let loaded = (try? store.loadOrMigrate()) ?? MemoWorkspace.defaultWorkspace()
        self.workspace = loaded
        self.lastSavedWorkspace = loaded
    }

    public var workspaceFileURL: URL {
        store.workspaceFileURL
    }

    public var selectedPage: MemoPage {
        if let selectedID = workspace.selectedPageID,
           let page = workspace.pages.first(where: { $0.id == selectedID }) {
            return page
        }
        return workspace.pages[0]
    }

    public func page(for id: UUID) -> MemoPage? {
        workspace.pages.first(where: { $0.id == id })
    }

    public func hasUrgentOrOverduePage(
        now: Date = Date(),
        threshold: TimeInterval = DueDateUrgency.defaultThreshold,
        calendar: Calendar = .current
    ) -> Bool {
        DueDateUrgency.hasUrgentOrOverduePage(
            in: workspace.pages,
            now: now,
            threshold: threshold,
            calendar: calendar
        )
    }

    // MARK: - Hierarchy & Sorting

    public func children(of parentID: UUID?, calendar: Calendar = .current) -> [MemoPage] {
        let siblings = workspace.pages.filter { $0.parentID == parentID }
        if workspace.sortByDueDate {
            return siblings.sorted { lhs, rhs in
                let lDate = lhs.effectiveDueDate(calendar: calendar)
                let rDate = rhs.effectiveDueDate(calendar: calendar)
                switch (lDate, rDate) {
                case let (ld?, rd?):
                    if ld != rd {
                        return ld < rd
                    }
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                case (nil, nil):
                    break
                }
                if lhs.order != rhs.order {
                    return lhs.order < rhs.order
                }
                if lhs.createdAt != rhs.createdAt {
                    return lhs.createdAt < rhs.createdAt
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }
        } else {
            return siblings.sorted { lhs, rhs in
                if lhs.order != rhs.order {
                    return lhs.order < rhs.order
                }
                if lhs.createdAt != rhs.createdAt {
                    return lhs.createdAt < rhs.createdAt
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }
        }
    }

    public func flattenedOutline(collapsedIDs: Set<UUID> = [], calendar: Calendar = .current) -> [OutlineItem] {
        var result: [OutlineItem] = []

        func visit(parentID: UUID?, depth: Int) {
            let items = children(of: parentID, calendar: calendar)
            for page in items {
                let childList = children(of: page.id, calendar: calendar)
                let hasChildren = !childList.isEmpty
                result.append(OutlineItem(page: page, depth: depth, hasChildren: hasChildren))
                if hasChildren && !collapsedIDs.contains(page.id) {
                    visit(parentID: page.id, depth: depth + 1)
                }
            }
        }

        visit(parentID: nil, depth: 0)
        return result
    }

    public func breadcrumbPath(for id: UUID) -> [MemoPage] {
        var path: [MemoPage] = []
        var visited = Set<UUID>()
        var currentID: UUID? = id

        while let cid = currentID, !visited.contains(cid), let page = page(for: cid) {
            visited.insert(cid)
            path.append(page)
            currentID = page.parentID
        }

        return path.reversed()
    }

    // MARK: - Mutations

    @discardableResult
    public func createPage(
        parentID: UUID?,
        title: String = "새 페이지",
        body: String = "",
        dueDate: Date? = nil,
        hasDueTime: Bool = true,
        select: Bool = true
    ) -> MemoPage {
        let nextOrder = (workspace.pages
            .filter { $0.parentID == parentID }
            .map(\.order)
            .max() ?? -1) + 1

        let now = Date()
        let newPage = MemoPage(
            parentID: parentID,
            title: title,
            body: body,
            dueDate: dueDate,
            hasDueTime: dueDate == nil ? false : hasDueTime,
            order: nextOrder,
            createdAt: now,
            updatedAt: now
        )
        workspace.pages.append(newPage)
        if select {
            workspace.selectedPageID = newPage.id
        }
        scheduleSave()
        onWorkspaceChange?()
        if dueDate != nil {
            onDueDatesChange?()
        }
        return newPage
    }

    public func deletePage(id: UUID) {
        var idsToDelete = Set<UUID>()
        func collectDescendants(of targetID: UUID) {
            idsToDelete.insert(targetID)
            for child in workspace.pages where child.parentID == targetID {
                collectDescendants(of: child.id)
            }
        }
        collectDescendants(of: id)

        let hadDueDate = workspace.pages.contains { idsToDelete.contains($0.id) && $0.dueDate != nil }
        let fallbackParentID = page(for: id)?.parentID
        workspace.pages.removeAll { idsToDelete.contains($0.id) }

        if workspace.pages.isEmpty {
            let fresh = MemoPage(parentID: nil, title: "메모", body: "", order: 0)
            workspace.pages = [fresh]
            workspace.selectedPageID = fresh.id
        } else if let selectedID = workspace.selectedPageID, idsToDelete.contains(selectedID) {
            if let fallbackParentID, workspace.pages.contains(where: { $0.id == fallbackParentID }) {
                workspace.selectedPageID = fallbackParentID
            } else {
                workspace.selectedPageID = flattenedOutline().first?.page.id ?? workspace.pages.first?.id
            }
        }

        scheduleSave()
        onWorkspaceChange?()
        if hadDueDate {
            onDueDatesChange?()
        }
    }

    public func selectPage(id: UUID) {
        guard workspace.pages.contains(where: { $0.id == id }) else { return }
        guard workspace.selectedPageID != id else { return }
        workspace.selectedPageID = id
        scheduleSave()
        onWorkspaceChange?()
    }

    public func updateTitle(_ title: String, for id: UUID) {
        guard let index = workspace.pages.firstIndex(where: { $0.id == id }) else { return }
        guard workspace.pages[index].title != title else { return }
        workspace.pages[index].title = title
        workspace.pages[index].updatedAt = Date()
        scheduleSave()
        onWorkspaceChange?()
    }

    public func updateBody(_ body: String, for id: UUID) {
        guard let index = workspace.pages.firstIndex(where: { $0.id == id }) else { return }
        guard workspace.pages[index].body != body else { return }
        workspace.pages[index].body = body
        workspace.pages[index].updatedAt = Date()
        scheduleSave()
    }

    public func updateDueDate(_ dueDate: Date?, hasTime: Bool = true, for id: UUID) {
        guard let index = workspace.pages.firstIndex(where: { $0.id == id }) else { return }
        let nextHasTime = dueDate == nil ? false : hasTime
        guard workspace.pages[index].dueDate != dueDate || workspace.pages[index].hasDueTime != nextHasTime else {
            return
        }
        workspace.pages[index].dueDate = dueDate
        workspace.pages[index].hasDueTime = nextHasTime
        workspace.pages[index].updatedAt = Date()
        scheduleSave()
        onWorkspaceChange?()
        onDueDatesChange?()
    }

    public func setSortByDueDate(_ enabled: Bool) {
        guard workspace.sortByDueDate != enabled else { return }
        workspace.sortByDueDate = enabled
        scheduleSave()
        onWorkspaceChange?()
    }

    public func setSidebarVisible(_ visible: Bool) {
        guard workspace.isSidebarVisible != visible else { return }
        workspace.isSidebarVisible = visible
        scheduleSave()
        onWorkspaceChange?()
    }

    // MARK: - Persistence

    private func scheduleSave() {
        pendingTask?.cancel()

        guard workspace != lastSavedWorkspace else {
            onStateChange?(.saved)
            return
        }

        onStateChange?(.saving)
        let delayNanoseconds = UInt64(max(0, debounceInterval) * 1_000_000_000)

        pendingTask = Task { [weak self] in
            if delayNanoseconds > 0 {
                try? await Task.sleep(nanoseconds: delayNanoseconds)
            }
            guard !Task.isCancelled else { return }
            self?.persistIfNeeded()
        }
    }

    public func flush() {
        pendingTask?.cancel()
        pendingTask = nil
        persistIfNeeded()
    }

    private func persistIfNeeded() {
        guard workspace != lastSavedWorkspace else {
            onStateChange?(.saved)
            return
        }

        do {
            try store.save(workspace)
            lastSavedWorkspace = workspace
            onStateChange?(.saved)
        } catch {
            onStateChange?(.failed(error.localizedDescription))
        }
    }
}
