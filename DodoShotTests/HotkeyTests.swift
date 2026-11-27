import AppKit
import Testing
@testable import DodoShot

struct HotkeyTests {
    private let areaHotkey = HotkeySettings.default.areaCapture

    @Test func matchesExactModifierSet() {
        #expect(areaHotkey.matches(keyCode: 21, flags: [.maskCommand, .maskShift]))
    }

    @Test func ignoresNonModifierFlags() {
        // Caps Lock and the numeric-pad bit must not stop a shortcut from firing
        #expect(areaHotkey.matches(keyCode: 21, flags: [.maskCommand, .maskShift, .maskAlphaShift, .maskNumericPad]))
    }

    @Test func rejectsExtraOrMissingModifiers() {
        #expect(!areaHotkey.matches(keyCode: 21, flags: [.maskCommand]))
        #expect(!areaHotkey.matches(keyCode: 21, flags: [.maskCommand, .maskShift, .maskAlternate]))
    }

    @Test func rejectsOtherKeys() {
        #expect(!areaHotkey.matches(keyCode: 20, flags: [.maskCommand, .maskShift]))
    }

    @Test func displayStringUsesStandardModifierOrder() {
        let hotkey = Hotkey(
            keyCode: 1,
            modifiers: NSEvent.ModifierFlags([.command, .shift, .option, .control]).rawValue,
            key: "S"
        )

        #expect(hotkey.displayString == "⌃⌥⇧⌘S")
        #expect(areaHotkey.displayString == "⇧⌘4")
    }
}
