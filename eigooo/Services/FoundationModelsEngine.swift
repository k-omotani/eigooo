import Foundation
import FoundationModels

struct FoundationModelsEngine: WritingEngine {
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

    func details(for request: WritingRequest, result: String) async throws -> WritingDetails {
        try ensureAvailable()

        let session = LanguageModelSession(
            model: model,
            instructions: PromptBuilder.detailsInstructions(for: request)
        )
        let options = GenerationOptions(
            sampling: .greedy,
            temperature: 0.1,
            maximumResponseTokens: 700
        )

        do {
            let response = try await session.respond(
                to: PromptBuilder.detailsPrompt(for: request, result: result),
                generating: GeneratedWritingDetails.self,
                options: options
            )
            return response.content.cleaned(excludingAlternative: result)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw mapError(error)
        }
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

@Generable(description: "Concise Japanese explanation details for an English writing result")
struct GeneratedWritingDetails {
    @Guide(description: "A one-sentence assessment in Japanese. For proofreading, state whether the original was already natural or needed correction.")
    var assessment: String

    @Guide(description: "Short explanations in Japanese about useful English word choices or nuance.", .maximumCount(3))
    var explanations: [String]

    @Guide(description: "Complete alternative English phrasings suitable for workplace chat.", .maximumCount(2))
    var alternatives: [String]

    @Guide(description: "Important proofreading changes and reasons, written in Japanese. Empty for translation unless a change is essential to explain.", .maximumCount(5))
    var changes: [String]

    func cleaned(excludingAlternative result: String) -> WritingDetails {
        WritingDetails(
            assessment: assessment.trimmingCharacters(in: .whitespacesAndNewlines),
            explanations: cleanedList(explanations),
            alternatives: cleanedList(alternatives).filter { $0 != result },
            changes: cleanedList(changes)
        )
    }

    private func cleanedList(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.compactMap { value in
            let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty, seen.insert(cleaned).inserted else {
                return nil
            }
            return cleaned
        }
    }
}
