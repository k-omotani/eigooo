import SwiftUI

/// The generated English and its on-demand explanation. The caller supplies the background.
struct ResultPanel: View {
    @ObservedObject var viewModel: WritingViewModel
    @Binding var isDetailsExpanded: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let errorMessage = viewModel.errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.circle.fill")
                    .font(.subheadline)
                    .bannerBackground(.red)
                    .accessibilityLabel("エラー: \(errorMessage)")
            }

            if viewModel.hasResult {
                Text(viewModel.result)
                    .font(.title3)
                    .lineSpacing(5)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel("結果: \(viewModel.result)")

                if !viewModel.isGenerating {
                    translationSection
                    actions
                    Divider()
                    detailsSection
                }
            } else if viewModel.isGenerating {
                loadingLabel("英文を考えています…")
            } else if viewModel.errorMessage == nil {
                Text("ここに英文が表示されます")
                    .font(.title3)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, minHeight: 100, alignment: .topLeading)
        .onChange(of: viewModel.isGenerating) { _, isGenerating in
            if isGenerating {
                isDetailsExpanded = false
            }
        }
        .onChange(of: isDetailsExpanded) { _, isExpanded in
            if isExpanded {
                viewModel.loadDetailsIfNeeded()
            }
        }
    }

    @ViewBuilder
    private var translationSection: some View {
        if let translation = viewModel.translation {
            section("日本語訳") {
                paragraph(translation)
            }
        } else if viewModel.isLoadingTranslation {
            loadingLabel("日本語訳を作成しています…")
        } else if viewModel.didTranslationFail {
            HStack(spacing: 12) {
                Text("日本語訳を作れませんでした。")
                    .foregroundStyle(.secondary)
                Button("もう一度試す") {
                    viewModel.loadTranslationIfNeeded()
                }
                .buttonStyle(QuietButtonStyle())
            }
        }
    }

    private var actions: some View {
        HStack(spacing: 18) {
            Button {
                copy(viewModel.result)
            } label: {
                Label(
                    viewModel.didCopy ? "コピーしました" : "コピー",
                    systemImage: viewModel.didCopy ? "checkmark" : "doc.on.doc"
                )
            }
            .keyboardShortcut("c", modifiers: [.command, .shift])
            .accessibilityHint("結果の英文をクリップボードにコピーします")

            Button {
                viewModel.generate()
            } label: {
                Label("作り直す", systemImage: "arrow.clockwise")
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])
            .disabled(!viewModel.canGenerate)

            Spacer(minLength: 0)
        }
        .buttonStyle(QuietButtonStyle())
    }

    private var detailsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button {
                withAnimation(.snappy) { isDetailsExpanded.toggle() }
            } label: {
                HStack {
                    Text("解説と別の言い方")
                    Spacer()
                    Image(systemName: "chevron.down")
                        .rotationEffect(.degrees(isDetailsExpanded ? 180 : 0))
                        .accessibilityHidden(true)
                }
            }
            .buttonStyle(QuietButtonStyle())
            .accessibilityValue(isDetailsExpanded ? "開いています" : "閉じています")
            .accessibilityHint("開くと、単語の意味と解説、カジュアルさの違う3つの言い方を生成します")

            if isDetailsExpanded {
                if let details = viewModel.details {
                    detailsContent(details)
                }
                if viewModel.isLoadingDetails {
                    loadingLabel("解説を作成しています…")
                } else if let message = viewModel.detailsErrorMessage {
                    Text(message)
                        .foregroundStyle(.red)
                    Button("もう一度試す") {
                        viewModel.loadDetailsIfNeeded()
                    }
                    .buttonStyle(QuietButtonStyle())
                }
            }
        }
    }

    @ViewBuilder
    private func detailsContent(_ details: WritingDetails) -> some View {
        if details.isEmpty, !viewModel.isLoadingDetails, viewModel.detailsErrorMessage == nil {
            Text("追加の解説はありません。")
                .foregroundStyle(.secondary)
        }

        if let corrections = details.corrections {
            section("直したところ") {
                if corrections.isEmpty {
                    paragraph("直すところはありませんでした。")
                }
                ForEach(Array(corrections.enumerated()), id: \.offset) { _, correction in
                    VStack(alignment: .leading, spacing: 2) {
                        paragraph("\(correction.original) → \(correction.corrected)")
                        note(correction.reason)
                    }
                }
            }
        }

        if !details.alternatives.isEmpty {
            section("別の言い方") {
                ForEach(details.alternatives, id: \.tone) { alternative in
                    HStack(alignment: .center, spacing: 8) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(alternative.tone.title)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            paragraph(alternative.text)
                        }
                        Button {
                            copy(alternative.text)
                        } label: {
                            Image(systemName: "doc.on.doc")
                        }
                        .buttonStyle(QuietButtonStyle())
                        .accessibilityLabel("\(alternative.tone.title)の言い方をコピー")
                    }
                    .padding(.leading, 12)
                    .padding(.trailing, 6)
                    .padding(.vertical, 8)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }

        if !details.words.isEmpty {
            section("単語と熟語") {
                ForEach(details.words, id: \.term) { word in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(word.term)
                                .fontWeight(.semibold)
                            paragraph(word.meaning)
                        }
                        note(word.note)
                    }
                }
            }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private func paragraph(_ text: String) -> some View {
        Text(text)
            .lineSpacing(3)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func note(_ text: String) -> some View {
        if !text.isEmpty {
            paragraph(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private func loadingLabel(_ text: String) -> some View {
        HStack(spacing: 10) {
            ProgressView()
                .controlSize(.small)
            Text(text)
                .foregroundStyle(.secondary)
        }
    }

    private func copy(_ text: String) {
        Clipboard.copy(text)
        viewModel.markCopied()
    }
}
