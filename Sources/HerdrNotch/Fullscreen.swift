import AppKit

// Private SkyLight calls, the same ones yabai and Hammerspoon use. They need no permission.
@_silgen_name("_CGSDefaultConnection") private func _CGSDefaultConnection() -> Int32
@_silgen_name("CGSCopyManagedDisplaySpaces") private func CGSCopyManagedDisplaySpaces(_ cid: Int32) -> CFArray

enum Fullscreen {
    /// True when the display's current space is a fullscreen app's space (type 4). The front app does not tell:
    /// a swipe to a fullscreen space leaves the app you came from in front.
    static func current(in displays: [[String: Any]], display: String) -> Bool {
        // With "Displays have separate Spaces" off, the one entry is called "Main", not the display's UUID.
        let d = displays.first { ($0["Display Identifier"] as? String) == display } ?? displays.first
        return ((d?["Current Space"] as? [String: Any])?["type"] as? Int) == 4
    }

    static func on(_ screen: NSScreen) -> Bool {
        guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue(),
              let displays = CGSCopyManagedDisplaySpaces(_CGSDefaultConnection()) as? [[String: Any]]
        else { return false }
        return current(in: displays, display: CFUUIDCreateString(nil, uuid) as String)
    }
}
