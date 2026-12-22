import SwiftUI

@main
struct eigoooApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                #if os(macOS)
                .frame(minWidth: 400, minHeight: 480)
                #endif
        }
        #if os(macOS)
        .defaultSize(width: 940, height: 580)
        .windowResizability(.contentMinSize)
        #endif
    }
}
