import AppKit

/// macOS reserves some key combinations for its own screenshot tool. With Accessibility, ZeonShot's
/// event tap sees those presses first; without it, macOS wins while its shortcuts are enabled in
/// System Settings › Keyboard › Keyboard Shortcuts › Screenshots. This only reads those settings.
enum SystemShortcutConflicts {
    /// IDs in `com.apple.symbolichotkeys` and the key combination each one uses
    private static let screenshotShortcuts: [(id: Int, keyCode: UInt16, modifiers: NSEvent.ModifierFlags)] = [
        (28, 20, [.command, .shift]),            // ⌘⇧3 save picture of screen
        (29, 20, [.command, .shift, .control]),  // ⌃⌘⇧3 copy picture of screen
        (30, 21, [.command, .shift]),            // ⌘⇧4 save picture of selected area
        (31, 21, [.command, .shift, .control]),  // ⌃⌘⇧4 copy picture of selected area
        (184, 23, [.command, .shift])            // ⌘⇧5 screenshot and recording options
    ]

    /// Hotkeys that macOS will take before ZeonShot gets them.
    /// - Parameter symbolicHotkeys: the `AppleSymbolicHotKeys` dictionary; a missing entry means
    ///   the shortcut is on (macOS's default).
    static func conflicts(in hotkeys: [Hotkey], symbolicHotkeys: [String: Any]?) -> [Hotkey] {
        hotkeys.filter { hotkey in
            screenshotShortcuts.contains { shortcut in
                guard shortcut.keyCode == hotkey.keyCode, shortcut.modifiers == hotkey.modifierFlags else { return false }
                let entry = symbolicHotkeys?[String(shortcut.id)] as? [String: Any]
                return (entry?["enabled"] as? Bool) ?? true
            }
        }
    }

    /// Conflicts that actually stop a shortcut from reaching ZeonShot right now
    static func current(for settings: HotkeySettings) -> [Hotkey] {
        guard !HotkeyManager.shared.canOverrideSystemShortcuts else { return [] }
        let symbolic = UserDefaults(suiteName: "com.apple.symbolichotkeys")?.dictionary(forKey: "AppleSymbolicHotKeys")
        return conflicts(in: [settings.areaCapture, settings.windowCapture, settings.fullscreenCapture], symbolicHotkeys: symbolic)
    }

    static func openKeyboardShortcutSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}

extension HotkeySettings {
    /// ⌥⇧3/4/5: same keys as macOS's shortcuts, without competing with them
    static var optionShift: HotkeySettings {
        let optionShift = NSEvent.ModifierFlags([.option, .shift]).rawValue
        return HotkeySettings(
            areaCapture: Hotkey(keyCode: 21, modifiers: optionShift, key: "4"),
            windowCapture: Hotkey(keyCode: 23, modifiers: optionShift, key: "5"),
            fullscreenCapture: Hotkey(keyCode: 20, modifiers: optionShift, key: "3")
        )
    }
}
