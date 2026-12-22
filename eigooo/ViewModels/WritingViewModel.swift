import Combine
import Foundation

@MainActor
final class WritingViewModel: ObservableObject {
    @Published var input = ""
    @Published var modeSelection: WritingModeSelection = .automatic
    @Published var tone: WritingTone = .standard

    @Published private(set) var availability: EngineAvailability = .available
    @Published private(set) var result = ""
    @Published private(set) var resultMode: ResolvedWritingMode?
    @Published private(set) var isGenerating = false
    @Published private(set) var details: WritingDetails?
    @Published private(set) var isLoadingDetails = false
    @Published private(set) var detailsErrorMessage: String?
    @Published private(set) var errorMessage: String?
    @Published private(set) var didCopy = false

    private let engine: any WritingEngine
    private var generationTask: Task<Void, Never>?
    private var detailsTask: Task<Void, Never>?
    private var copyFeedbackTask: Task<Void, Never>?
    private var activeRequest: WritingRequest?
    private var activeRequestID: UUID?

    init(engine: any WritingEngine = FoundationModelsEngine()) {
        self.engine = engine
        refreshAvailability()
    }

    var characterCount: Int {
        InputValidator.normalized(input).count
    }

    var isInputTooLong: Bool {
        characterCount > InputValidator.maximumCharacters
    }

    var canGenerate: Bool {
        !InputValidator.normalized(input).isEmpty && !isInputTooLong
    }

    var previewMode: ResolvedWritingMode {
        LanguageDetector.resolve(input: input, selection: modeSelection)
    }

    /// Names what the primary action will do, following the detected mode once there is input.
    var actionTitle: String {
        guard !InputValidator.normalized(input).isEmpty else { return "変換する" }
        switch previewMode {
        case .compose: return "英語にする"
        case .proofread: return "添削する"
        }
    }

    var hasResult: Bool {
        !result.isEmpty
    }

    func refreshAvailability() {
        availability = engine.availability()
    }

    func inputChanged() {
        invalidateStaleWork()
        if errorMessage == "文章を入力してください。" {
            errorMessage = nil
        }
    }

    func settingsChanged() {
        invalidateStaleWork()
    }

    func generate() {
        generationTask?.cancel()
        detailsTask?.cancel()
        detailsTask = nil
        refreshAvailability()

        let normalizedInput: String
        do {
            normalizedInput = try InputValidator.validate(input)
        } catch {
            result = ""
            resultMode = nil
            details = nil
            errorMessage = error.localizedDescription
            isGenerating = false
            return
        }

        guard !normalizedInput.isEmpty else {
            errorMessage = "文章を入力してください。"
            return
        }

        if case .unavailable(let message) = availability {
            errorMessage = message
            return
        }

        let request = WritingRequest(
            input: normalizedInput,
            mode: LanguageDetector.resolve(input: normalizedInput, selection: modeSelection),
            tone: tone
        )
        let requestID = UUID()
        activeRequest = request
        activeRequestID = requestID
        result = ""
        resultMode = request.mode
        details = nil
        detailsErrorMessage = nil
        errorMessage = nil
        didCopy = false
        isGenerating = true
        isLoadingDetails = false

        generationTask = Task { [weak self] in
            guard let self else { return }

            do {
                for try await partial in engine.streamResult(for: request) {
                    try Task.checkCancellation()
                    guard activeRequestID == requestID else { return }
                    result = partial
                }

                guard activeRequestID == requestID else { return }
                if result.isEmpty {
                    errorMessage = WritingEngineError.generationFailed.localizedDescription
                }
            } catch is CancellationError {
                // A newer request, clear action, or edit owns the state now.
            } catch {
                guard activeRequestID == requestID else { return }
                errorMessage = error.localizedDescription
            }

            if activeRequestID == requestID {
                isGenerating = false
                generationTask = nil
            }
        }
    }

    func loadDetailsIfNeeded() {
        guard details == nil,
              !isLoadingDetails,
              !isGenerating,
              hasResult,
              let request = activeRequest,
              let requestID = activeRequestID
        else {
            return
        }

        let completedResult = result
        isLoadingDetails = true
        detailsErrorMessage = nil

        detailsTask = Task { [weak self] in
            guard let self else { return }

            do {
                let loadedDetails = try await engine.details(for: request, result: completedResult)
                guard activeRequestID == requestID, result == completedResult else { return }
                details = loadedDetails
            } catch is CancellationError {
                // Editing or regenerating invalidated these details.
            } catch {
                guard activeRequestID == requestID else { return }
                detailsErrorMessage = error.localizedDescription
            }

            if activeRequestID == requestID {
                isLoadingDetails = false
                detailsTask = nil
            }
        }
    }

    func clear() {
        generationTask?.cancel()
        detailsTask?.cancel()
        copyFeedbackTask?.cancel()
        generationTask = nil
        detailsTask = nil
        copyFeedbackTask = nil
        activeRequest = nil
        activeRequestID = nil
        input = ""
        result = ""
        resultMode = nil
        details = nil
        isGenerating = false
        isLoadingDetails = false
        detailsErrorMessage = nil
        errorMessage = nil
        didCopy = false
    }

    func markCopied() {
        didCopy = true
        copyFeedbackTask?.cancel()
        copyFeedbackTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled else { return }
            self?.didCopy = false
        }
    }

    private func invalidateStaleWork() {
        guard let activeRequest else {
            if isGenerating {
                generationTask?.cancel()
                isGenerating = false
            }
            return
        }

        let currentInput = InputValidator.normalized(input)
        let currentMode = LanguageDetector.resolve(input: currentInput, selection: modeSelection)
        guard currentInput != activeRequest.input
                || currentMode != activeRequest.mode
                || tone != activeRequest.tone
        else {
            return
        }

        generationTask?.cancel()
        detailsTask?.cancel()
        generationTask = nil
        detailsTask = nil
        self.activeRequest = nil
        activeRequestID = nil
        result = ""
        resultMode = nil
        details = nil
        isGenerating = false
        isLoadingDetails = false
        detailsErrorMessage = nil
        errorMessage = nil
        didCopy = false
    }
}
