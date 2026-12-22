import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel: WritingViewModel
    @FocusState private var isInputFocused: Bool
    @State private var isDetailsExpanded = false
    #if os(iOS)
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    #endif
    @Environment(\.scenePhase) private var scenePhase

    private static let resultID = "result"

    init(viewModel: @autoclosure @escaping @MainActor () -> WritingViewModel = WritingViewModel()) {
        _viewModel = StateObject(wrappedValue: viewModel())
    }

    var body: some View {
        GeometryReader { proxy in
            if proxy.size.width >= 700, hasRoomForTwoPanes {
                wideLayout
            } else {
                compactLayout
            }
        }
        .background(Theme.canvas.ignoresSafeArea())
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
        #if os(iOS)
        .sensoryFeedback(trigger: viewModel.didCopy) { _, didCopy in
            didCopy ? .success : nil
        }
        #endif
    }

    // MARK: - Layouts

    // Measured height would shrink with the keyboard and swap the layout, dropping focus from the editor.
    private var hasRoomForTwoPanes: Bool {
        #if os(iOS)
        verticalSizeClass != .compact
        #else
        true
        #endif
    }

    private var wideLayout: some View {
        VStack(spacing: 16) {
            HStack(spacing: 16) {
                modePicker
                    .frame(maxWidth: 360, alignment: .leading)
                Spacer()
                toneMenu
            }

            banners

            HStack(spacing: 16) {
                inputCard(showsAction: true)
                ScrollView {
                    ResultPanel(viewModel: viewModel, isDetailsExpanded: $isDetailsExpanded)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.resultCard, in: cardShape)
            }
        }
        .padding(20)
        .frame(maxWidth: 1_200)
        .frame(maxWidth: .infinity)
    }

    private var compactLayout: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(spacing: 14) {
                    ViewThatFits(in: .horizontal) {
                        HStack {
                            title
                            Spacer()
                            toneMenu
                        }
                        VStack(alignment: .leading) {
                            title
                            toneMenu
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    modePicker
                    banners

                    inputCard(showsAction: false)
                        .frame(height: 210)

                    ResultPanel(viewModel: viewModel, isDetailsExpanded: $isDetailsExpanded)
                        .background(Theme.resultCard, in: cardShape)
                        .id(Self.resultID)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                generateButton(fillsWidth: true)
                    .frame(maxWidth: 608)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity)
                    .background(Theme.canvas)
            }
            .onChange(of: viewModel.hasResult) { _, hasResult in
                if hasResult {
                    withAnimation { scroll.scrollTo(Self.resultID) }
                }
            }
            .onChange(of: viewModel.errorMessage) { _, errorMessage in
                if errorMessage != nil {
                    withAnimation { scroll.scrollTo(Self.resultID) }
                }
            }
        }
    }

    private var title: some View {
        Text("eigooo")
            .font(.system(.title2, design: .rounded, weight: .bold))
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: - Controls

    private var modePicker: some View {
        Picker("変換モード", selection: $viewModel.modeSelection) {
            ForEach(WritingModeSelection.allCases) { mode in
                Text(mode.title).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(.large)
    }

    private var toneMenu: some View {
        Menu {
            Picker("トーン", selection: $viewModel.tone) {
                ForEach(WritingTone.allCases) { tone in
                    Text(tone.title).tag(tone)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Label("トーン: \(viewModel.tone.title)", systemImage: "slider.horizontal.3")
                .labelStyle(.titleAndIcon)
                .font(.subheadline.weight(.medium))
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        #if os(macOS)
        .fixedSize()
        #endif
        .accessibilityLabel("英文のトーン")
        .accessibilityValue(viewModel.tone.title)
    }

    private func generateButton(fillsWidth: Bool) -> some View {
        Button {
            #if os(iOS)
            isInputFocused = false
            #endif
            viewModel.generate()
        } label: {
            Text(viewModel.isGenerating ? "生成中…" : viewModel.actionTitle)
        }
        .buttonStyle(PrimaryButtonStyle(fillsWidth: fillsWidth))
        .keyboardShortcut(.return, modifiers: .command)
        .disabled(!viewModel.canGenerate || viewModel.isGenerating)
        .help("⌘Return")
        .accessibilityHint("入力した文章を変換または添削します")
    }

    // MARK: - Input

    private var cardShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
    }

    private func inputCard(showsAction: Bool) -> some View {
        VStack(spacing: 4) {
            ZStack(alignment: .topLeading) {
                TextEditor(text: $viewModel.input)
                    .focused($isInputFocused)
                    .font(.title3)
                    .lineSpacing(4)
                    .scrollContentBackground(.hidden)
                    .accessibilityLabel("変換または添削する文章")

                if viewModel.input.isEmpty {
                    Text("日本語、または添削したい英文を入力")
                        .font(.title3)
                        .foregroundStyle(.tertiary)
                        .padding(.leading, 5)
                        #if os(iOS)
                        .padding(.top, 8)
                        #endif
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }

            HStack(spacing: 14) {
                Button {
                    if let text = Clipboard.text {
                        viewModel.input = text
                    }
                    isInputFocused = true
                } label: {
                    Label("貼り付け", systemImage: "doc.on.clipboard")
                }
                .accessibilityHint("クリップボードの文章を入力欄に入れます")

                Button("クリア") {
                    viewModel.clear()
                    isInputFocused = true
                }
                .keyboardShortcut(.delete, modifiers: [.command, .shift])
                .disabled(viewModel.input.isEmpty && !viewModel.hasResult && !viewModel.isGenerating)
                .accessibilityHint("入力と結果を消去します")

                Spacer(minLength: 0)

                if !viewModel.input.isEmpty {
                    Text("\(viewModel.characterCount) / \(InputValidator.maximumCharacters)")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(viewModel.isInputTooLong ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                        .accessibilityLabel("\(InputValidator.maximumCharacters)文字中\(viewModel.characterCount)文字")
                }

                if showsAction {
                    generateButton(fillsWidth: false)
                }
            }
            .buttonStyle(QuietButtonStyle())
            .padding(.leading, 5)
        }
        .padding(.horizontal, 14)
        .padding(.top, 16)
        .padding(.bottom, 10)
        .background(Theme.card, in: cardShape)
        .overlay {
            cardShape.strokeBorder(Theme.hairline)
        }
    }

    // MARK: - Banners

    @ViewBuilder
    private var banners: some View {
        if case .unavailable(let message) = viewModel.availability {
            VStack(alignment: .leading, spacing: 6) {
                Label("オンデバイスモデルを利用できません", systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline.weight(.semibold))
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button("再確認") {
                    viewModel.refreshAvailability()
                }
                .buttonStyle(QuietButtonStyle())
            }
            .bannerBackground(.orange)
        }

        if viewModel.isInputTooLong {
            Label("\(InputValidator.maximumCharacters)文字以内に分けてください", systemImage: "scissors")
                .font(.subheadline)
                .bannerBackground(.red)
        }
    }
}

#Preview {
    ContentView()
}
