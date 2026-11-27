import Foundation
import os
import Observation
import AppKit
import ScreenCaptureKit

/// Manager for handling Screen Recording and Accessibility permissions
@Observable
final class PermissionManager {
    static let shared = PermissionManager()

    /// Whether screen recording permission is granted
    var isScreenRecordingGranted: Bool = false

    /// Whether accessibility permission is granted
    var isAccessibilityGranted: Bool = false

    /// Timer for checking permission status
    private var monitorTask: Task<Void, Never>?

    /// Flag to prevent repeated screen recording checks while system dialog is open
    private var isCheckingScreenRecording: Bool = false

    /// Runtime-only bypass for accessibility (not persisted across launches)
    private var accessibilityBypassed: Bool = false

    private init() {
        // Clean up stale bypass flag from older versions
        UserDefaults.standard.removeObject(forKey: "accessibilityBypassed")
        checkPermissions()
        // Don't auto-start monitoring - let the UI start it when needed
    }

    // MARK: - Public Methods

    /// Check all permissions
    func checkPermissions() {
        checkScreenRecordingPermission()
        checkAccessibilityPermission()
    }

    /// Check screen recording permission using ScreenCaptureKit.
    /// SCShareableContent provides accurate, real-time permission status
    /// unlike CGPreflightScreenCaptureAccess which caches per-process.
    func checkScreenRecordingPermission() {
        Task {
            // Only the permission matters here; the content itself is discarded
            let hasAccess = (try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)) != nil
            if isScreenRecordingGranted != hasAccess {
                isScreenRecordingGranted = hasAccess
            }
        }
    }

    /// Check accessibility permission
    func checkAccessibilityPermission() {
        let trusted = AXIsProcessTrusted()

        // Also check with options for more detailed info
        let options = ["AXTrustedCheckOptionPrompt": false] as CFDictionary
        let trustedWithOptions = AXIsProcessTrustedWithOptions(options)

        Logger.permissions.debug("AXIsProcessTrusted: \(trusted), with options: \(trustedWithOptions)")

        // Use the result from AXIsProcessTrustedWithOptions as it's more reliable
        var finalResult = trusted || trustedWithOptions

        // Ad-hoc signed apps can't be reliably detected by AXIsProcessTrusted
        // even when the user has enabled them in System Settings. Allow bypass.
        if !finalResult && accessibilityBypassed {
            finalResult = true
        }

        Task { [weak self] in
            if self?.isAccessibilityGranted != finalResult {
                Logger.permissions.info("Accessibility changed to \(finalResult)")
                self?.isAccessibilityGranted = finalResult
            }
        }
    }

    /// Bypass accessibility check (ad-hoc signed apps can't be reliably detected)
    func bypassAccessibility() {
        accessibilityBypassed = true
        isAccessibilityGranted = true
    }

    /// Request screen recording permission
    func requestScreenRecordingPermission() {
        // Open System Settings to Screen & System Audio Recording via URL scheme.
        // This doesn't require the apple-events entitlement (unlike AppleScript).
        if let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }

        // Also trigger the system prompt
        CGRequestScreenCaptureAccess()
    }

    /// Reset bypass flag and re-prompt for accessibility
    func resetAndRequestAccessibility() {
        accessibilityBypassed = false

        // Note: tccutil reset requires admin privileges on macOS Sonoma+ and
        // silently fails without them, so we skip it and just re-prompt.
        requestAccessibilityPermission()
    }

    /// Request accessibility permission
    @discardableResult
    func requestAccessibilityPermission() -> Bool {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        let trusted = AXIsProcessTrustedWithOptions(options)
        Task { [weak self] in
            self?.isAccessibilityGranted = trusted
        }
        return trusted
    }

    /// Open Screen Recording settings
    func openScreenRecordingSettings() {
        requestScreenRecordingPermission()
    }

    /// Trigger the screen recording system prompt
    func triggerScreenRecordingPrompt() {
        CGRequestScreenCaptureAccess()
    }

    /// Open Accessibility settings in Privacy & Security
    func openAccessibilitySettings() {
        // System Settings doesn't reliably navigate between Privacy sub-panes
        // when already open (e.g. stuck on Screen Recording from step 1).
        // Kill it first, then reopen at the Accessibility pane.
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences")
            .forEach { $0.terminate() }

        Task {
            try? await Task.sleep(for: .seconds(0.8))
            if let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    /// Show app in Finder (for drag and drop to settings)
    func showAppInFinder() {
        let bundleURL = Bundle.main.bundleURL
        NSWorkspace.shared.selectFile(bundleURL.path, inFileViewerRootedAtPath: bundleURL.deletingLastPathComponent().path)
    }

    /// Restart the app
    func restartApp() {
        // The path is passed as an argument, never spliced into the script text
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 0.5; open \"$1\"", "sh", Bundle.main.bundlePath]
        do {
            try task.run()
        } catch {
            // Quitting now would leave the app closed with nothing to reopen it
            Logger.permissions.error("Could not schedule relaunch: \(error)")
            return
        }

        NSApp.terminate(nil)
    }

    /// Start monitoring for permission changes
    func startMonitoring() {
        monitorTask?.cancel()
        monitorTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                self?.checkPermissions()
            }
        }
    }

    /// Stop monitoring
    func stopMonitoring() {
        monitorTask?.cancel()
        monitorTask = nil
    }

    /// Whether all required permissions are granted
    var allPermissionsGranted: Bool {
        isScreenRecordingGranted && isAccessibilityGranted
    }
}
