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

/// Keeps the most recent results on this device only, newest first.
struct HistoryStore {
    static let maximumEntries = 10
    private static let key = "history"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> [HistoryEntry] {
        guard let data = defaults.data(forKey: Self.key) else { return [] }
        return (try? JSONDecoder().decode([HistoryEntry].self, from: data)) ?? []
    }

    /// Adds an entry, replacing an earlier result for the same input, mode, and tone.
    @discardableResult
    func add(_ entry: HistoryEntry) -> [HistoryEntry] {
        let others = load().filter { !$0.isSameRequest(as: entry) }
        let entries = Array(([entry] + others).prefix(Self.maximumEntries))
        if let data = try? JSONEncoder().encode(entries) {
            defaults.set(data, forKey: Self.key)
        }
        return entries
    }

    func clear() {
        defaults.removeObject(forKey: Self.key)
    }
}
