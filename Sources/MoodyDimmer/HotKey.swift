import AppKit
import Carbon.HIToolbox

/// A keyboard shortcut: virtual key code plus Carbon modifier flags, and how to show it.
struct Shortcut: Equatable {
    var keyCode: UInt32
    var modifiers: UInt32      // Carbon flags: cmdKey, optionKey, controlKey, shiftKey
    var display: String        // e.g. "⌃⌥⌘D"

    /// ⌃⌥⌘D: free in macOS and common apps (⌥⌘D, for example, hides the Dock).
    static let `default` = Shortcut(keyCode: UInt32(kVK_ANSI_D),
                                    modifiers: UInt32(controlKey | optionKey | cmdKey), display: "⌃⌥⌘D")

    /// Builds a shortcut from a key press; nil when it has too few of ⌘, ⌥ and ⌃. The shortcut is global and wins
    /// over every app, so a letter, digit, symbol, Space or arrow needs two of them: with ⌘ alone it would take an
    /// app command (⌘W, ⌘S…) away from every app, with ⌥ alone a typed character (⌥E, ⌥A…). An F-key needs one.
    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let modifiers = [NSEvent.ModifierFlags.command, .control, .option].filter { flags.contains($0) }.count
        guard modifiers >= (Shortcut.isFunctionKey(event.keyCode) ? 1 : 2) else { return nil }
        var carbon: UInt32 = 0, symbols = ""
        if flags.contains(.control) { carbon |= UInt32(controlKey); symbols += "⌃" }
        if flags.contains(.option) { carbon |= UInt32(optionKey); symbols += "⌥" }
        if flags.contains(.shift) { carbon |= UInt32(shiftKey); symbols += "⇧" }
        if flags.contains(.command) { carbon |= UInt32(cmdKey); symbols += "⌘" }
        let key = Shortcut.keyName(event)
        guard !key.isEmpty else { return nil }
        self.init(keyCode: UInt32(event.keyCode), modifiers: carbon, display: symbols + key)
    }

    init(keyCode: UInt32, modifiers: UInt32, display: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.display = display
    }

    private static func keyName(_ event: NSEvent) -> String {
        switch Int(event.keyCode) {
        case kVK_Space: return "Space"
        case kVK_Return: return "↩"
        case kVK_Tab: return "⇥"
        case kVK_Delete: return "⌫"
        case kVK_ForwardDelete: return "⌦"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        case kVK_Home: return "↖"
        case kVK_End: return "↘"
        case kVK_PageUp: return "⇞"
        case kVK_PageDown: return "⇟"
        case kVK_ANSI_KeypadEnter: return "⌤"
        case kVK_ANSI_KeypadClear: return "⌧"
        case kVK_Help: return "Help"
        default: break
        }
        if let f = functionKeyNames[Int(event.keyCode)] { return f }
        // The remaining keys without a visible character give a control or private use one: no name, so the shortcut
        // isn't taken rather than shown without its key.
        let name = latinName(keyCode: event.keyCode) ?? (event.charactersIgnoringModifiers ?? "").uppercased()
        return name.unicodeScalars.allSatisfy(isVisible) ? name : ""
    }

    private static func isVisible(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .control, .format, .privateUse, .unassigned: false
        default: true
        }
    }

    private static func isFunctionKey(_ keyCode: UInt16) -> Bool { functionKeyNames[Int(keyCode)] != nil }

    private static let functionKeyNames: [Int: String] = [
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18",
        kVK_F19: "F19", kVK_F20: "F20",
    ]

    /// The key's label in an ASCII-capable layout, so ⌃⌥⌘D shows as "D" even with a Cyrillic layout active.
    private static func latinName(keyCode: UInt16) -> String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        var deadKeys: UInt32 = 0, length = 0
        var chars = [UniChar](repeating: 0, count: 4)
        let status = data.withUnsafeBytes { buf -> OSStatus in
            UCKeyTranslate(buf.bindMemory(to: UCKeyboardLayout.self).baseAddress, keyCode, UInt16(kUCKeyActionDisplay),
                           0, UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeys, 4, &length, &chars)
        }
        guard status == noErr, length > 0 else { return nil }
        let s = String(utf16CodeUnits: chars, count: length).uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? nil : s
    }
}

/// System-wide hotkey through the Carbon hotkey API: works in any app and needs no permission.
///
/// Carbon doesn't tell when another app or macOS already uses the same combination: registering it succeeds, and the
/// presses go elsewhere. macOS's own shortcuts (Spotlight, Mission Control, screenshots…) can be checked through
/// its list of symbolic hotkeys, so those are caught (`isTakenBySystem`); other apps' can't be.
final class HotKey {
    var onPress: (() -> Void)?
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?

    /// Registers the shortcut in place of the current one; false when it couldn't be (nil: none, which is fine).
    @discardableResult
    func register(_ shortcut: Shortcut?) -> Bool {
        unregister()
        guard let shortcut else { return true }
        if handler == nil {
            var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let me = Unmanaged.passUnretained(self).toOpaque()
            InstallEventHandler(GetApplicationEventTarget(), { _, _, data in
                guard let data else { return noErr }
                Unmanaged<HotKey>.fromOpaque(data).takeUnretainedValue().onPress?()
                return noErr
            }, 1, &type, me, &handler)
        }
        let id = EventHotKeyID(signature: OSType(0x5044_494D), id: 1)  // "PDIM"
        let status = RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, id, GetApplicationEventTarget(), 0, &ref)
        guard status == noErr else {
            log.error("couldn't register hotkey \(shortcut.display, privacy: .public): \(status)")
            ref = nil
            return false
        }
        return true
    }

    /// One of macOS's own shortcuts that's turned on (System Settings → Keyboard → Keyboard Shortcuts) uses the
    /// same keys: macOS would get the presses instead.
    static func isTakenBySystem(_ shortcut: Shortcut) -> Bool {
        var array: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&array) == noErr,
              let list = array?.takeRetainedValue() as? [[String: Any]] else { return false }
        let mask = UInt32(cmdKey | optionKey | controlKey | shiftKey)
        return list.contains { hotKey in
            (hotKey[kHISymbolicHotKeyEnabled as String] as? Bool) == true
                && (hotKey[kHISymbolicHotKeyCode as String] as? NSNumber)?.uint32Value == shortcut.keyCode
                && ((hotKey[kHISymbolicHotKeyModifiers as String] as? NSNumber)?.uint32Value ?? 0) & mask
                    == shortcut.modifiers & mask
        }
    }

    /// Whether the shortcut can be registered: it's registered on its own and taken back at once, without touching
    /// the current one. Used to check a new shortcut while recording, when no shortcut is registered.
    func canRegister(_ shortcut: Shortcut) -> Bool {
        var probe: EventHotKeyRef?
        let id = EventHotKeyID(signature: OSType(0x5044_494D), id: 2)
        let status = RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, id, GetApplicationEventTarget(), 0, &probe)
        if let probe { UnregisterEventHotKey(probe) }
        if status != noErr { log.error("hotkey \(shortcut.display, privacy: .public) can't be registered: \(status)") }
        return status == noErr
    }

    func unregister() {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
    }
}
