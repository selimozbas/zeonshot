import Foundation
import os
import Carbon
import AppKit

/// Global capture shortcuts, delivered two ways:
///
/// 1. A keyboard event tap (needs Accessibility). It sees key presses before macOS's own
///    shortcuts, so ⌘⇧3/4/5 reach DodoShot without changing System Settings. It goes blind while
///    another app holds Secure Keyboard Entry (password fields, some browsers and terminals).
/// 2. System hot keys (`RegisterEventHotKey`, no permission). They keep working under Secure
///    Keyboard Entry but can't take a combination macOS itself has enabled.
///
/// When the tap handles a press it swallows it, so a shortcut never fires twice.
final class HotkeyManager {
    static let shared = HotkeyManager()

    private static let signature: OSType = 0x444F444F // "DODO"

    private var bindings: [(hotkey: Hotkey, captureType: CaptureType)] = []
    private var registered: [EventHotKeyRef] = []
    private var handlerRef: EventHandlerRef?
    private var eventTap: CFMachPort?
    private var isStarted = false

    /// While set, a new shortcut is being recorded: presses go here instead of starting a capture
    /// (and, through the tap, never reach macOS's screenshot tool either).
    var recorder: ((Hotkey) -> Void)? {
        didSet {
            guard (recorder == nil) != (oldValue == nil) else { return }
            recorder == nil ? registerAll() : unregisterAll()
        }
    }

    /// True when the event tap is installed, i.e. DodoShot can use shortcuts macOS also claims
    var canOverrideSystemShortcuts: Bool { eventTap != nil }

    private init() {}

    /// Starts listening for the configured shortcuts. Safe to call repeatedly.
    func registerHotkeys() {
        if !isStarted {
            isStarted = true
            installHotKeyHandler()
            registerAll()
        }
        installEventTapIfPossible()
    }

    /// Installs the event tap once Accessibility is granted; called again when permissions change.
    func installEventTapIfPossible() {
        guard isStarted, eventTap == nil, AXIsProcessTrusted() else { return }

        let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(1 << CGEventType.keyDown.rawValue),
            callback: { _, type, event, _ -> Unmanaged<CGEvent>? in
                let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
                let flags = event.flags
                let label = NSEvent(cgEvent: event)?.characters(byApplyingModifiers: [])
                // The tap's run loop source is on the main run loop
                let consumed = MainActor.assumeIsolated {
                    HotkeyManager.shared.handleTapEvent(type: type, keyCode: keyCode, flags: flags, label: label)
                }
                return consumed ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: nil
        )
        guard let tap else {
            Logger.hotkeys.error("Could not create keyboard event tap")
            return
        }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        eventTap = tap
    }

    func updateBindings(_ hotkeys: HotkeySettings) {
        bindings = [
            (hotkeys.areaCapture, .area),
            (hotkeys.windowCapture, .window),
            (hotkeys.fullscreenCapture, .fullscreen)
        ]
        guard isStarted, recorder == nil else { return }
        unregisterAll()
        registerAll()
    }

    // MARK: - Event tap

    /// Returns true when the press was handled and must not reach other apps or macOS.
    private func handleTapEvent(type: CGEventType, keyCode: Int64, flags: CGEventFlags, label: String?) -> Bool {
        // macOS disables a tap whose callback is slow or after user input; turn it back on
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let eventTap { CGEvent.tapEnable(tap: eventTap, enable: true) }
            return false
        }
        guard type == .keyDown else { return false }

        let modifiers = Self.modifierFlags(from: flags)
        if let recorder {
            // Plain keys (Escape, letters) go on to the recorder's own handling
            guard !modifiers.subtracting(.shift).isEmpty, let key = label?.uppercased(), !key.isEmpty else { return false }
            recorder(Hotkey(keyCode: UInt16(keyCode), modifiers: modifiers.rawValue, key: key))
            return true
        }

        guard let binding = bindings.first(where: { Self.matches($0.hotkey, keyCode: keyCode, modifiers: modifiers) }) else {
            return false
        }
        // Defer so the tap callback returns immediately
        Task { ScreenCaptureService.shared.startCapture(type: binding.captureType) }
        return true
    }

    static func modifierFlags(from flags: CGEventFlags) -> NSEvent.ModifierFlags {
        var modifiers: NSEvent.ModifierFlags = []
        if flags.contains(.maskCommand) { modifiers.insert(.command) }
        if flags.contains(.maskShift) { modifiers.insert(.shift) }
        if flags.contains(.maskAlternate) { modifiers.insert(.option) }
        if flags.contains(.maskControl) { modifiers.insert(.control) }
        return modifiers
    }

    static func matches(_ hotkey: Hotkey, keyCode: Int64, modifiers: NSEvent.ModifierFlags) -> Bool {
        Int64(hotkey.keyCode) == keyCode && hotkey.modifierFlags == modifiers
    }

    // MARK: - System hot keys

    private func installHotKeyHandler() {
        guard handlerRef == nil else { return }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            guard status == noErr, hotKeyID.signature == HotkeyManager.signature else { return OSStatus(eventNotHandledErr) }
            // Carbon delivers hot key events on the main thread
            MainActor.assumeIsolated {
                HotkeyManager.shared.handleHotKey(id: hotKeyID.id)
            }
            return noErr
        }, 1, &eventType, nil, &handlerRef)

        if status != noErr {
            Logger.hotkeys.error("Could not install hot key handler: \(status)")
        }
    }

    private func registerAll() {
        guard isStarted, recorder == nil else { return }
        for (index, binding) in bindings.enumerated() {
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(
                UInt32(binding.hotkey.keyCode),
                Self.carbonModifiers(binding.hotkey.modifierFlags),
                EventHotKeyID(signature: Self.signature, id: UInt32(index)),
                GetApplicationEventTarget(),
                0,
                &ref
            )
            if status == noErr, let ref {
                registered.append(ref)
            } else {
                // Usually means another app already registered the same combination
                Logger.hotkeys.error("Could not register \(binding.hotkey.displayString, privacy: .public): \(status)")
            }
        }
    }

    private func unregisterAll() {
        registered.forEach { UnregisterEventHotKey($0) }
        registered.removeAll()
    }

    private func handleHotKey(id: UInt32) {
        guard recorder == nil, bindings.indices.contains(Int(id)) else { return }
        ScreenCaptureService.shared.startCapture(type: bindings[Int(id)].captureType)
    }

    static func carbonModifiers(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        var modifiers: UInt32 = 0
        if flags.contains(.command) { modifiers |= UInt32(cmdKey) }
        if flags.contains(.shift) { modifiers |= UInt32(shiftKey) }
        if flags.contains(.option) { modifiers |= UInt32(optionKey) }
        if flags.contains(.control) { modifiers |= UInt32(controlKey) }
        return modifiers
    }
}
