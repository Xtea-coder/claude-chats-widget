import AppKit
import Carbon.HIToolbox
import os

/// A key and its modifiers, both as Carbon numbers.
struct Shortcut: Equatable {
    var key: Int
    var modifiers: Int

    static let standard = Shortcut(key: kVK_ANSI_C, modifiers: controlKey | optionKey)

    init(key: Int, modifiers: Int) {
        self.key = key
        self.modifiers = modifiers
    }

    /// Nil when the saved numbers are not a shortcut this app would have saved.
    init?(saved: [Int]) {
        guard saved.count == 2, (0...127).contains(saved[0]), (0...0xFFFF).contains(saved[1]) else { return nil }
        self.init(key: saved[0], modifiers: saved[1])
        guard modifiers & ~Self.symbols.reduce(0, { $0 | $1.1 }) == 0, isSafe else { return nil }
    }

    private static let symbols: [(NSEvent.ModifierFlags, Int, String)] = [
        (.control, controlKey, "⌃"), (.option, optionKey, "⌥"), (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘"),
    ]
    private static let functionKeys = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    ]
    private static let namedKeys = [
        kVK_Return: "↩", kVK_ANSI_KeypadEnter: "⌤", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_Escape: "⎋",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
    ]

    static func modifiers(_ flags: NSEvent.ModifierFlags) -> Int {
        symbols.reduce(0) { flags.contains($1.0) ? $0 | $1.1 : $0 }
    }

    static func name(modifiers: Int) -> String {
        symbols.filter { modifiers & $0.1 != 0 }.map(\.2).joined()
    }

    @MainActor var name: String { Self.name(modifiers: modifiers) + keyName }

    @MainActor private var keyName: String {
        if key == kVK_Space { return String(localized: "Space") }
        if let name = Self.namedKeys[key] { return name }
        if let number = Self.functionKeys.firstIndex(of: key) { return "F\(number + 1)" }
        // The letter printed on the key, also while a Russian layout is on.
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return "#\(key)" }
        let layout = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        var dead: UInt32 = 0, length = 0, characters = [UniChar](repeating: 0, count: 4)
        let status = layout.withUnsafeBytes {
            UCKeyTranslate($0.bindMemory(to: UCKeyboardLayout.self).baseAddress!, UInt16(key), UInt16(kUCKeyActionDisplay), 0,
                           UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &length, &characters)
        }
        let name = String(utf16CodeUnits: characters, count: length).trimmingCharacters(in: .controlCharacters.union(.whitespaces))
        return status == noErr && !name.isEmpty ? name.uppercased() : "#\(key)"
    }

    /// One modifier is not enough: taking ⌘C or ⌃C away from every app would break copying and the terminal.
    var isSafe: Bool {
        Self.functionKeys.contains(key) || Self.symbols.filter { modifiers & $0.1 != 0 }.count >= 2
    }

    /// Whether macOS itself uses it, such as ⇧⌘4 for screenshots. Nothing tells about the shortcuts of other apps.
    var isTakenBySystem: Bool {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let shortcuts = list?.takeRetainedValue() as? [[String: Any]] else { return false }
        let fn = Int(kEventKeyModifierFnMask)
        // These keys carry the fn flag by themselves; for the others it means a different shortcut, with 🌐.
        let impliesFn = Self.functionKeys.contains(key) || Self.namedKeys[key] != nil
        return shortcuts.contains {
            guard $0[kHISymbolicHotKeyEnabled] as? Bool == true, $0[kHISymbolicHotKeyCode] as? Int == key,
                  let used = $0[kHISymbolicHotKeyModifiers] as? Int else { return false }
            return (impliesFn ? used & ~fn : used) == modifiers
        }
    }
}

/// The shortcut of the quick panel: remembers it, registers it and records a new one.
@MainActor
final class ShortcutSetting: ObservableObject {
    /// Nil when the user removed the shortcut.
    @Published private(set) var current: Shortcut?
    @Published private(set) var recording = false
    /// The modifiers held down while recording.
    @Published private(set) var held = ""
    @Published private(set) var problem: String?

    private static let key = "panelShortcut"
    private let defaults: UserDefaults
    private let hotKey: HotKey
    private let log = Logger(subsystem: "io.github.xtea-coder.claudechats", category: "shortcut")
    private var monitor: Any?
    private var resigning: NSObjectProtocol?

    init(defaults: UserDefaults = .standard, action: @escaping () -> Void) {
        self.defaults = defaults
        hotKey = HotKey(action: action)
        let saved = defaults.array(forKey: Self.key) as? [Int]
        current = saved == [] ? nil : saved.flatMap(Shortcut.init(saved:)) ?? .standard
        registerCurrent()
    }

    func startRecording() {
        guard !recording else { return }
        // Otherwise pressing the present shortcut would open the panel instead of being recorded.
        hotKey.unregister()
        recording = true
        held = ""
        problem = nil
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) ?? false } ? nil : event
        }
        resigning = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.cancelRecording() }
        }
    }

    func cancelRecording() {
        guard recording else { return }
        endRecording()
        registerCurrent()
    }

    /// Saves and registers the shortcut, or says in `problem` why not. Nil removes it.
    func choose(_ shortcut: Shortcut?) {
        if let shortcut {
            guard shortcut.isSafe else {
                problem = String(localized: "Use at least two of ⌃ ⌥ ⇧ ⌘, or a key from F1 to F20.")
                return
            }
            guard !shortcut.isTakenBySystem else {
                problem = String(localized: "macOS already uses \(shortcut.name). Choose another shortcut.")
                return
            }
            guard hotKey.register(shortcut) else {
                problem = String(localized: "macOS did not accept \(shortcut.name). Choose another shortcut.")
                if !recording { registerCurrent(keepingProblem: true) }
                return
            }
        } else {
            hotKey.unregister()
        }
        current = shortcut
        if shortcut == .standard {
            defaults.removeObject(forKey: Self.key)
        } else {
            defaults.set(shortcut.map { [$0.key, $0.modifiers] } ?? [], forKey: Self.key)
        }
        endRecording()
        log.notice("shortcut set: \(shortcut?.name ?? "none", privacy: .public)")
    }

    /// True when the event was for the recording and must not reach the window.
    private func handle(_ event: NSEvent) -> Bool {
        let modifiers = Shortcut.modifiers(event.modifierFlags)
        guard event.type == .keyDown else {
            held = Shortcut.name(modifiers: modifiers)
            return false
        }
        guard !event.isARepeat else { return true }
        switch (Int(event.keyCode), modifiers) {
        case (kVK_Escape, 0): cancelRecording()
        case (kVK_Delete, 0), (kVK_ForwardDelete, 0): choose(nil)
        case let (key, modifiers): choose(Shortcut(key: key, modifiers: modifiers))
        }
        return true
    }

    private func endRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let resigning { NotificationCenter.default.removeObserver(resigning) }
        monitor = nil
        resigning = nil
        recording = false
        held = ""
        problem = nil
    }

    private func registerCurrent(keepingProblem: Bool = false) {
        guard let current, !hotKey.register(current) else { return }
        log.error("shortcut refused: \(current.name, privacy: .public)")
        if !keepingProblem { problem = String(localized: "macOS did not accept \(current.name). Choose another shortcut.") }
    }
}
