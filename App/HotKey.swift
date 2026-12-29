import Carbon.HIToolbox

/// A system-wide shortcut. Unlike watching the keyboard, this needs no Accessibility permission.
@MainActor
final class HotKey {
    private static var action: (() -> Void)?
    private var reference: EventHotKeyRef?
    private let installed: Bool

    init(action: @escaping () -> Void) {
        Self.action = action
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        installed = InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { HotKey.action?() } }
            return noErr
        }, 1, &event, nil, nil) == noErr
    }

    /// Replaces the previous shortcut. False when the system refuses the new one.
    func register(_ shortcut: Shortcut) -> Bool {
        unregister()
        let id = EventHotKeyID(signature: OSType(0x43434854), id: 1)
        return installed && RegisterEventHotKey(UInt32(shortcut.key), UInt32(shortcut.modifiers), id,
                                                GetApplicationEventTarget(), 0, &reference) == noErr
    }

    func unregister() {
        if let reference { UnregisterEventHotKey(reference) }
        reference = nil
    }
}
