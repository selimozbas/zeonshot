import AppKit
import Carbon
import Testing
@testable import ZeonShot

struct HotkeyTests {
    private let areaHotkey = HotkeySettings.default.areaCapture

    @Test func eventTapMatchesExactModifierSet() {
        let flags = HotkeyManager.modifierFlags(from: [.maskCommand, .maskShift])
        #expect(HotkeyManager.matches(areaHotkey, keyCode: 21, modifiers: flags))
        #expect(!HotkeyManager.matches(areaHotkey, keyCode: 20, modifiers: flags))
    }

    @Test func eventTapIgnoresCapsLockButNotExtraModifiers() {
        // Caps Lock and the numeric-pad bit must not stop a shortcut from firing
        let withCapsLock = HotkeyManager.modifierFlags(from: [.maskCommand, .maskShift, .maskAlphaShift, .maskNumericPad])
        #expect(HotkeyManager.matches(areaHotkey, keyCode: 21, modifiers: withCapsLock))

        let withOption = HotkeyManager.modifierFlags(from: [.maskCommand, .maskShift, .maskAlternate])
        #expect(!HotkeyManager.matches(areaHotkey, keyCode: 21, modifiers: withOption))
    }

    @Test func carbonModifiersMatchTheRecordedFlags() {
        #expect(HotkeyManager.carbonModifiers(areaHotkey.modifierFlags) == UInt32(cmdKey | shiftKey))
        #expect(HotkeyManager.carbonModifiers(HotkeySettings.optionShift.areaCapture.modifierFlags) == UInt32(optionKey | shiftKey))
        #expect(HotkeyManager.carbonModifiers([.control]) == UInt32(controlKey))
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
