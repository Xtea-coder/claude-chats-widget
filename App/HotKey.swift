import Carbon.HIToolbox

/// A system-wide shortcut. Unlike watching the keyboard, this needs no Accessibility permission.
@MainActor
final class HotKey {
    private static var action: (() -> Void)?
    private var reference: EventHotKeyRef?

    /// Nil when the system refuses the combination.
    init?(key: Int, modifiers: Int, action: @escaping () -> Void) {
        Self.action = action
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let installed = InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { HotKey.action?() } }
            return noErr
        }, 1, &event, nil, nil)
        let id = EventHotKeyID(signature: OSType(0x43434854), id: 1)
        guard installed == noErr,
              RegisterEventHotKey(UInt32(key), UInt32(modifiers), id, GetApplicationEventTarget(), 0, &reference) == noErr
        else { return nil }
    }
}
