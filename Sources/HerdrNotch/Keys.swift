import AppKit
import Carbon.HIToolbox

// The global hotkey that opens the panel, and the keys that work while it is open.

enum Keys {
    enum Action: Equatable { case up, down, open, close, pick(Int), toggleView }

    /// Control+Option+N. Carbon hotkeys need no Accessibility permission, unlike a global key monitor.
    static let hotkey = (code: UInt32(kVK_ANSI_N), modifiers: UInt32(controlKey | optionKey))

    static func action(chars: String, keyCode: UInt16, control: Bool) -> Action? {
        switch Int(keyCode) {
        case kVK_DownArrow: return .down
        case kVK_UpArrow: return .up
        case kVK_Return, kVK_ANSI_KeypadEnter: return .open
        case kVK_Escape: return .close
        case kVK_Tab: return .toggleView
        case kVK_ANSI_N where control: return .down
        case kVK_ANSI_P where control: return .up
        case kVK_ANSI_J where !control: return .down
        case kVK_ANSI_K where !control: return .up
        default:
            // The character, not the key code: the digit keys have scattered codes, and the keypad has its own.
            guard !control, let n = Int(chars), (1...9).contains(n) else { return nil }
            return .pick(n)
        }
    }

    private static var handler: (() -> Void)?

    /// Calls `pressed` on the main thread each time the hotkey goes down.
    static func register(_ pressed: @escaping () -> Void) {
        handler = pressed
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            Keys.handler?()
            return noErr
        }, 1, &type, nil, nil)
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: OSType(0x4844_4E54), id: 1)   // "HDNT"
        RegisterEventHotKey(hotkey.code, hotkey.modifiers, id, GetApplicationEventTarget(), 0, &ref)
    }
}
