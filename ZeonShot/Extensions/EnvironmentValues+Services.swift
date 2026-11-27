import SwiftUI

// Views read services from the environment instead of reaching for `.shared` directly, so
// previews and tests can inject their own instances. The defaults are the app-wide singletons,
// which keeps every AppKit-hosted root (NSHostingView) working without extra setup.
extension EnvironmentValues {
    @Entry var settingsManager: SettingsManager = .shared
    @Entry var captureService: ScreenCaptureService = .shared
    @Entry var permissionManager: PermissionManager = .shared
}
