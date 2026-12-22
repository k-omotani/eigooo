import SwiftUI

@main
struct eigoooApp: App {
    @StateObject private var viewModel = WritingViewModel()

    #if os(macOS)
    @ObservedObject private var quickCapture = QuickCapture.shared
    @Environment(\.openWindow) private var openWindow
    #endif

    var body: some Scene {
        #if os(macOS)
        WindowGroup(id: "main") {
            ContentView(viewModel: viewModel)
                .frame(minWidth: 400, minHeight: 480)
                .onAppear(perform: startQuickCapture)
        }
        .defaultSize(width: 940, height: 580)
        .windowResizability(.contentMinSize)
        .commands {
            // Every window would share one view model, so a second window has no use.
            CommandGroup(replacing: .newItem) {
                Toggle("⌘J で選択した文章を変換", isOn: Binding(
                    get: { quickCapture.isEnabled },
                    set: { quickCapture.setEnabled($0) }
                ))
            }
        }
        #else
        WindowGroup {
            ContentView(viewModel: viewModel)
        }
        #endif
    }

    #if os(macOS)
    private func startQuickCapture() {
        quickCapture.onCapture = { text in
            if let text {
                viewModel.convertCapturedText(text)
            }
            Task { await showWindow() }
        }
        quickCapture.start()
    }

    private func showWindow() async {
        if NSApp.isHidden {
            NSApp.unhide(nil)
            try? await Task.sleep(for: .milliseconds(100))
        }
        if let window = NSApp.windows.first(where: { $0.canBecomeMain && ($0.isVisible || $0.isMiniaturized) }) {
            window.collectionBehavior.insert(.moveToActiveSpace)
            window.deminiaturize(nil)
            window.makeKeyAndOrderFront(nil)
        } else {
            openWindow(id: "main")
        }
        // The cooperative activate() is refused while another app is active and has not yielded.
        NSApp.activate(ignoringOtherApps: true)
    }
    #endif
}
