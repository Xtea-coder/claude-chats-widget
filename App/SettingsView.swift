import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @ObservedObject var monitor: Monitor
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
            Text("Quick panel: press ⌃⌥C or click the spark in the menu bar.")
            Toggle("Open at login", isOn: $atLogin)
                .onChange(of: atLogin) { _, on in setLogin(on) }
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
