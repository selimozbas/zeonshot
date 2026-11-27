import Foundation
import Observation
import AppKit
import ScreenCaptureKit

/// Tracks the one permission DodoShot needs: Screen Recording. Global shortcuts are system hot keys
/// and need no permission.
@Observable
final class PermissionManager {
    static let shared = PermissionManager()

    var isScreenRecordingGranted: Bool = false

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
