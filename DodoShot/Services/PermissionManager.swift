import Foundation
import Observation
import AppKit
import ScreenCaptureKit

/// Tracks Screen Recording, which DodoShot needs, and Accessibility, which is optional: it lets the
/// keyboard event tap take ⌘⇧3/4/5 ahead of macOS's own screenshot shortcuts.
@Observable
final class PermissionManager {
    static let shared = PermissionManager()

    var isScreenRecordingGranted: Bool = false
    var isAccessibilityGranted: Bool = AXIsProcessTrusted()

    private var monitorTask: Task<Void, Never>?

    private init() {
        // Clean up flags from versions that also asked for Accessibility
        UserDefaults.standard.removeObject(forKey: "accessibilityBypassed")
        checkPermissions()
    }

    // MARK: - Public Methods

    /// Starts a check and returns immediately; observers see the result when it arrives
    func checkPermissions() {
        Task { await refreshScreenRecordingPermission() }
    }

    /// SCShareableContent reports the current permission accurately, unlike
    /// CGPreflightScreenCaptureAccess, which caches its answer for the life of the process.
    func refreshScreenRecordingPermission() async {
        // Only the permission matters here; the content itself is discarded
        let hasAccess = (try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)) != nil
        if isScreenRecordingGranted != hasAccess {
            isScreenRecordingGranted = hasAccess
        }
        refreshAccessibility()
    }

    func refreshAccessibility() {
        let trusted = AXIsProcessTrusted()
        if isAccessibilityGranted != trusted {
            isAccessibilityGranted = trusted
        }
        if trusted {
            HotkeyManager.shared.installEventTapIfPossible()
        }
    }

    /// Shows the system prompt that leads to Privacy & Security › Accessibility
    func requestAccessibilityPermission() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    /// Opens Privacy & Security › Screen Recording and shows the system prompt
    func requestScreenRecordingPermission() {
        // URL scheme rather than AppleScript, which would need the apple-events entitlement
        if let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
        CGRequestScreenCaptureAccess()
    }

    func startMonitoring() {
        monitorTask?.cancel()
        monitorTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                await self?.refreshScreenRecordingPermission()
            }
        }
    }

    func stopMonitoring() {
        monitorTask?.cancel()
        monitorTask = nil
    }

    var allPermissionsGranted: Bool {
        isScreenRecordingGranted
    }
}
