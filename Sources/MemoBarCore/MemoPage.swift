import Foundation

public struct MemoPage: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var parentID: UUID?
    public var title: String
    public var body: String
    public var dueDate: Date?
    /// Indicates whether `dueDate` includes an explicit time component.
    /// Legacy date-only entries decode with `hasDueTime == false` and are treated as end-of-day (23:59:59).
    public var hasDueTime: Bool
    public var order: Int
    public var createdAt: Date
    public var updatedAt: Date

    private enum CodingKeys: String, CodingKey {
        case id
        case parentID
        case title
        case body
        case dueDate
        case hasDueTime
        case order
        case createdAt
        case updatedAt
    }

    public init(
        id: UUID = UUID(),
        parentID: UUID? = nil,
        title: String = "메모",
        body: String = "",
        dueDate: Date? = nil,
        hasDueTime: Bool = true,
        order: Int = 0,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.parentID = parentID
        self.title = title
        self.body = body
        self.dueDate = dueDate
        self.hasDueTime = dueDate == nil ? false : hasDueTime
        self.order = order
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        parentID = try container.decodeIfPresent(UUID.self, forKey: .parentID)
        title = try container.decode(String.self, forKey: .title)
        body = try container.decode(String.self, forKey: .body)
        dueDate = try container.decodeIfPresent(Date.self, forKey: .dueDate)
        // Legacy workspace.json files did not store `hasDueTime`; treat them as date-only.
        hasDueTime = try container.decodeIfPresent(Bool.self, forKey: .hasDueTime) ?? false
        order = try container.decode(Int.self, forKey: .order)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
    }

    public var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "제목 없음" : trimmed
    }

    /// Returns the effective deadline timestamp.
    /// Date-only legacy items (`hasDueTime == false`) resolve to 23:59:59 of that calendar day.
    public func effectiveDueDate(calendar: Calendar = .current) -> Date? {
        guard let dueDate else { return nil }
        if hasDueTime {
            return dueDate
        }
        return calendar.date(bySettingHour: 23, minute: 59, second: 59, of: dueDate) ?? dueDate
    }
}

public enum DueDateUrgency {
    public static let defaultThreshold: TimeInterval = 3600 // 1 hour

    public enum Status: Equatable, Sendable {
        case none
        case normal
        case imminent
        case overdue
    }

    public static func status(
        for page: MemoPage,
        now: Date = Date(),
        threshold: TimeInterval = defaultThreshold,
        calendar: Calendar = .current
    ) -> Status {
        guard let deadline = page.effectiveDueDate(calendar: calendar) else {
            return .none
        }
        if deadline < now {
            return .overdue
        }
        if deadline <= now.addingTimeInterval(threshold) {
            return .imminent
        }
        return .normal
    }

    public static func hasUrgentOrOverduePage(
        in pages: [MemoPage],
        now: Date = Date(),
        threshold: TimeInterval = defaultThreshold,
        calendar: Calendar = .current
    ) -> Bool {
        pages.contains { page in
            let s = status(for: page, now: now, threshold: threshold, calendar: calendar)
            return s == .imminent || s == .overdue
        }
    }
}

public struct MemoWorkspace: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var pages: [MemoPage]
    public var selectedPageID: UUID?
    public var sortByDueDate: Bool
    public var isSidebarVisible: Bool

    public init(
        schemaVersion: Int = 1,
        pages: [MemoPage],
        selectedPageID: UUID? = nil,
        sortByDueDate: Bool = false,
        isSidebarVisible: Bool = true
    ) {
        self.schemaVersion = schemaVersion
        self.pages = pages
        self.selectedPageID = selectedPageID ?? pages.first?.id
        self.sortByDueDate = sortByDueDate
        self.isSidebarVisible = isSidebarVisible
    }

    public static func defaultWorkspace(initialBody: String = "", initialTitle: String = "메모") -> MemoWorkspace {
        let firstPage = MemoPage(
            parentID: nil,
            title: initialTitle,
            body: initialBody,
            order: 0
        )
        return MemoWorkspace(
            pages: [firstPage],
            selectedPageID: firstPage.id,
            sortByDueDate: false,
            isSidebarVisible: true
        )
    }
}
