import AppKit
import SwiftUI

@main
enum Main {
    @MainActor static func main() {
        let delegate = AppDelegate()
        NSApplication.shared.delegate = delegate
        withExtendedLifetime(delegate) { NSApplication.shared.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let monitor = Monitor()
    private var window: NSWindow?
    private var quiet = CommandLine.arguments.contains("--background")

    func applicationDidFinishLaunching(_ notification: Notification) {
        let event = NSAppleEventManager.shared().currentAppleEvent
        if event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem { quiet = true }
        monitor.start()
        // A tap on the widget can launch the app; its URL arrives around now, and then no window is wanted.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [self] in
            if !quiet { showWindow() }
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        quiet = true
        for url in urls where url.scheme == "claudechats" && url.host() == "open" {
            let id = url.lastPathComponent
            guard id.wholeMatch(of: /local_[0-9a-f-]{36}/) != nil,
                  let chat = URL(string: "claude://claude.ai/epitaxy/\(id)") else { continue }
            NSWorkspace.shared.open(chat)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showWindow()
        return false
    }

    private func showWindow() {
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(monitor: monitor)))
            window.title = String(localized: "Claude Chats")
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        NSApplication.shared.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}
