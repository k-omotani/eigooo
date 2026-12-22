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
        let viewModel = WritingViewModel(engine: engine)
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
        let viewModel = WritingViewModel(engine: MockWritingEngine())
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
        let viewModel = WritingViewModel(engine: engine)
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

    func availability() -> EngineAvailability {
        .available
    }

    func streamResult(for request: WritingRequest) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            continuation.yield("Would it be okay")
            continuation.yield("Would it be okay to push tomorrow's meeting back?")
            continuation.finish()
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
