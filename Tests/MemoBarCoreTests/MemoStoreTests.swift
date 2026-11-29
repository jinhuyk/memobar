import Foundation
import Testing
@testable import MemoBarCore

struct MemoStoreTests {
    private func makeTempDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("MemoBarTests-\(UUID().uuidString)", isDirectory: true)
    }

    private func cleanup(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
    }

    @Test
    func loadReturnsEmptyStringWhenFileDoesNotExist() throws {
        let dir = makeTempDirectory()
        defer { cleanup(dir) }

        let store = FileMemoStore(fileURL: dir.appendingPathComponent("memo.txt"))
        #expect(try store.load() == "")
    }

    @Test
    func saveAndRestoreMultilineKoreanAndEmojiText() throws {
        let dir = makeTempDirectory()
        defer { cleanup(dir) }

        let fileURL = dir
            .appendingPathComponent("Nested", isDirectory: true)
            .appendingPathComponent("memo.txt")
        let store = FileMemoStore(fileURL: fileURL)
        let sample = "오늘 할 일\n- MemoBar 테스트 ✅\n- 저녁 장보기 🍎"

        try store.save(sample)
        #expect(FileManager.default.fileExists(atPath: fileURL.path))

        let restoredStore = FileMemoStore(fileURL: fileURL)
        #expect(try restoredStore.load() == sample)
    }

    @Test
    func saveOverwritesPreviousContent() throws {
        let dir = makeTempDirectory()
        defer { cleanup(dir) }

        let store = FileMemoStore(fileURL: dir.appendingPathComponent("memo.txt"))
        try store.save("첫 번째 메모")
        try store.save("수정된 메모")

        #expect(try store.load() == "수정된 메모")
    }

    @Test
    @MainActor
    func autoSaverDebouncesAndPersists() async throws {
        let dir = makeTempDirectory()
        defer { cleanup(dir) }

        let store = FileMemoStore(fileURL: dir.appendingPathComponent("memo.txt"))
        let saver = MemoAutoSaver(store: store, debounceInterval: 0.08)

        var states: [MemoAutoSaver.SaveState] = []
        saver.onStateChange = { states.append($0) }

        saver.updateText("초안")
        saver.updateText("최종 메모")

        #expect(states.last == .saving)

        try await Task.sleep(nanoseconds: 200_000_000)

        #expect(states.last == .saved)
        #expect(try store.load() == "최종 메모")
    }

    @Test
    @MainActor
    func autoSaverFlushPersistsImmediatelyAndRestoresOnNewInstance() throws {
        let dir = makeTempDirectory()
        defer { cleanup(dir) }

        let store = FileMemoStore(fileURL: dir.appendingPathComponent("memo.txt"))
        let saver = MemoAutoSaver(store: store, debounceInterval: 5.0)

        saver.updateText("종료 직전 메모")
        saver.flush()

        #expect(try store.load() == "종료 직전 메모")

        let relaunchedSaver = MemoAutoSaver(store: store)
        #expect(relaunchedSaver.text == "종료 직전 메모")
    }
}
