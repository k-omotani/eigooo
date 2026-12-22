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
    var assessment: String
    var explanations: [String]
    var alternatives: [String]
    var changes: [String]

    var isEmpty: Bool {
        assessment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && explanations.isEmpty
            && alternatives.isEmpty
            && changes.isEmpty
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
