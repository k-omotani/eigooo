import SwiftUI

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

struct ContentView: View {
    @StateObject private var viewModel = WritingViewModel()
    @FocusState private var isInputFocused: Bool
    @State private var isDetailsExpanded = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header

                if case .unavailable(let message) = viewModel.availability {
                    availabilityBanner(message: message)
                }

                controls
                inputEditor
                actionBar

                if let errorMessage = viewModel.errorMessage {
                    errorBanner(message: errorMessage)
                }

                resultCard
            }
            .frame(maxWidth: 760)
            .padding(.horizontal, 20)
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity)
        }
        .background(Color.platformBackground)
        .onAppear {
            viewModel.refreshAvailability()
            isInputFocused = true
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                viewModel.refreshAvailability()
            }
        }
        .onChange(of: viewModel.input) { _, _ in
            viewModel.inputChanged()
        }
        .onChange(of: viewModel.modeSelection) { _, _ in
            viewModel.settingsChanged()
        }
        .onChange(of: viewModel.tone) { _, _ in
            viewModel.settingsChanged()
        }
        .onChange(of: viewModel.isGenerating) { _, isGenerating in
            if isGenerating {
                isDetailsExpanded = false
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: "text.bubble.fill")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)

                Text("eigooo")
                    .font(.largeTitle.bold())
            }

            Text("日本語から英語へ。英文はそのまま添削。すべて端末の中で処理します。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text("モード")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                Picker("モード", selection: $viewModel.modeSelection) {
                    ForEach(WritingModeSelection.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityLabel("変換モード")

                if viewModel.modeSelection == .automatic,
                   !viewModel.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("自動判定: \(viewModel.previewMode.title)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("トーン")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                Picker("トーン", selection: $viewModel.tone) {
                    ForEach(WritingTone.allCases) { tone in
                        Text(tone.title).tag(tone)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityLabel("英文のトーン")
            }
        }
        .padding(14)
        .background(Color.platformCardBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var inputEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("入力", systemImage: "square.and.pencil")
                    .font(.headline)

                Spacer()

                Button {
                    pasteFromClipboard()
                } label: {
                    Label("貼り付け", systemImage: "doc.on.clipboard")
                }
                .buttonStyle(.borderless)
                .accessibilityHint("クリップボードの文章を入力欄に入れます")
            }

            ZStack(alignment: .topLeading) {
                TextEditor(text: $viewModel.input)
                    .focused($isInputFocused)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .padding(10)
                    .frame(minHeight: 150)
                    .accessibilityLabel("変換または添削する文章")

                if viewModel.input.isEmpty {
                    Text("日本語の文章、または添削したい英文を貼り付けてください")
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 15)
                        .padding(.vertical, 18)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .background(Color.platformCardBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(isInputFocused ? Color.accentColor.opacity(0.65) : Color.secondary.opacity(0.18), lineWidth: 1)
            }

            HStack {
                if viewModel.isInputTooLong {
                    Text("\(InputValidator.maximumCharacters)文字以内に分けてください")
                        .foregroundStyle(.red)
                } else {
                    Text("数文程度がおすすめです")
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Text("\(viewModel.characterCount) / \(InputValidator.maximumCharacters)")
                    .monospacedDigit()
                    .foregroundStyle(viewModel.isInputTooLong ? .red : .secondary)
            }
            .font(.caption)
        }
    }

    private var actionBar: some View {
        HStack(spacing: 12) {
            Button(role: .destructive) {
                viewModel.clear()
                isDetailsExpanded = false
                isInputFocused = true
            } label: {
                Label("クリア", systemImage: "trash")
            }
            .buttonStyle(.bordered)
            .keyboardShortcut(.delete, modifiers: [.command, .shift])
            .disabled(viewModel.input.isEmpty && !viewModel.hasResult && !viewModel.isGenerating)
            .accessibilityHint("入力と結果を消去します")

            Spacer()

            if viewModel.hasResult && !viewModel.isGenerating {
                Button {
                    viewModel.generate()
                } label: {
                    Label("再生成", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(!viewModel.canGenerate)
            }

            Button {
                viewModel.generate()
            } label: {
                if viewModel.isGenerating {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text("生成中")
                    }
                } else {
                    Label("変換する", systemImage: "sparkles")
                }
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(!viewModel.canGenerate || viewModel.isGenerating)
            .accessibilityHint("入力した文章を変換または添削します")
        }
    }

    private var resultCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Label("結果", systemImage: "text.quote")
                    .font(.headline)

                if let resultMode = viewModel.resultMode {
                    Text(resultMode.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.secondary.opacity(0.12), in: Capsule())
                }

                Spacer()

                Button {
                    copyToClipboard(viewModel.result)
                } label: {
                    Label(viewModel.didCopy ? "コピー済み" : "コピー",
                          systemImage: viewModel.didCopy ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(!viewModel.hasResult || viewModel.isGenerating)
                .accessibilityHint("結果の英文をクリップボードにコピーします")
            }

            Group {
                if viewModel.hasResult {
                    Text(viewModel.result)
                        .font(.title3)
                        .lineSpacing(4)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityLabel("結果: \(viewModel.result)")
                } else if viewModel.isGenerating {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("考えています…")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text("変換結果がここに表示されます")
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(minHeight: 72, alignment: .topLeading)

            if viewModel.hasResult && !viewModel.isGenerating {
                Divider()
                detailsDisclosure
            }
        }
        .padding(16)
        .background(Color.platformCardBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var detailsDisclosure: some View {
        DisclosureGroup(isExpanded: $isDetailsExpanded) {
            VStack(alignment: .leading, spacing: 16) {
                if viewModel.isLoadingDetails {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("解説を作成しています…")
                            .foregroundStyle(.secondary)
                    }
                } else if let detailsErrorMessage = viewModel.detailsErrorMessage {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(detailsErrorMessage)
                            .foregroundStyle(.red)

                        Button("もう一度試す") {
                            viewModel.loadDetailsIfNeeded()
                        }
                        .buttonStyle(.bordered)
                    }
                } else if let details = viewModel.details {
                    detailsContent(details)
                }
            }
            .padding(.top, 12)
        } label: {
            Label("解説・代替表現", systemImage: "lightbulb")
                .font(.subheadline.weight(.semibold))
        }
        .onChange(of: isDetailsExpanded) { _, isExpanded in
            if isExpanded {
                viewModel.loadDetailsIfNeeded()
            }
        }
        .accessibilityHint("開くと日本語の解説と代替表現を生成します")
    }

    @ViewBuilder
    private func detailsContent(_ details: WritingDetails) -> some View {
        if details.isEmpty {
            Text("追加の解説はありません。")
                .foregroundStyle(.secondary)
        }

        if !details.assessment.isEmpty {
            detailSection(title: "評価", systemImage: "checkmark.seal") {
                Text(details.assessment)
                    .textSelection(.enabled)
            }
        }

        if !details.explanations.isEmpty {
            detailSection(title: "解説", systemImage: "text.book.closed") {
                bulletList(details.explanations)
            }
        }

        if !details.changes.isEmpty {
            detailSection(title: "変更点", systemImage: "pencil.and.list.clipboard") {
                bulletList(details.changes)
            }
        }

        if !details.alternatives.isEmpty {
            detailSection(title: "代替表現", systemImage: "arrow.triangle.branch") {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(details.alternatives, id: \.self) { alternative in
                        HStack(alignment: .top, spacing: 10) {
                            Text(alternative)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            Button {
                                copyToClipboard(alternative)
                            } label: {
                                Image(systemName: "doc.on.doc")
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("代替表現をコピー")
                        }
                        .padding(10)
                        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
            }
        }
    }

    private func detailSection<Content: View>(
        title: String,
        systemImage: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.semibold))

            content()
                .font(.body)
        }
    }

    private func bulletList(_ items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(items, id: \.self) { item in
                HStack(alignment: .top, spacing: 8) {
                    Text("•")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(item)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func availabilityBanner(message: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 6) {
                Text("オンデバイスモデルを利用できません")
                    .font(.headline)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("再確認") {
                viewModel.refreshAvailability()
            }
            .buttonStyle(.bordered)
        }
        .padding(14)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func errorBanner(message: String) -> some View {
        Label(message, systemImage: "exclamationmark.circle.fill")
            .font(.subheadline)
            .foregroundStyle(.red)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityLabel("エラー: \(message)")
    }

    private func pasteFromClipboard() {
        #if os(iOS)
        if let text = UIPasteboard.general.string {
            viewModel.input = text
        }
        #elseif os(macOS)
        if let text = NSPasteboard.general.string(forType: .string) {
            viewModel.input = text
        }
        #endif
        isInputFocused = true
    }

    private func copyToClipboard(_ text: String) {
        guard !text.isEmpty else { return }

        #if os(iOS)
        UIPasteboard.general.string = text
        #elseif os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif

        viewModel.markCopied()
    }
}

private extension Color {
    static var platformBackground: Color {
        #if os(iOS)
        Color(uiColor: .systemGroupedBackground)
        #else
        Color(nsColor: .windowBackgroundColor)
        #endif
    }

    static var platformCardBackground: Color {
        #if os(iOS)
        Color(uiColor: .secondarySystemGroupedBackground)
        #else
        Color(nsColor: .controlBackgroundColor)
        #endif
    }
}

#Preview {
    ContentView()
}
