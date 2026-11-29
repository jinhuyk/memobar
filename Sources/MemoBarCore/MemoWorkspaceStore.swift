import Foundation

public protocol MemoWorkspaceStoring: Sendable {
    var workspaceFileURL: URL { get }
    var legacyMemoFileURL: URL { get }
    func loadOrMigrate() throws -> MemoWorkspace
    func save(_ workspace: MemoWorkspace) throws
}

public struct FileMemoWorkspaceStore: MemoWorkspaceStoring {
    public let workspaceFileURL: URL
    public let legacyMemoFileURL: URL

    public init(workspaceFileURL: URL, legacyMemoFileURL: URL) {
        self.workspaceFileURL = workspaceFileURL
        self.legacyMemoFileURL = legacyMemoFileURL
    }

    public static func defaultStore(
        fileManager: FileManager = .default,
        appDirectoryName: String = "MemoBar",
        workspaceFileName: String = "workspace.json",
        legacyFileName: String = "memo.txt"
    ) -> FileMemoWorkspaceStore {
        let baseURL = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.homeDirectoryForCurrentUser
                .appendingPathComponent("Library", isDirectory: true)
                .appendingPathComponent("Application Support", isDirectory: true)

        let directoryURL = baseURL.appendingPathComponent(appDirectoryName, isDirectory: true)
        return FileMemoWorkspaceStore(
            workspaceFileURL: directoryURL.appendingPathComponent(workspaceFileName, isDirectory: false),
            legacyMemoFileURL: directoryURL.appendingPathComponent(legacyFileName, isDirectory: false)
        )
    }

    public func loadOrMigrate() throws -> MemoWorkspace {
        let fileManager = FileManager.default

        if fileManager.fileExists(atPath: workspaceFileURL.path) {
            let data = try Data(contentsOf: workspaceFileURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            var workspace = try decoder.decode(MemoWorkspace.self, from: data)
            if workspace.pages.isEmpty {
                let fallback = MemoPage(title: "메모", body: "", order: 0)
                workspace.pages = [fallback]
                workspace.selectedPageID = fallback.id
            } else if let selectedID = workspace.selectedPageID,
                      !workspace.pages.contains(where: { $0.id == selectedID }) {
                workspace.selectedPageID = workspace.pages.first?.id
            } else if workspace.selectedPageID == nil {
                workspace.selectedPageID = workspace.pages.first?.id
            }
            return workspace
        }

        if fileManager.fileExists(atPath: legacyMemoFileURL.path) {
            let legacyText = try String(contentsOf: legacyMemoFileURL, encoding: .utf8)
            let migrated = MemoWorkspace.defaultWorkspace(initialBody: legacyText, initialTitle: "메모")
            try save(migrated)
            return migrated
        }

        return MemoWorkspace.defaultWorkspace()
    }

    public func save(_ workspace: MemoWorkspace) throws {
        let directoryURL = workspaceFileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: directoryURL,
            withIntermediateDirectories: true
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(workspace)
        try data.write(to: workspaceFileURL, options: .atomic)
    }
}
