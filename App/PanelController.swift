import AppKit
import Combine
import os
import SwiftUI

@MainActor
private final class PanelState: ObservableObject {
    @Published var shown = false
}

private struct PanelHost: View {
    @ObservedObject var monitor: Monitor
    @ObservedObject var state: PanelState
    let open: (Chat) -> Void
    var body: some View {
        PanelView(chats: monitor.chats, failure: monitor.failure, shown: state.shown, open: open)
    }
}

private final class ChatsPanel: NSPanel {
    var onCancel: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

/// The panel that slides out at the right edge of the screen the mouse is on.
@MainActor
final class PanelController: NSObject, NSWindowDelegate {
    private let monitor: Monitor
    private let state = PanelState()
    private let panel = ChatsPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    private let log = Logger(subsystem: "io.github.xtea-coder.claudechats", category: "panel")
    private var previousApp: NSRunningApplication?
    private var hiddenAt = Date.distantPast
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
        panel.contentView = NSHostingView(rootView: PanelHost(monitor: monitor, state: state) { [weak self] chat in
            self?.hide(returningFocus: false)
            chat.appSession.map(ChatOpener.open)
        })
        resizing = monitor.$chats.map(\.count).removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] count in
            guard let self, state.shown, let screen = panel.screen else { return }
            panel.setFrame(frame(on: screen, chats: count), display: true, animate: true)
        }
    }

    func toggle() {
        if state.shown {
            hide(returningFocus: true)
        } else if Date.now.timeIntervalSince(hiddenAt) > 0.3 {
            // A click on the menu bar icon first takes the focus away, which already hides the panel.
            show()
        }
    }

    private func show() {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }
        let front = NSWorkspace.shared.frontmostApplication
        previousApp = front == .current ? nil : front
        panel.setFrame(frame(on: screen, chats: monitor.chats.count), display: true)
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

    private func frame(on screen: NSScreen, chats: Int) -> NSRect {
        let space = screen.visibleFrame, margin = PanelView.margin
        let height = min(PanelView.height(chats: chats) + margin * 2, space.height)
        let width = PanelView.width + margin * 2
        return NSRect(x: space.maxX - width + margin / 2, y: space.maxY - height + margin / 2, width: width, height: height)
    }
}

enum ChatOpener {
    @MainActor static func open(_ session: String) {
        guard session.wholeMatch(of: /local_[0-9a-f-]{36}/) != nil,
              let url = URL(string: "claude://claude.ai/epitaxy/\(session)") else { return }
        NSWorkspace.shared.open(url)
    }
}
