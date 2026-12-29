import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @ObservedObject var monitor: Monitor
    @State private var atLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let failure = monitor.failure {
                Text("Не удалось передать данные виджету: \(failure)").foregroundStyle(.red)
            } else {
                Text("Виджет получает данные: \(Format.chats(monitor.chats.count))").font(.headline)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("1. Откройте Центр уведомлений: свайп двумя пальцами от правого края трекпада.")
                Text("2. Внизу нажмите «Изменить виджеты».")
                Text("3. Найдите «Чаты Claude» и перетащите нужный размер под уведомления.")
            }
            .fixedSize(horizontal: false, vertical: true)
            Toggle("Запускать при входе в систему", isOn: $atLogin)
                .onChange(of: atLogin) { _, on in setLogin(on) }
            if let loginError { Text(loginError).foregroundStyle(.red) }
            HStack {
                Text("Окно можно закрыть: приложение продолжит работать в фоне.").foregroundStyle(.secondary)
                Spacer()
                Button("Завершить") { NSApplication.shared.terminate(nil) }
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
