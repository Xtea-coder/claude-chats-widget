import AppKit
import Combine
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
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private let monitor = Monitor()
    private lazy var panel = PanelController(monitor: monitor)
    private lazy var shortcut = ShortcutSetting { [weak self] in self?.panel.toggle() }
    private var naming: AnyCancellable?
    private var statusItem: NSStatusItem?
    private var window: NSWindow?
    private var quiet = CommandLine.arguments.contains("--background")

    func applicationDidFinishLaunching(_ notification: Notification) {
        let event = NSAppleEventManager.shared().currentAppleEvent
        if event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem { quiet = true }
        monitor.start()
        addMainMenu()
        addStatusItem()
        naming = shortcut.$current.sink { [weak self] shortcut in
            self?.statusItem?.button?.toolTip = shortcut.map { String(localized: "Claude Code chats (\($0.name))") } ?? String(localized: "Claude Code chats")
        }
        // A tap on the widget can launch the app; its URL arrives around now, and then no window is wanted.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [self] in
            if !quiet { showWindow() }
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        quiet = true
        // Any app or web page can send a link here, so all it can do is open one of the user's own chats.
        for url in urls where url.scheme == "claudechats" && url.host() == "open" { ChatOpener.open(url.lastPathComponent) }
    }

    /// Never seen, as the app has no Dock icon, but ⌘W, ⌘Q and ⌘, work through it.
    private func addMainMenu() {
        let app = NSMenu(), window = NSMenu(), main = NSMenu()
        app.addItem(withTitle: String(localized: "Settings…"), action: #selector(openSettings), keyEquivalent: ",").target = self
        app.addItem(withTitle: String(localized: "Quit"), action: #selector(quitFromSettings), keyEquivalent: "q").target = self
        window.addItem(withTitle: String(localized: "Close"), action: #selector(NSWindow.performClose), keyEquivalent: "w")
        for menu in [app, window] {
            let item = NSMenuItem()
            item.submenu = menu
            main.addItem(item)
        }
        NSApplication.shared.mainMenu = main
    }

    @objc private func quitFromSettings() { NSApplication.shared.terminate(nil) }

    /// ⌘Q over the quick panel is surely meant for the program below it, so it quits only from the settings window.
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        item.action != #selector(quitFromSettings) || window?.isKeyWindow == true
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
        item.button?.setAccessibilityLabel(String(localized: "Claude Chats"))
        item.button?.target = self
        item.button?.action = #selector(statusItemClicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        statusItem = item
    }

    @objc private func statusItemClicked(_ button: NSStatusBarButton) {
        let event = NSApplication.shared.currentEvent
        guard event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true else { return panel.toggle(byClick: true) }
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
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(monitor: monitor, shortcut: shortcut)))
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
