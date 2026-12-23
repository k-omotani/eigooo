import Foundation
import FoundationModels

struct FoundationModelsEngine: WritingEngine {
    private static let wordsPerRequest = 6
    private static let maximumReasons = 6

    private let model: SystemLanguageModel

    init() {
        model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
    }

    func availability() -> EngineAvailability {
        switch model.availability {
        case .available:
            let japanese = Locale(identifier: "ja_JP")
            let english = Locale(identifier: "en_US")
            guard model.supportsLocale(japanese) || model.supportsLocale(english) else {
                return .unavailable("現在の言語設定では、オンデバイスモデルを利用できません。Apple Intelligenceの言語設定を確認してください。")
            }
            return .available
        case .unavailable(.deviceNotEligible):
            return .unavailable("この端末はApple Intelligenceに対応していないため、オンデバイスモデルを利用できません。")
        case .unavailable(.appleIntelligenceNotEnabled):
            return .unavailable("Apple Intelligenceがオフになっています。設定でオンにしてから試してください。")
        case .unavailable(.modelNotReady):
            return .unavailable("オンデバイスモデルを準備中です。ダウンロードが終わってから試してください。")
        @unknown default:
            return .unavailable("オンデバイスモデルを現在利用できません。しばらくしてから試してください。")
        }
    }

    func streamResult(for request: WritingRequest) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try ensureAvailable()

                    let session = LanguageModelSession(
                        model: model,
                        instructions: PromptBuilder.instructions(for: request)
                    )
                    let options = GenerationOptions(
                        temperature: request.mode == .compose ? 0.35 : 0.15,
                        maximumResponseTokens: maximumResultTokens(for: request.input)
                    )
                    let stream = session.streamResponse(
                        to: PromptBuilder.prompt(for: request),
                        options: options
                    )

                    var latest = ""
                    for try await snapshot in stream {
                        try Task.checkCancellation()
                        latest = snapshot.content
                        continuation.yield(cleanedResult(latest))
                    }

                    let final = cleanedResult(latest)
                    guard !final.isEmpty else {
                        throw WritingEngineError.generationFailed
                    }
                    continuation.yield(final)
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish(throwing: CancellationError())
                } catch {
                    continuation.finish(throwing: mapError(error))
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    func japaneseTranslation(of english: String) async throws -> String {
        do {
            try ensureAvailable()
            let session = LanguageModelSession(model: model, instructions: PromptBuilder.translationInstructions)
            let response = try await session.respond(
                to: PromptBuilder.englishPrompt(english),
                options: GenerationOptions(
                    sampling: .greedy,
                    maximumResponseTokens: maximumResultTokens(for: english)
                )
            )
            let translation = cleanedResult(response.content)
            guard LanguageDetector.containsJapanese(translation) else {
                throw WritingEngineError.generationFailed
            }
            return translation
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw mapError(error)
        }
    }

    func streamDetails(
        for request: WritingRequest,
        result: String,
        translation: String?
    ) -> AsyncThrowingStream<WritingDetails, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try ensureAvailable()
                    var details = WritingDetails()

                    if request.mode == .proofread {
                        let corrections = Correction.between(request.input, and: result)
                        details.corrections = corrections
                        continuation.yield(details)
                        details.corrections = await addingReasons(
                            to: corrections, original: request.input, corrected: result
                        )
                        try Task.checkCancellation()
                        continuation.yield(details)
                    }

                    let alternatives = try await generate(
                        GeneratedAlternatives.self,
                        instructions: PromptBuilder.alternativesInstructions,
                        prompt: PromptBuilder.englishPrompt(result),
                        maximumTokens: 3 * maximumResultTokens(for: result)
                    )
                    details.alternatives = alternatives.phrasings
                    continuation.yield(details)

                    let japanese: String
                    if request.mode == .compose {
                        japanese = request.input
                    } else if let translation {
                        japanese = translation
                    } else {
                        japanese = try await japaneseTranslation(of: result)
                    }
                    let phrases = try await generate(
                        GeneratedPhrases.self,
                        instructions: PromptBuilder.phrasesInstructions,
                        prompt: PromptBuilder.englishPrompt(result),
                        maximumTokens: 150
                    )
                    let words = Vocabulary.terms(in: result, phrases: phrases.phrases)
                    var notes: [WordNote] = []
                    // Asking for a long list at once makes the model lose the output format.
                    for start in stride(from: 0, to: words.count, by: Self.wordsPerRequest) {
                        let generated = try await generate(
                            GeneratedWordNotes.self,
                            instructions: PromptBuilder.wordNotesInstructions,
                            prompt: PromptBuilder.wordNotesPrompt(
                                english: result,
                                japanese: japanese,
                                words: Array(words[start..<min(start + Self.wordsPerRequest, words.count)])
                            ),
                            maximumTokens: 500
                        )
                        notes += generated.words.map(\.wordNote)
                        details.words = WordNote.cleaned(notes, for: result)
                        continuation.yield(details)
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish(throwing: CancellationError())
                } catch {
                    continuation.finish(throwing: mapError(error))
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    /// Returns the corrections unchanged when reasons cannot be generated, since they are useful without them.
    private func addingReasons(
        to corrections: [Correction],
        original: String,
        corrected: String
    ) async -> [Correction] {
        let explained = corrections.prefix(Self.maximumReasons)
        guard !explained.isEmpty,
              let generated = try? await generate(
                  GeneratedReasons.self,
                  instructions: PromptBuilder.reasonsInstructions,
                  prompt: PromptBuilder.reasonsPrompt(
                      for: Array(explained), original: original, corrected: corrected
                  ),
                  maximumTokens: 500
              ),
              generated.japaneseReasons.count == explained.count
        else {
            return corrections
        }

        var corrections = corrections
        for (index, reason) in generated.japaneseReasons.enumerated()
        where LanguageDetector.containsJapanese(reason) {
            corrections[index].reason = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return corrections
    }

    private func generate<Content: Generable>(
        _ type: Content.Type,
        instructions: String,
        prompt: String,
        maximumTokens: Int
    ) async throws -> Content {
        try await LanguageModelSession(model: model, instructions: instructions).respond(
            to: prompt,
            generating: type,
            options: GenerationOptions(sampling: .greedy, maximumResponseTokens: maximumTokens)
        ).content
    }

    private func ensureAvailable() throws {
        if case .unavailable(let message) = availability() {
            throw WritingEngineError.unavailable(message)
        }
    }

    private func maximumResultTokens(for input: String) -> Int {
        min(900, max(240, input.count + 240))
    }

    private func cleanedResult(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func mapError(_ error: Error) -> Error {
        if let writingError = error as? WritingEngineError {
            return writingError
        }

        guard let generationError = error as? LanguageModelSession.GenerationError else {
            return WritingEngineError.generationFailed
        }

        switch generationError {
        case .exceededContextWindowSize:
            return WritingEngineError.contextWindowExceeded
        case .assetsUnavailable:
            return WritingEngineError.unavailable("オンデバイスモデルのデータを利用できません。Apple Intelligenceの設定とダウンロード状況を確認してください。")
        case .guardrailViolation:
            return WritingEngineError.guardrailViolation
        case .unsupportedGuide:
            return WritingEngineError.decodingFailure
        case .unsupportedLanguageOrLocale:
            return WritingEngineError.unsupportedLanguage
        case .decodingFailure:
            return WritingEngineError.decodingFailure
        case .rateLimited:
            return WritingEngineError.rateLimited
        case .concurrentRequests:
            return WritingEngineError.concurrentRequest
        case .refusal:
            return WritingEngineError.refusal
        @unknown default:
            return WritingEngineError.generationFailed
        }
    }
}

@Generable
struct GeneratedReasons {
    @Guide(description: "番号順に、直した理由。それぞれ日本語の短い一文", .maximumCount(6))
    var japaneseReasons: [String]
}

@Generable
struct GeneratedPhrases {
    @Guide(description: "Phrasal verbs and idioms, in the form used in the text", .maximumCount(6))
    var phrases: [String]
}

@Generable
struct GeneratedWordNotes {
    @Guide(description: "文に出てくる順", .maximumCount(6))
    var words: [GeneratedWordNote]
}

@Generable
struct GeneratedWordNote {
    @Guide(description: "英文からそのまま抜き出した単語または熟語")
    var term: String

    @Guide(description: "この文での意味。日本語の訳語だけを書く")
    var japaneseMeaning: String

    @Guide(description: "使い方やニュアンスの説明。日本語の一文")
    var japaneseNote: String

    var wordNote: WordNote {
        WordNote(term: term, meaning: japaneseMeaning, note: japaneseNote)
    }
}

@Generable
struct GeneratedAlternatives {
    @Guide(description: "To a close teammate: relaxed and short, with contractions")
    var casual: String

    @Guide(description: "To a coworker: friendly, clear, and professional")
    var standard: String

    @Guide(description: "To a client or an executive: courteous and considerate in plain modern English, without contractions")
    var polite: String

    var phrasings: [AlternativePhrasing] {
        [(WritingTone.casual, casual), (.standard, standard), (.polite, polite)].compactMap { tone, text in
            let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : AlternativePhrasing(tone: tone, text: text)
        }
    }
}
