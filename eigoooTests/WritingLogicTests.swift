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
        XCTAssertEqual(viewModel.details?.corrections?.first?.reason, "理由です。")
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
        XCTAssertEqual(viewModel.details?.corrections?.first?.reason, "理由です。")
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

    @MainActor
    func testProofreadingResultGetsJapaneseTranslation() async {
        let engine = MockWritingEngine()
        let viewModel = WritingViewModel(engine: engine, history: makeHistory())
        viewModel.input = "Can we push meeting tomorrow back?"
        viewModel.generate()
        await waitUntil { viewModel.translation != nil }

        XCTAssertEqual(viewModel.translation, "明日の会議を後ろ倒しにしてもよいですか？")
        XCTAssertEqual(engine.translatedTexts, ["Would it be okay to push tomorrow's meeting back?"])

        viewModel.loadDetailsIfNeeded()
        await waitUntil { !viewModel.isLoadingDetails }
        XCTAssertEqual(engine.detailsTranslation, viewModel.translation)

        viewModel.input = "Another text."
        viewModel.inputChanged()
        XCTAssertNil(viewModel.translation)
    }

    @MainActor
    func testComposedResultIsNotTranslatedBack() async {
        let engine = MockWritingEngine()
        let viewModel = WritingViewModel(engine: engine, history: makeHistory())
        viewModel.input = "明日の会議を遅らせてもいいですか？"
        viewModel.generate()
        await waitUntil { !viewModel.isGenerating }

        XCTAssertFalse(viewModel.isLoadingTranslation)
        XCTAssertTrue(engine.translatedTexts.isEmpty)
    }

    @MainActor
    func testFailedTranslationKeepsResultAndCanBeRetried() async {
        let engine = MockWritingEngine(failingTranslations: 1)
        let viewModel = WritingViewModel(engine: engine, history: makeHistory())
        viewModel.input = "Please confirm it."
        viewModel.generate()
        await waitUntil { viewModel.didTranslationFail }

        XCTAssertTrue(viewModel.hasResult)
        XCTAssertNil(viewModel.errorMessage)

        viewModel.loadTranslationIfNeeded()
        await waitUntil { viewModel.translation != nil }
        XCTAssertFalse(viewModel.didTranslationFail)
    }

    @MainActor
    func testRestoredProofreadingIsTranslated() async {
        let viewModel = WritingViewModel(engine: MockWritingEngine(), history: makeHistory())
        viewModel.restore(HistoryEntry(input: "Confirm it.", mode: .proofread, tone: .standard, result: "Please confirm."))
        await waitUntil { viewModel.translation != nil }
        XCTAssertFalse(viewModel.isLoadingTranslation)
    }

    @MainActor
    func testFailedDetailsKeepFinishedSectionsAndCanBeRetried() async {
        let engine = MockWritingEngine(failingDetails: 1)
        let viewModel = WritingViewModel(engine: engine, history: makeHistory())
        viewModel.input = "確認をお願いします。"
        viewModel.generate()
        await waitUntil { !viewModel.isGenerating }

        viewModel.loadDetailsIfNeeded()
        await waitUntil { !viewModel.isLoadingDetails }
        XCTAssertEqual(viewModel.details?.corrections?.first?.reason, "理由です。")
        XCTAssertFalse(viewModel.detailsErrorMessage == nil)

        viewModel.loadDetailsIfNeeded()
        await waitUntil { !viewModel.isLoadingDetails }
        XCTAssertNil(viewModel.detailsErrorMessage)
        XCTAssertEqual(viewModel.details?.alternatives.map(\.tone), [.casual, .standard, .polite])
    }

    func testWordNotesKeepOnlyJapaneseNotesForWordsInTheText() {
        func note(_ term: String, _ meaning: String = "意味", _ note: String = "説明です。") -> WordNote {
            WordNote(term: term, meaning: meaning, note: note)
        }
        let notes = [
            note(" rolled back "), note("Rolled Back"), note("revert"), note("#1234"),
            note("failed", "did not succeed"), note("config", "設定", "configuration"), note("deploy")
        ]

        let cleaned = WordNote.cleaned(notes, for: "The deploy failed, so I rolled it back. See #1234 for the config.")
        XCTAssertEqual(cleaned, [note("deploy"), note("rolled back"), note("config", "設定", "")])
    }

    func testVocabularySkipsFunctionWordsNumbersAndRepeats() {
        XCTAssertEqual(
            Vocabulary.words(in: "I'm still waiting on the load test for #1234. The test isn't done."),
            ["still", "waiting", "on", "load", "test", "done"]
        )
    }

    func testWordNotesMatchWholeWords() {
        let notes = ["late", "report"].map { WordNote(term: $0, meaning: "意味", note: "") }
        XCTAssertEqual(WordNote.cleaned(notes, for: "Please update the latest report.").map(\.term), ["report"])
    }

    func testQuotationMarksAreNotPartOfWords() {
        XCTAssertEqual(Vocabulary.words(in: "Update 'report' and let's go"), ["Update", "report", "let's", "go"])
        let notes = [WordNote(term: "report", meaning: "報告書", note: "")]
        let quoted = [WordNote(term: "'report'", meaning: "報告書", note: "")]
        XCTAssertEqual(WordNote.cleaned(notes + quoted, for: "Please update 'report' today."), notes)
    }

    func testVocabularyLimitIncludesPhrases() {
        let words = (0..<Vocabulary.maximumTerms).map { "word" + String(repeating: "x", count: $0) }
        let terms = Vocabulary.terms(in: words.joined(separator: " ") + " push it back", phrases: ["push back"])
        XCTAssertEqual(terms.count, Vocabulary.maximumTerms)
        XCTAssertEqual(terms.first, "push back")
    }

    func testVocabularyJoinsPhrasesThatOccurInTheText() {
        XCTAssertEqual(
            Vocabulary.terms(in: "Can we push the review back?", phrases: ["push back", "look into", "review"]),
            ["push back", "review"]
        )
    }

    func testCorrectionsListOnlyWhatChanged() {
        XCTAssertEqual(
            Correction.between(
                "Can we push meeting back? I still wait it",
                and: "Can we push the meeting back? I'm still waiting for it now"
            ),
            [
                Correction(original: "meeting", corrected: "the meeting"),
                Correction(original: "I", corrected: "I'm"),
                Correction(original: "wait", corrected: "waiting for"),
                Correction(original: "it", corrected: "it now")
            ]
        )
        XCTAssertEqual(Correction.between("All good.", and: "All good."), [])
        XCTAssertEqual(Correction.between("Go now please", and: "Go now"), [Correction(original: "now please", corrected: "now")])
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
    private(set) var detailsTranslation: String?
    private(set) var translatedTexts: [String] = []
    private let fails: Bool
    private let failingDetails: Int
    private var failingTranslations: Int

    init(fails: Bool = false, failingDetails: Int = 0, failingTranslations: Int = 0) {
        self.fails = fails
        self.failingDetails = failingDetails
        self.failingTranslations = failingTranslations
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

    func japaneseTranslation(of english: String) async throws -> String {
        translatedTexts.append(english)
        if failingTranslations > 0 {
            failingTranslations -= 1
            throw WritingEngineError.generationFailed
        }
        return "明日の会議を後ろ倒しにしてもよいですか？"
    }

    func streamDetails(
        for request: WritingRequest,
        result: String,
        translation: String?
    ) -> AsyncThrowingStream<WritingDetails, Error> {
        detailsCallCount += 1
        detailsTranslation = translation
        let fails = detailsCallCount <= failingDetails
        return AsyncThrowingStream { continuation in
            var details = WritingDetails(corrections: [Correction(original: "a", corrected: "b", reason: "理由です。")])
            continuation.yield(details)
            guard !fails else {
                continuation.finish(throwing: WritingEngineError.generationFailed)
                return
            }
            details.words = [WordNote(term: "push back", meaning: "後ろ倒しにする", note: "予定を遅らせるときに使います。")]
            details.alternatives = WritingTone.byFormality.map {
                AlternativePhrasing(tone: $0, text: "Could we move tomorrow's meeting?")
            }
            continuation.yield(details)
            continuation.finish()
        }
    }
}
