import SwiftUI

@main
struct eigoooApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                #if os(macOS)
                .frame(minWidth: 560, minHeight: 640)
                #endif
        }
        #if os(macOS)
        .defaultSize(width: 720, height: 820)
        .windowResizability(.contentMinSize)
        #endif
    }
}
