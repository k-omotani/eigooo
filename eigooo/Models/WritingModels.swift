import Foundation

enum WritingModeSelection: String, CaseIterable, Identifiable, Sendable {
    case automatic
    case compose
    case proofread

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic: "自動"
        case .compose: "日本語 → 英語"
        case .proofread: "英文添削"
        }
    }
}

enum ResolvedWritingMode: String, Codable, Equatable, Sendable {
    case compose
    case proofread

    var title: String {
        switch self {
        case .compose: "日本語 → 英語"
        case .proofread: "英文添削"
        }
    }
}

enum WritingTone: String, Codable, CaseIterable, Identifiable, Sendable {
    case standard
    case polite
    case casual

    static let byFormality: [WritingTone] = [.casual, .standard, .polite]

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: "標準"
        case .polite: "丁寧"
        case .casual: "カジュアル"
        }
    }

    var promptDescription: String {
        switch self {
        case .standard:
            "natural, clear, friendly-professional workplace chat English; not overly formal"
        case .polite:
            "polite and considerate workplace English, while remaining concise and natural"
        case .casual:
            "relaxed, conversational workplace chat English, while remaining professional"
        }
    }
}

struct WritingRequest: Equatable, Sendable {
    let input: String
    let mode: ResolvedWritingMode
    let tone: WritingTone
}

struct WritingDetails: Equatable, Sendable {
    /// Nil when translating from Japanese, empty when proofreading changed nothing.
    var corrections: [Correction]?
    var alternatives: [AlternativePhrasing] = []
    var words: [WordNote] = []

    var isEmpty: Bool {
        corrections == nil && alternatives.isEmpty && words.isEmpty
    }
}

/// One place where proofreading changed the text. `reason` is empty when none could be given.
struct Correction: Equatable, Sendable {
    let original: String
    let corrected: String
    var reason = ""

    /// Compares two texts word by word. An insertion or deletion includes the next word, so neither side is empty.
    static func between(_ original: String, and corrected: String) -> [Correction] {
        let old = original.split(whereSeparator: \.isWhitespace).map(String.init)
        let new = corrected.split(whereSeparator: \.isWhitespace).map(String.init)
        var removed = Set<Int>()
        var inserted = Set<Int>()
        for change in new.difference(from: old) {
            switch change {
            case .remove(let offset, _, _): removed.insert(offset)
            case .insert(let offset, _, _): inserted.insert(offset)
            }
        }

        var corrections: [Correction] = []
        var i = 0
        var j = 0
        while i < old.count || j < new.count {
            guard removed.contains(i) || inserted.contains(j) else {
                i += 1
                j += 1
                continue
            }
            var before: [String] = []
            var after: [String] = []
            while removed.contains(i) || inserted.contains(j) {
                if removed.contains(i) {
                    before.append(old[i])
                    i += 1
                } else {
                    after.append(new[j])
                    j += 1
                }
            }
            if before.isEmpty || after.isEmpty {
                if i < old.count, j < new.count {
                    before.append(old[i])
                    after.append(new[j])
                    i += 1
                    j += 1
                } else if i > before.count, j > after.count {
                    before.insert(old[i - before.count - 1], at: 0)
                    after.insert(new[j - after.count - 1], at: 0)
                }
            }
            corrections.append(Correction(
                original: before.joined(separator: " "), corrected: after.joined(separator: " ")
            ))
        }
        return corrections
    }
}

struct AlternativePhrasing: Equatable, Sendable {
    let tone: WritingTone
    let text: String
}

/// The meaning of one word or set phrase, both parts in Japanese. `note` may be empty.
struct WordNote: Equatable, Sendable {
    let term: String
    let meaning: String
    let note: String

    /// Orders notes by where they occur in `text` and drops the ones a reader could not use:
    /// terms that are not in the text, repeats, and meanings that are not in Japanese.
    static func cleaned(_ notes: [WordNote], for text: String) -> [WordNote] {
        let textWords = Vocabulary.tokens(in: text)
        var seen = Set<String>()
        let located: [(position: Int, note: WordNote)] = notes.compactMap { note in
            let term = note.term.trimmingCharacters(in: .whitespacesAndNewlines)
            let meaning = note.meaning.trimmingCharacters(in: .whitespacesAndNewlines)
            // The model can run past the end of its last note and repeat the whole list inside it.
            let detail = (note.note.split(whereSeparator: { $0.isNewline || "}]".contains($0) }).first ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)

            // Phrasal verbs can be split in the text ("rolled it back"), so each word is looked up on its own.
            let termWords = Vocabulary.tokens(in: term)
            let positions = termWords.map { textWords.firstIndex(of: $0) }
            guard let position = positions.first ?? nil,
                  !positions.contains(nil),
                  term.contains(where: \.isLetter),
                  LanguageDetector.containsJapanese(meaning),
                  seen.insert(termWords.joined(separator: " ")).inserted
            else {
                return nil
            }
            return (position, WordNote(
                term: term,
                meaning: meaning,
                note: LanguageDetector.containsJapanese(detail) ? detail : ""
            ))
        }
        return located.sorted { $0.position < $1.position }.map(\.note)
    }
}

enum Vocabulary {
    static let maximumTerms = 18

    private static let functionWords: Set<String> = [
        "a", "an", "the", "this", "that", "these", "those", "there", "here",
        "i", "me", "my", "you", "your", "he", "him", "his", "she", "her", "it", "its",
        "we", "us", "our", "they", "them", "their", "who", "what", "which",
        "am", "is", "are", "was", "were", "be", "been", "being",
        "do", "does", "did", "have", "has", "had", "to", "of", "for", "at", "in", "with", "and", "or", "but", "so", "as", "if", "when", "not",
        "will", "can", "could", "would", "should", "may", "might"
    ]

    /// Combines the phrases that really occur in the text with its remaining words, so that
    /// "push it back" is explained as one phrase and not as "push" and "back".
    static func terms(in text: String, phrases: [String]) -> [String] {
        let textWords = Set(tokens(in: text))
        let found = phrases.filter { phrase in
            let parts = tokens(in: phrase)
            return parts.count > 1 && textWords.isSuperset(of: parts)
        }
        let covered = Set(found.flatMap { tokens(in: $0) })
        let terms = found + words(in: text).filter { !covered.contains($0.lowercased()) }
        return Array(terms.prefix(maximumTerms))
    }

    static func tokens(in text: String) -> [String] {
        split(text).map { $0.lowercased() }
    }

    private static func split(_ text: String) -> [String] {
        text.split { !$0.isLetter && !$0.isNumber && !"'’-#".contains($0) }
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "'’-")) }
            .filter { !$0.isEmpty }
    }

    /// The distinct words worth explaining in an English text, in order of appearance.
    static func words(in text: String) -> [String] {
        var seen = Set<String>()
        return split(text)
            .filter { word in
                let key = word.lowercased()
                let base = key.split { "'’".contains($0) }.first.map(String.init) ?? key
                return !key.contains(where: \.isNumber)
                    && key.contains(where: \.isLetter)
                    && !functionWords.contains(base)
                    && !key.hasSuffix("n't") && !key.hasSuffix("n’t")
                    && seen.insert(key).inserted
            }
    }
}

enum EngineAvailability: Equatable, Sendable {
    case available
    case unavailable(String)
}

enum WritingEngineError: LocalizedError, Equatable, Sendable {
    case unavailable(String)
    case inputTooLong(limit: Int)
    case contextWindowExceeded
    case unsupportedLanguage
    case guardrailViolation
    case refusal
    case rateLimited
    case concurrentRequest
    case decodingFailure
    case generationFailed

    var errorDescription: String? {
        switch self {
        case .unavailable(let message):
            message
        case .inputTooLong(let limit):
            "入力が長すぎます。\(limit)文字以内に分けてください。"
        case .contextWindowExceeded:
            "文章が長すぎて処理できませんでした。短く分けて試してください。"
        case .unsupportedLanguage:
            "この言語またはロケールは、現在のモデルでは処理できませんでした。"
        case .guardrailViolation:
            "安全フィルターにより処理できませんでした。表現を変えて試してください。"
        case .refusal:
            "モデルがこの入力の処理を断りました。表現を変えて試してください。"
        case .rateLimited:
            "短時間にリクエストが集中しました。少し待ってから試してください。"
        case .concurrentRequest:
            "別の生成が進行中です。完了してから試してください。"
        case .decodingFailure:
            "解説を読み取れませんでした。もう一度開いてみてください。"
        case .generationFailed:
            "生成に失敗しました。もう一度試してください。"
        }
    }
}

enum InputValidator {
    static let maximumCharacters = 1_200

    static func normalized(_ input: String) -> String {
        input.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func validate(_ input: String) throws -> String {
        let normalized = normalized(input)
        guard normalized.count <= maximumCharacters else {
            throw WritingEngineError.inputTooLong(limit: maximumCharacters)
        }
        return normalized
    }
}

enum LanguageDetector {
    static func resolve(input: String, selection: WritingModeSelection) -> ResolvedWritingMode {
        switch selection {
        case .compose:
            return .compose
        case .proofread:
            return .proofread
        case .automatic:
            return detectedMode(for: input)
        }
    }

    static func containsJapanese(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x3040...0x30FF).contains($0.value) || (0x4E00...0x9FFF).contains($0.value) }
    }

    static func detectedMode(for input: String) -> ResolvedWritingMode {
        var japaneseCount = 0
        var latinCount = 0

        for scalar in input.unicodeScalars {
            switch scalar.value {
            case 0x3040...0x30FF, // Hiragana and Katakana
                 0x31F0...0x31FF, // Katakana phonetic extensions
                 0xFF66...0xFF9D: // Halfwidth Katakana
                japaneseCount += 2
            case 0x4E00...0x9FFF: // CJK unified ideographs
                japaneseCount += 1
            case 0x0041...0x005A, 0x0061...0x007A:
                latinCount += 1
            default:
                break
            }
        }

        if japaneseCount == 0 {
            return .proofread
        }

        // Japanese work messages often contain product names, URLs, and code.
        // Treat the input as Japanese unless Latin text clearly dominates.
        return latinCount > japaneseCount * 4 ? .proofread : .compose
    }
}
