import Foundation

struct HistoryEntry: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    let input: String
    let mode: ResolvedWritingMode
    let tone: WritingTone
    let result: String

    func isSameRequest(as other: HistoryEntry) -> Bool {
        input == other.input && mode == other.mode && tone == other.tone
    }
}

/// Keeps the most recent results on this device only, newest first. The file is excluded from backups.
struct HistoryStore {
    static let maximumEntries = 10

    let fileURL: URL

    init(fileURL: URL = .applicationSupportDirectory.appending(path: "eigooo/history.json")) {
        self.fileURL = fileURL
    }

    func load() -> [HistoryEntry] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        return (try? JSONDecoder().decode([HistoryEntry].self, from: data)) ?? []
    }

    /// Adds an entry, replacing an earlier result for the same input, mode, and tone.
    @discardableResult
    func add(_ entry: HistoryEntry) -> [HistoryEntry] {
        let others = load().filter { !$0.isSameRequest(as: entry) }
        let entries = Array(([entry] + others).prefix(Self.maximumEntries))
        try? save(entries)
        return entries
    }

    func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }

    private func save(_ entries: [HistoryEntry]) throws {
        // Excluding the directory covers the file even though atomic writes replace it.
        var directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)

        #if os(iOS)
        let options: Data.WritingOptions = [.atomic, .completeFileProtection]
        #else
        let options: Data.WritingOptions = .atomic
        #endif
        try JSONEncoder().encode(entries).write(to: fileURL, options: options)
    }
}
