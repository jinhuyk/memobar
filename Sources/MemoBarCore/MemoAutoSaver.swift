import Foundation

@MainActor
public final class MemoAutoSaver {
    public enum SaveState: Equatable, Sendable {
        case saved
        case saving
        case failed(String)
    }

    private let store: any MemoStoring
    private let debounceInterval: TimeInterval
    private var pendingTask: Task<Void, Never>?
    private var lastSavedText: String
    private var currentText: String

    public var onStateChange: ((SaveState) -> Void)?

    public init(
        store: any MemoStoring,
        debounceInterval: TimeInterval = 0.4
    ) {
        self.store = store
        self.debounceInterval = debounceInterval
        let initialText = (try? store.load()) ?? ""
        self.lastSavedText = initialText
        self.currentText = initialText
    }

    public var text: String {
        currentText
    }

    public var fileURL: URL {
        store.fileURL
    }

    public func updateText(_ newText: String) {
        currentText = newText
        pendingTask?.cancel()

        guard newText != lastSavedText else {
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
        guard currentText != lastSavedText else {
            onStateChange?(.saved)
            return
        }

        do {
            try store.save(currentText)
            lastSavedText = currentText
            onStateChange?(.saved)
        } catch {
            onStateChange?(.failed(error.localizedDescription))
        }
    }
}
