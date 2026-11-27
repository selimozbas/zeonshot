import AppKit
import Carbon
import Testing
@testable import DodoShot

struct HotkeyTests {
    private let areaHotkey = HotkeySettings.default.areaCapture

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
