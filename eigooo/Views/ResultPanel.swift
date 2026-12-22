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
            .accessibilityHint("開くと日本語の解説と代替表現を生成します")

            if isDetailsExpanded {
                if viewModel.isLoadingDetails {
                    loadingLabel("解説を作成しています…")
                } else if let message = viewModel.detailsErrorMessage {
                    Text(message)
                        .foregroundStyle(.red)
                    Button("もう一度試す") {
                        viewModel.loadDetailsIfNeeded()
                    }
                    .buttonStyle(QuietButtonStyle())
                } else if let details = viewModel.details {
                    detailsContent(details)
                }
            }
        }
    }

    @ViewBuilder
    private func detailsContent(_ details: WritingDetails) -> some View {
        if details.isEmpty {
            Text("追加の解説はありません。")
                .foregroundStyle(.secondary)
        }

        if !details.assessment.isEmpty {
            paragraph(details.assessment)
        }

        if !details.changes.isEmpty {
            section("直したところ") {
                ForEach(details.changes, id: \.self, content: paragraph)
            }
        }

        if !details.explanations.isEmpty {
            section("ポイント") {
                ForEach(details.explanations, id: \.self, content: paragraph)
            }
        }

        if !details.alternatives.isEmpty {
            section("別の言い方") {
                ForEach(details.alternatives, id: \.self) { alternative in
                    HStack(alignment: .center, spacing: 8) {
                        paragraph(alternative)
                        Button {
                            copy(alternative)
                        } label: {
                            Image(systemName: "doc.on.doc")
                        }
                        .buttonStyle(QuietButtonStyle())
                        .accessibilityLabel("この言い方をコピー")
                    }
                    .padding(.leading, 12)
                    .padding(.trailing, 6)
                    .padding(.vertical, 8)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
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
