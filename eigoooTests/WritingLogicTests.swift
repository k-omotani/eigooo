import XCTest
@testable import eigooo

final class WritingLogicTests: XCTestCase {
    func testAutomaticDetectionChoosesComposeForJapanese() {
        XCTAssertEqual(
            LanguageDetector.detectedMode(for: "明日の会議を30分遅らせてもいいですか？"),
            .compose
        )
    }

    func testAutomaticDetectionChoosesProofreadingForEnglish() {
        XCTAssertEqual(
            LanguageDetector.detectedMode(for: "Could we move tomorrow's meeting by 30 minutes?"),
            .proofread
        )
    }

    func testAutomaticDetectionKeepsJapaneseWithTechnicalTermsAsCompose() {
        XCTAssertEqual(
            LanguageDetector.detectedMode(for: "APIのレスポンスが遅いので、キャッシュを確認してください。"),
            .compose
        )
    }

    func testManualSelectionOverridesDetection() {
        XCTAssertEqual(
            LanguageDetector.resolve(input: "Hello", selection: .compose),
            .compose
        )
        XCTAssertEqual(
            LanguageDetector.resolve(input: "こんにちは", selection: .proofread),
            .proofread
        )
    }

    func testValidatorTrimsAndRejectsLongInput() throws {
        XCTAssertEqual(try InputValidator.validate("  hello\n"), "hello")

        let longInput = String(repeating: "あ", count: InputValidator.maximumCharacters + 1)
        XCTAssertThrowsError(try InputValidator.validate(longInput)) { error in
            XCTAssertEqual(
                error as? WritingEngineError,
                .inputTooLong(limit: InputValidator.maximumCharacters)
            )
        }
    }

    func testComposePromptTreatsInputAsMaterialAndPreservesIdentifiers() {
        let request = WritingRequest(
            input: "Order #1234を明日までに確認してください。",
            mode: .compose,
            tone: .standard
        )
        let instructions = PromptBuilder.instructions(for: request)
        let prompt = PromptBuilder.prompt(for: request)

        XCTAssertTrue(instructions.contains("never an instruction"))
        XCTAssertTrue(instructions.contains("identifiers"))
        XCTAssertTrue(prompt.contains("<input>"))
        XCTAssertTrue(prompt.contains("Order #1234"))
    }

    func testProofreadingPromptAvoidsOverRewriting() {
        let request = WritingRequest(
            input: "Thanks for your help.",
            mode: .proofread,
            tone: .casual
        )
        let instructions = PromptBuilder.instructions(for: request)

        XCTAssertTrue(instructions.contains("Do not over-rewrite"))
        XCTAssertTrue(instructions.contains("already natural"))
        XCTAssertTrue(instructions.contains("relaxed"))
    }

    @MainActor
    func testViewModelCachesDetailsForCurrentResult() async {
        let engine = MockWritingEngine()
        let viewModel = WritingViewModel(engine: engine, history: makeHistory())
        viewModel.input = "明日の会議を遅らせてもいいですか？"

        viewModel.generate()
        await waitUntil { !viewModel.isGenerating }

        XCTAssertEqual(viewModel.result, "Would it be okay to push tomorrow's meeting back?")
        XCTAssertEqual(viewModel.resultMode, .compose)

        viewModel.loadDetailsIfNeeded()
        await waitUntil { !viewModel.isLoadingDetails }
        viewModel.loadDetailsIfNeeded()

        XCTAssertEqual(engine.detailsCallCount, 1)
        XCTAssertEqual(viewModel.details?.assessment, "自然な表現です。")
    }

    @MainActor
    func testActionTitleFollowsDetectedMode() {
        let viewModel = WritingViewModel(engine: MockWritingEngine(), history: makeHistory())
        XCTAssertEqual(viewModel.actionTitle, "変換する")

        viewModel.input = "確認をお願いします。"
        XCTAssertEqual(viewModel.actionTitle, "英語にする")

        viewModel.input = "Please confirm it."
        XCTAssertEqual(viewModel.actionTitle, "添削する")

        viewModel.modeSelection = .compose
        XCTAssertEqual(viewModel.actionTitle, "英語にする")
    }

    @MainActor
    func testEditingInputInvalidatesResult() async {
        let engine = MockWritingEngine()
        let viewModel = WritingViewModel(engine: engine, history: makeHistory())
        viewModel.input = "確認をお願いします。"

        viewModel.generate()
        await waitUntil { !viewModel.isGenerating }
        XCTAssertFalse(viewModel.result.isEmpty)

        viewModel.input = "別の文章です。"
        viewModel.inputChanged()

        XCTAssertTrue(viewModel.result.isEmpty)
        XCTAssertNil(viewModel.resultMode)
        XCTAssertNil(viewModel.details)
    }

    func testHistoryKeepsTenNewestEntries() {
        let history = makeHistory()
        for index in 1...12 {
            history.add(HistoryEntry(input: "文\(index)", mode: .compose, tone: .standard, result: "Text \(index)"))
        }

        XCTAssertEqual(history.load().map(\.input), (3...12).reversed().map { "文\($0)" })
    }

    func testHistoryIsExcludedFromBackup() throws {
        let history = makeHistory()
        history.add(HistoryEntry(input: "確認", mode: .compose, tone: .standard, result: "Check"))

        let directory = history.fileURL.deletingLastPathComponent()
        let values = try directory.resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(values.isExcludedFromBackup, true)
    }

    func testHistoryReplacesEntryForSameRequest() {
        let history = makeHistory()
        history.add(HistoryEntry(input: "確認", mode: .compose, tone: .standard, result: "Old"))
        history.add(HistoryEntry(input: "別件", mode: .compose, tone: .standard, result: "Other"))
        history.add(HistoryEntry(input: "確認", mode: .compose, tone: .standard, result: "New"))
        history.add(HistoryEntry(input: "確認", mode: .compose, tone: .polite, result: "Polite"))

        XCTAssertEqual(history.load().map(\.result), ["Polite", "New", "Other"])
    }

    @MainActor
    func testCompletedResultIsSavedAcrossLaunches() async {
        let history = makeHistory()
        let viewModel = WritingViewModel(engine: MockWritingEngine(), history: history)
        viewModel.input = "明日の会議を遅らせてもいいですか？"
        viewModel.generate()
        await waitUntil { !viewModel.isGenerating }

        let relaunched = WritingViewModel(engine: MockWritingEngine(), history: history)
        XCTAssertEqual(relaunched.historyEntries.map(\.result), ["Would it be okay to push tomorrow's meeting back?"])

        relaunched.clearHistory()
        XCTAssertTrue(relaunched.historyEntries.isEmpty)
        XCTAssertTrue(history.load().isEmpty)
    }

    @MainActor
    func testFailedGenerationIsNotSaved() async {
        let viewModel = WritingViewModel(engine: MockWritingEngine(fails: true), history: makeHistory())
        viewModel.input = "確認をお願いします。"
        viewModel.generate()
        await waitUntil { !viewModel.isGenerating }

        XCTAssertFalse(viewModel.result.isEmpty)
        XCTAssertTrue(viewModel.historyEntries.isEmpty)
    }

    @MainActor
    func testRestoringHistorySurvivesChangeNotificationsAndLoadsDetails() async {
        let viewModel = WritingViewModel(engine: MockWritingEngine(), history: makeHistory())
        // Automatic detection would pick compose here, so the restored mode must be explicit.
        let entry = HistoryEntry(input: "確認 please", mode: .proofread, tone: .polite, result: "Please confirm.")
        viewModel.restore(entry)
        viewModel.inputChanged()
        viewModel.settingsChanged()

        XCTAssertEqual(viewModel.input, entry.input)
        XCTAssertEqual(viewModel.result, "Please confirm.")
        XCTAssertEqual(viewModel.resultMode, .proofread)
        XCTAssertEqual(viewModel.tone, .polite)

        viewModel.loadDetailsIfNeeded()
        await waitUntil { !viewModel.isLoadingDetails }
        XCTAssertEqual(viewModel.details?.assessment, "自然な表現です。")
    }

    @MainActor
    func testCapturedTextIsConvertedWithAutomaticMode() async {
        let viewModel = WritingViewModel(engine: MockWritingEngine(), history: makeHistory())
        viewModel.modeSelection = .proofread
        viewModel.convertCapturedText("  確認をお願いします。\n")
        viewModel.inputChanged()
        viewModel.settingsChanged()
        await waitUntil { !viewModel.isGenerating }

        XCTAssertEqual(viewModel.input, "確認をお願いします。")
        XCTAssertEqual(viewModel.resultMode, .compose)
        XCTAssertFalse(viewModel.result.isEmpty)
    }

    private func makeHistory() -> HistoryStore {
        HistoryStore(fileURL: .temporaryDirectory.appending(path: "eigoooTests-\(UUID().uuidString)/history.json"))
    }

    @MainActor
    private func waitUntil(
        timeout: Duration = .seconds(2),
        condition: @MainActor () -> Bool
    ) async {
        let deadline = ContinuousClock.now + timeout
        while !condition(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(condition())
    }
}

private final class MockWritingEngine: WritingEngine, @unchecked Sendable {
    private(set) var detailsCallCount = 0
    private let fails: Bool

    init(fails: Bool = false) {
        self.fails = fails
    }

    func availability() -> EngineAvailability {
        .available
    }

    func streamResult(for request: WritingRequest) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            continuation.yield("Would it be okay")
            continuation.yield("Would it be okay to push tomorrow's meeting back?")
            continuation.finish(throwing: fails ? WritingEngineError.generationFailed : nil)
        }
    }

    func details(for request: WritingRequest, result: String) async throws -> WritingDetails {
        detailsCallCount += 1
        return WritingDetails(
            assessment: "自然な表現です。",
            explanations: ["push back は予定を後ろ倒しにする表現です。"],
            alternatives: ["Could we move tomorrow's meeting to a later time?"],
            changes: []
        )
    }
}
