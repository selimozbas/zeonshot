import AppKit
import Testing
@testable import DodoShot

struct ShortcutConflictTests {
    private let defaults = HotkeySettings.default
    private var all: [Hotkey] { [defaults.areaCapture, defaults.windowCapture, defaults.fullscreenCapture] }

    @Test func defaultShortcutsConflictWhenMacOSShortcutsAreOn() {
        // A missing entry means macOS's own default, which is enabled
        #expect(SystemShortcutConflicts.conflicts(in: all, symbolicHotkeys: nil).count == 3)
        #expect(SystemShortcutConflicts.conflicts(in: all, symbolicHotkeys: ["30": ["enabled": true]]).count == 3)
    }

    @Test func noConflictOnceMacOSShortcutsAreTurnedOff() {
        let off: [String: Any] = ["28": ["enabled": false], "30": ["enabled": false], "184": ["enabled": false]]
        #expect(SystemShortcutConflicts.conflicts(in: all, symbolicHotkeys: off).isEmpty)

        let onlyAreaOn: [String: Any] = ["28": ["enabled": false], "30": ["enabled": true], "184": ["enabled": false]]
        #expect(SystemShortcutConflicts.conflicts(in: all, symbolicHotkeys: onlyAreaOn) == [defaults.areaCapture])
    }

    @Test func optionShiftAlternativesDoNotConflict() {
        let alternatives = HotkeySettings.optionShift
        let hotkeys = [alternatives.areaCapture, alternatives.windowCapture, alternatives.fullscreenCapture]
        #expect(SystemShortcutConflicts.conflicts(in: hotkeys, symbolicHotkeys: nil).isEmpty)
        #expect(alternatives.areaCapture.displayString == "⌥⇧4")
    }
}
