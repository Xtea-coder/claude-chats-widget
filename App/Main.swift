import AppKit
import Carbon.HIToolbox
import os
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
    private lazy var panel = PanelController(monitor: monitor)
    private var hotKey: HotKey?
    private var statusItem: NSStatusItem?
    private var window: NSWindow?
    private var quiet = CommandLine.arguments.contains("--background")

    func applicationDidFinishLaunching(_ notification: Notification) {
        let event = NSAppleEventManager.shared().currentAppleEvent
        if event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem { quiet = true }
        monitor.start()
        addStatusItem()
        hotKey = HotKey(key: kVK_ANSI_C, modifiers: controlKey | optionKey) { [weak self] in self?.panel.toggle() }
        if hotKey == nil {
            Logger(subsystem: "io.github.xtea-coder.claudechats", category: "panel").error("the shortcut is taken")
        }
        // A tap on the widget can launch the app; its URL arrives around now, and then no window is wanted.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [self] in
            if !quiet { showWindow() }
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        quiet = true
        for url in urls where url.scheme == "claudechats" {
            switch url.host() {
            case "open": ChatOpener.open(url.lastPathComponent)
            case "panel": panel.toggle()
            default: break
            }
        }
    }

    private func addStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let icon = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            NSGraphicsContext.current?.cgContext.addPath(SparkShape().path(in: rect.insetBy(dx: 2, dy: 2)).cgPath)
            NSGraphicsContext.current?.cgContext.fillPath()
            return true
        }
        icon.isTemplate = true
        item.button?.image = icon
        item.button?.toolTip = String(localized: "Claude Code chats (⌃⌥C)")
        item.button?.setAccessibilityLabel(String(localized: "Claude Chats"))
        item.button?.target = self
        item.button?.action = #selector(statusItemClicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        statusItem = item
    }

    @objc private func statusItemClicked(_ button: NSStatusBarButton) {
        guard NSApplication.shared.currentEvent?.type == .rightMouseUp else { return panel.toggle() }
        let menu = NSMenu()
        menu.addItem(withTitle: String(localized: "Settings…"), action: #selector(openSettings), keyEquivalent: "").target = self
        menu.addItem(withTitle: String(localized: "Quit"), action: #selector(NSApplication.terminate), keyEquivalent: "")
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 5), in: button)
    }

    @objc private func openSettings() { showWindow() }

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
