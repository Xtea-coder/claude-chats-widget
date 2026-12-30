import AppKit
import Carbon.HIToolbox
import Combine
import os
import SwiftUI

@MainActor
private final class PanelState: ObservableObject {
    @Published var shown = false
    /// The highlighted chat, chosen by the mouse or the arrow keys.
    @Published var selected: Chat.ID?
    var selectedByKeys = false
}

private struct PanelHost: View {
    @ObservedObject var monitor: Monitor
    @ObservedObject var state: PanelState
    let open: (Chat) -> Void
    var body: some View {
        let selected = Binding { state.selected } set: { state.selectedByKeys = false; state.selected = $0 }
        PanelView(chats: monitor.chats, failure: monitor.failure, shown: state.shown, selected: selected,
                  scrollsToSelected: state.selectedByKeys, open: open)
    }
}

private final class ChatsPanel: NSPanel {
    var onCancel: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onCancel?() }

    /// True when the key was meant for the panel.
    var onKey: ((NSEvent) -> Bool)?
    override func performKeyEquivalent(with event: NSEvent) -> Bool { onKey?(event) == true || super.performKeyEquivalent(with: event) }
    override func sendEvent(_ event: NSEvent) {
        if event.type != .keyDown || onKey?(event) != true { super.sendEvent(event) }
    }
}

/// The panel that slides out at the right edge of the screen the mouse is on.
@MainActor
final class PanelController: NSObject, NSWindowDelegate {
    private let monitor: Monitor
    private let state = PanelState()
    private let panel = ChatsPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    private let log = Logger(subsystem: "io.github.xtea-coder.claudechats", category: "panel")
    private var previousApp: NSRunningApplication?
    private var hiddenAt: ContinuousClock.Instant?
    private var resizing: AnyCancellable?

    init(monitor: Monitor) {
        self.monitor = monitor
        super.init()
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.title = String(localized: "Claude Chats")
        panel.delegate = self
        panel.onCancel = { [weak self] in self?.hide(returningFocus: true) }
        panel.onKey = { [weak self] in self?.handle($0) ?? false }
        panel.contentView = NSHostingView(rootView: PanelHost(monitor: monitor, state: state) { [weak self] chat in
            self?.open(chat)
        })
        resizing = monitor.$chats.map(\.count).combineLatest(monitor.$failure.map { $0 != nil }).removeDuplicates { $0 == $1 }
            .receive(on: DispatchQueue.main).sink { [weak self] _ in
                guard let self, state.shown, let screen = panel.screen else { return }
                panel.animator().setFrame(frame(on: screen), display: true) // Unlike `animate: true`, does not block the app.
            }
    }

    func toggle(byClick: Bool = false) {
        if state.shown { return hide(returningFocus: true) }
        // Pressing the mouse on the menu bar icon takes the focus away, which already hides the panel. However long the
        // button is held, releasing it must not open the panel again.
        let pressed = byClick ? CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDown) + 0.1 : 0
        if let hiddenAt, hiddenAt.duration(to: .now) < .seconds(max(0.3, min(pressed, 60))) { return }
        show()
    }

    private func open(_ chat: Chat) {
        guard let session = chat.session else { return }
        hide(returningFocus: false)
        ChatOpener.open(session)
    }

    private func handle(_ event: NSEvent) -> Bool {
        let chats = monitor.chats.filter { $0.link != nil }, current = chats.firstIndex { $0.id == state.selected }
        switch (Int(event.keyCode), Shortcut.modifiers(event.modifierFlags)) {
        case (kVK_DownArrow, 0): select(chats, current.map { min($0 + 1, chats.count - 1) } ?? 0)
        case (kVK_UpArrow, 0): select(chats, current.map { max($0 - 1, 0) } ?? chats.count - 1)
        case (kVK_Return, 0), (kVK_ANSI_KeypadEnter, 0): current.map { open(chats[$0]) }
        case (kVK_ANSI_W, cmdKey): hide(returningFocus: true)
        default: return false
        }
        return true
    }

    private func select(_ chats: [Chat], _ index: Int) {
        guard chats.indices.contains(index) else { return }
        state.selectedByKeys = true
        withAnimation(.easeOut(duration: 0.12)) { state.selected = chats[index].id }
    }

    private func show() {
        monitor.refreshCloud()
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main else { return }
        let front = NSWorkspace.shared.frontmostApplication
        previousApp = front == .current ? nil : front
        panel.setFrame(frame(on: screen), display: true)
        panel.makeKeyAndOrderFront(nil)
        // An active app gets the hand cursor and the highlight for certain; Esc gives the focus back.
        NSApplication.shared.activate()
        withAnimation(.spring(duration: 0.38, bounce: 0.12)) { state.shown = true }
        log.notice("shown: \(self.monitor.chats.count) chats, key \(self.panel.isKeyWindow)")
    }

    private func hide(returningFocus: Bool) {
        guard state.shown else { return }
        hiddenAt = .now
        withAnimation(.easeIn(duration: 0.2)) { state.shown = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [self] in
            if !state.shown { panel.orderOut(nil) }
        }
        if returningFocus { previousApp?.activate() }
        previousApp = nil
        log.notice("hidden")
    }

    func windowDidResignKey(_ notification: Notification) { hide(returningFocus: false) }

    private func frame(on screen: NSScreen) -> NSRect {
        let space = screen.visibleFrame, margin = PanelView.margin
        let height = min(PanelView.height(chats: monitor.chats.count, failure: monitor.failure != nil) + margin * 2, space.height)
        let width = PanelView.width + margin * 2
        return NSRect(x: space.maxX - width + margin / 2, y: space.maxY - height + margin / 2, width: width, height: height)
    }
}

enum ChatOpener {
    @MainActor static func open(_ session: String) {
        guard Chat.isAppSession(session) || Chat.isCloudSession(session),
              let url = URL(string: "claude://claude.ai/epitaxy/\(session)") else { return }
        NSWorkspace.shared.open(url)
    }
}
