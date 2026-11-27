import Foundation
import os
import ServiceManagement

/// Manager for handling launch at login functionality
class LaunchAtLoginManager {
    static let shared = LaunchAtLoginManager()

    private init() {}

    /// Check if app is set to launch at login
    var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    /// Enable or disable launch at login
    func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            Logger.app.error("Failed to \(enabled ? "enable" : "disable") launch at login: \(error)")
        }
    }

    /// Called at launch. After settings were carried over from an older bundle ID, the login item
    /// still belongs to the old app, so register this one; otherwise show what the system really does.
    func reconcile(afterMigration migrated: Bool) {
        if migrated && SettingsManager.shared.settings.launchAtStartup {
            setEnabled(true)
        }
        syncWithSystemState()
    }

    /// Sync the setting with the actual system state
    func syncWithSystemState() {
        let isSystemEnabled = SMAppService.mainApp.status == .enabled
        if SettingsManager.shared.settings.launchAtStartup != isSystemEnabled {
            SettingsManager.shared.settings.launchAtStartup = isSystemEnabled
        }
    }
}
