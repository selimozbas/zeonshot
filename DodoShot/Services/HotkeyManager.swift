import Foundation
import os
import Carbon
import AppKit

/// Global capture shortcuts registered with the system hot key service (`RegisterEventHotKey`).
/// Unlike a keyboard event tap this needs no Accessibility permission and keeps working while
/// another app holds Secure Keyboard Entry (password fields, some terminals and browsers).
final class HotkeyManager {
    static let shared = HotkeyManager()

    private static let signature: OSType = 0x444F444F // "DODO"

    private var bindings: [(hotkey: Hotkey, captureType: CaptureType)] = []
    private var registered: [EventHotKeyRef] = []
    private var handlerRef: EventHandlerRef?
    private var isStarted = false

    /// Set while the user records a new shortcut, so pressing the old one is recorded instead of
    /// starting a capture.
    var isSuspended = false {
        didSet {
            guard isSuspended != oldValue else { return }
            isSuspended ? unregisterAll() : registerAll()
        }
    }

    private init() {}

    /// Starts listening for the configured shortcuts. Safe to call repeatedly.
    func registerHotkeys() {
        guard !isStarted else { return }
        isStarted = true
        installHandler()
        registerAll()
    }

    func updateBindings(_ hotkeys: HotkeySettings) {
        bindings = [
            (hotkeys.areaCapture, .area),
            (hotkeys.windowCapture, .window),
            (hotkeys.fullscreenCapture, .fullscreen)
        ]
        guard isStarted, !isSuspended else { return }
        unregisterAll()
        registerAll()
    }

    func unregisterHotkeys() {
        unregisterAll()
        isStarted = false
    }

    // MARK: - Carbon

    private func installHandler() {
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
        guard isStarted else { return }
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
        guard !isSuspended, bindings.indices.contains(Int(id)) else { return }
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
