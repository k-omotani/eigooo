#if os(macOS)
import AppKit
import Carbon.HIToolbox

/// Registers Cmd+J system-wide and hands the text selected in the frontmost app to `onCapture`.
///
/// Reading the selection means sending Cmd+C to that app, which needs the Accessibility permission.
/// Without it, the current clipboard text is used instead.
@MainActor
final class QuickCapture: ObservableObject {
    static let shared = QuickCapture()

    @Published private(set) var needsPermission = false
    @Published private(set) var isEnabled: Bool

    /// Receives the captured text, or nil when there was nothing to capture.
    var onCapture: ((String?) -> Void)?

    private static let disabledKey = "quickCaptureDisabled"
    private var hotKey: EventHotKeyRef?
    private var isHandlerInstalled = false
    private var isCapturing = false

    private init() {
        isEnabled = !UserDefaults.standard.bool(forKey: Self.disabledKey)
    }

    func start() {
        guard isEnabled, hotKey == nil else { return }
        installHandler()
        let id = EventHotKeyID(signature: 0x6569_676F, id: 1)
        let status = RegisterEventHotKey(
            UInt32(kVK_ANSI_J), UInt32(cmdKey), id, GetApplicationEventTarget(), 0, &hotKey
        )
        if status != noErr {
            hotKey = nil
            isEnabled = false
        }
    }

    func setEnabled(_ enabled: Bool) {
        UserDefaults.standard.set(!enabled, forKey: Self.disabledKey)
        isEnabled = enabled
        if enabled {
            start()
        } else {
            if let hotKey { UnregisterEventHotKey(hotKey) }
            hotKey = nil
            needsPermission = false
        }
    }

    func openPermissionSettings() {
        let url = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        NSWorkspace.shared.open(URL(string: url)!)
    }

    private func installHandler() {
        guard !isHandlerInstalled else { return }
        isHandlerInstalled = true
        var type = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)
        )
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            MainActor.assumeIsolated { QuickCapture.shared.hotKeyPressed() }
            return noErr
        }, 1, &type, nil, nil)
    }

    private func hotKeyPressed() {
        guard !isCapturing, !NSApp.isActive else { return }
        isCapturing = true
        Task {
            let text = await capturedText()
            isCapturing = false
            onCapture?(text)
        }
    }

    private func capturedText() async -> String? {
        guard CGPreflightPostEventAccess() else {
            if !needsPermission {
                CGRequestPostEventAccess()
            }
            needsPermission = true
            return Clipboard.text
        }
        needsPermission = false
        return await copySelection()
    }

    private func copySelection() async -> String? {
        let pasteboard = NSPasteboard.general
        let saved = (pasteboard.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for type in item.types {
                if let data = item.data(forType: type) {
                    copy.setData(data, forType: type)
                }
            }
            return copy
        }
        let initialCount = pasteboard.changeCount

        for isDown in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_C), keyDown: isDown)
            event?.flags = .maskCommand
            event?.post(tap: .cghidEventTap)
        }

        // The app clears the clipboard before writing to it, so a changed count alone is not enough.
        var text: String?
        for _ in 0..<30 {
            try? await Task.sleep(for: .milliseconds(20))
            guard pasteboard.changeCount != initialCount else { continue }
            text = pasteboard.string(forType: .string)
            if text != nil { break }
        }

        if pasteboard.changeCount != initialCount {
            pasteboard.clearContents()
            pasteboard.writeObjects(saved)
        }
        return text
    }
}
#endif
