import Foundation
import os
import Carbon
import AppKit

class HotkeyManager {
    static let shared = HotkeyManager()

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    /// Read from the event tap callback, which runs on the main run loop.
    private(set) var bindings: [(Hotkey, CaptureType)] = []
    /// Set while the user records a new shortcut so the old one doesn't fire a capture.
    var isSuspended = false

    private init() {}

    func updateBindings(_ hotkeys: HotkeySettings) {
        bindings = [
            (hotkeys.areaCapture, .area),
            (hotkeys.windowCapture, .window),
            (hotkeys.fullscreenCapture, .fullscreen)
        ]
    }

    func registerHotkeys() {
        // Check accessibility permissions without prompting
        // The prompt should only be shown from the permission UI, not here
        let trusted = AXIsProcessTrusted()

        if !trusted {
            Logger.hotkeys.info("Accessibility permission required for global hotkeys")
            return
        }

        // Already registered, don't register again
        if eventTap != nil {
            return
        }

        // Create event tap for key combinations
        let eventMask = (1 << CGEventType.keyDown.rawValue)

        eventTap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(eventMask),
            callback: { _, type, event, _ -> Unmanaged<CGEvent>? in
                let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
                let flags = event.flags
                // The tap's run loop source is added to the main run loop in registerHotkeys()
                let consumed = MainActor.assumeIsolated {
                    HotkeyManager.shared.handle(type: type, keyCode: keyCode, flags: flags)
                }
                return consumed ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: nil
        )

        guard let eventTap = eventTap else {
            Logger.hotkeys.error("Failed to create event tap")
            return
        }

        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, eventTap, 0)
        CFRunLoopAddSource(CFRunLoopGetCurrent(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: eventTap, enable: true)
    }

    /// Returns true when the key press triggered a capture and must not reach other apps.
    private func handle(type: CGEventType, keyCode: Int64, flags: CGEventFlags) -> Bool {
        // macOS disables the tap if a callback is slow or on user input; re-enable it
        // or global hotkeys silently stop working until the app is restarted.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let eventTap {
                CGEvent.tapEnable(tap: eventTap, enable: true)
            }
            return false
        }

        guard type == .keyDown, !isSuspended else { return false }

        guard let captureType = bindings.first(where: { $0.0.matches(keyCode: keyCode, flags: flags) })?.1 else {
            return false
        }
        // Defer so the tap callback returns immediately
        Task {
            ScreenCaptureService.shared.startCapture(type: captureType)
        }
        return true
    }

    func unregisterHotkeys() {
        if let eventTap = eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: false)
        }
        if let runLoopSource = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetCurrent(), runLoopSource, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil
    }
}
