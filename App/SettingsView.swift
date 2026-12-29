import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @ObservedObject var monitor: Monitor
    @ObservedObject var shortcut: ShortcutSetting
    @State private var atLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let failure = monitor.failure {
                Text("The widget did not get its data: \(failure)").foregroundStyle(.red)
            } else {
                Text("The widget is getting data: \(Format.chats(monitor.chats.count))").font(.headline)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("1. Open Notification Center: swipe left with two fingers from the right edge of the trackpad.")
                Text("2. At the bottom, click “Edit Widgets”.")
                Text("3. Find “Claude Chats” and drag the size you want under your notifications.")
            }
            .fixedSize(horizontal: false, vertical: true)
            shortcutRow
            Toggle("Open at login", isOn: $atLogin)
                .onChange(of: atLogin) { _, on in setLogin(on) }
                // It can also be switched in System Settings.
                .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
                    atLogin = SMAppService.mainApp.status == .enabled
                }
            if let loginError { Text(loginError).foregroundStyle(.red) }
            HStack {
                Text("You can close this window: the app keeps running in the background.").foregroundStyle(.secondary)
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    private var shortcutRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("Quick panel:")
                Button { shortcut.recording ? shortcut.cancelRecording() : shortcut.startRecording() } label: {
                    Text(shortcutLabel).foregroundStyle(shortcut.recording ? Color.accentColor : .primary).frame(minWidth: 130)
                }
                .accessibilityLabel(Text("Quick panel:"))
                .accessibilityValue(shortcutLabel)
                if !shortcut.recording, shortcut.current != .standard {
                    Button("Reset to \(Shortcut.standard.name)") { shortcut.choose(.standard) }.buttonStyle(.link)
                }
            }
            Group {
                if let problem = shortcut.problem {
                    Text(problem).foregroundStyle(.red)
                } else if shortcut.recording {
                    Text("Esc cancels, ⌫ removes the shortcut.").foregroundStyle(.secondary)
                } else {
                    Text("Clicking the spark in the menu bar opens the panel too.").foregroundStyle(.secondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var shortcutLabel: String {
        if shortcut.recording { return shortcut.held.isEmpty ? String(localized: "Press the keys…") : shortcut.held + "…" }
        return shortcut.current?.name ?? String(localized: "None")
    }

    private func setLogin(_ on: Bool) {
        guard on != (SMAppService.mainApp.status == .enabled) else { return }
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = error.localizedDescription
            atLogin = SMAppService.mainApp.status == .enabled
        }
    }
}
