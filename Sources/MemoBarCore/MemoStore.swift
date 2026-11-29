import Foundation

public protocol MemoStoring: Sendable {
    var fileURL: URL { get }
    func load() throws -> String
    func save(_ text: String) throws
}

public struct FileMemoStore: MemoStoring {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public static func defaultStore(
        fileManager: FileManager = .default,
        appDirectoryName: String = "MemoBar",
        fileName: String = "memo.txt"
    ) -> FileMemoStore {
        let baseURL = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.homeDirectoryForCurrentUser
                .appendingPathComponent("Library", isDirectory: true)
                .appendingPathComponent("Application Support", isDirectory: true)

        let directoryURL = baseURL.appendingPathComponent(appDirectoryName, isDirectory: true)
        let fileURL = directoryURL.appendingPathComponent(fileName, isDirectory: false)
        return FileMemoStore(fileURL: fileURL)
    }

    public func load() throws -> String {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return ""
        }
        return try String(contentsOf: fileURL, encoding: .utf8)
    }

    public func save(_ text: String) throws {
        let directoryURL = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: directoryURL,
            withIntermediateDirectories: true
        )
        try text.write(to: fileURL, atomically: true, encoding: .utf8)
    }
}
