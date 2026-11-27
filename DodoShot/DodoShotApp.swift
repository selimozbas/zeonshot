import SwiftUI
import os
import AppKit

@main
struct DodoShotApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings {
            SettingsView()
        }
    }
}

class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSPopoverDelegate {
    /// SwiftUI's delegate adaptor means `NSApp.delegate` isn't this object, so expose it directly
    private(set) static weak var current: AppDelegate?

    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var captureService: ScreenCaptureService!
    private var hotkeyManager: HotkeyManager!
    private var settingsWindow: NSWindow?
    private var permissionMonitorTask: Task<Void, Never>?
    private var actionsAfterPopoverClose: [() -> Void] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.current = self

        // Unit tests are hosted in the app; don't show onboarding or install event taps under them
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }

        // Initialize services
        captureService = ScreenCaptureService.shared
        hotkeyManager = HotkeyManager.shared

        // Set activation policy based on user preference
        let showInDock = SettingsManager.shared.settings.showInDock
        NSApp.setActivationPolicy(showInDock ? .regular : .accessory)

        // Setup menu bar
        setupMenuBar()

        // Show permission onboarding if needed, then register hotkeys
        PermissionOnboardingWindowController.shared.showIfNeeded { [weak self] in
            self?.checkPermissionsAndRegisterHotkeys()
            self?.startPermissionMonitoring()

            // Show welcome HUD with shortcuts after permissions are set up
            WelcomeHUDWindowController.shared.showIfNeeded()
        }
    }

    private func checkPermissionsAndRegisterHotkeys() {
        let permissionManager = PermissionManager.shared
        permissionManager.checkPermissions()

        // Try to register hotkeys directly using AXIsProcessTrusted
        // This is more reliable than the cached isAccessibilityGranted value
        if AXIsProcessTrusted() {
            hotkeyManager.registerHotkeys()
        } else if permissionManager.isAccessibilityGranted {
            hotkeyManager.registerHotkeys()
        }
    }

    private func startPermissionMonitoring() {
        // Check every 5 seconds if permissions changed.
        // Uses ScreenCaptureKit which provides accurate real-time status
        // without triggering the persistent screen recording indicator.
        // Don't stop polling — macOS can revoke permissions at any time
        // (e.g. after app updates with ad-hoc signing), and
        // CGPreflightScreenCaptureAccess caches stale results per-process.
        permissionMonitorTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                PermissionManager.shared.checkPermissions()

                // Register hotkeys once accessibility is granted
                if AXIsProcessTrusted() {
                    self?.hotkeyManager.registerHotkeys()
                }
            }
        }
    }

    // MARK: - File Opening

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            if url.pathExtension.lowercased() == "dodo" {
                openDodoProject(at: url)
            }
        }
    }

    private func openDodoProject(at url: URL) {
        do {
            let project = try DodoShotProject.load(from: url)
            if let screenshot = project.toScreenshot() {
                // Screenshot stores image as Data internally, so no deep copy needed
                AnnotationEditorWindowController.shared.showEditor(for: screenshot) { updatedScreenshot in
                    var updatedProject = project
                    updatedProject.annotations = updatedScreenshot.annotations
                    updatedProject.cropRect = updatedScreenshot.cropRect
                    updatedProject.annotationCanvasSize = updatedScreenshot.annotationCanvasSize
                    updatedProject.modifiedAt = Date()
                    do {
                        try updatedProject.save(to: url)
                        return true
                    } catch {
                        NSAlert.presentWarning("Failed to save project", message: error.localizedDescription)
                        return false
                    }
                }
            }
        } catch {
            Logger.app.error("Failed to open project: \(error)")
            NSAlert.presentWarning("Failed to open project", message: error.localizedDescription)
        }
    }

    /// Launching the app again while it runs (Finder, Spotlight, Dock) would otherwise do
    /// nothing visible for a menu bar app, which looks like it quit.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            showMainUI()
        }
        return true
    }

    private func showMainUI() {
        // The menu bar item can be hidden (macOS menu bar settings, or behind the notch)
        if let window = statusItem.button?.window, window.occlusionState.contains(.visible) {
            NSApp.activate()
            if !popover.isShown {
                togglePopover()
            }
        } else {
            openSettingsWindow()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Menu bar app should stay running even when all windows are closed
        return false
    }

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        if let button = statusItem.button {
            let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
            if let image = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: "DodoShot")?.withSymbolConfiguration(config) {
                image.isTemplate = true
                button.image = image
            }
            button.action = #selector(handleStatusItemClick)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        // Create popover
        popover = NSPopover()
        popover.contentSize = NSSize(width: 300, height: 400)
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        popover.contentViewController = NSHostingController(rootView: MenuBarView())

        statusItem.menu = nil // We'll show it manually on right-click
    }

    @objc private func handleStatusItemClick() {
        guard let event = NSApp.currentEvent else { return }

        if event.type == .rightMouseUp {
            // Show context menu on right-click
            showContextMenu()
        } else {
            // Show popover on left-click
            togglePopover()
        }
    }

    private func showContextMenu() {
        let menu = NSMenu()

        // Appearance submenu
        let appearanceMenu = NSMenu()
        let darkItem = NSMenuItem(title: "Dark", action: #selector(setDarkMode), keyEquivalent: "")
        let lightItem = NSMenuItem(title: "Light", action: #selector(setLightMode), keyEquivalent: "")
        let systemItem = NSMenuItem(title: "System", action: #selector(setSystemMode), keyEquivalent: "")

        darkItem.target = self
        lightItem.target = self
        systemItem.target = self

        // Mark current mode
        updateAppearanceMenuItems(darkItem: darkItem, lightItem: lightItem, systemItem: systemItem)

        appearanceMenu.addItem(darkItem)
        appearanceMenu.addItem(lightItem)
        appearanceMenu.addItem(systemItem)

        let appearanceMenuItem = NSMenuItem(title: "Appearance", action: nil, keyEquivalent: "")
        appearanceMenuItem.submenu = appearanceMenu

        menu.addItem(appearanceMenuItem)
        menu.addItem(NSMenuItem.separator())

        let settingsItem = NSMenuItem(title: "Settings...", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(title: "Quit DodoShot", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    private func updateAppearanceMenuItems(darkItem: NSMenuItem, lightItem: NSMenuItem, systemItem: NSMenuItem) {
        let currentMode = SettingsManager.shared.settings.appearanceMode
        darkItem.state = currentMode == .dark ? .on : .off
        lightItem.state = currentMode == .light ? .on : .off
        systemItem.state = currentMode == .system ? .on : .off
    }

    @objc private func setDarkMode() {
        SettingsManager.shared.settings.appearanceMode = .dark
    }

    @objc private func setLightMode() {
        SettingsManager.shared.settings.appearanceMode = .light
    }

    @objc private func setSystemMode() {
        SettingsManager.shared.settings.appearanceMode = .system
    }

    @objc private func openSettings() {
        openSettingsWindow()
    }

    /// Public method to open settings window from anywhere
    @objc func openSettingsWindow() {
        // Close popover if open
        if popover.isShown {
            popover.performClose(nil)
        }

        // Create or show settings window
        if settingsWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 520, height: 420),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            window.title = "DodoShot Settings"
            window.center()
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SettingsView())
            // Ensure the window joins the active Space and floats above other
            // apps. As an accessory (LSUIElement) app we can't reliably pull a
            // plain window to the front, so it would otherwise open hidden
            // behind everything — appearing as "nothing happens" on click.
            window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            window.center()
            settingsWindow = window
        }

        // An accessory app cannot reliably foreground a window with
        // makeKeyAndOrderFront alone. Briefly become a regular app so we own
        // the foreground, bring the window forward, then restore the policy.
        let restorePolicy = NSApp.activationPolicy()
        if restorePolicy != .regular {
            NSApp.setActivationPolicy(.regular)
        }

        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
        settingsWindow?.orderFrontRegardless()

        // Restore the original activation policy once the window is up so the
        // app stays a menu-bar item (no Dock icon) when not configured to show one.
        if restorePolicy != .regular {
            Task { [weak self] in
                guard self?.settingsWindow != nil else { return }
                NSApp.setActivationPolicy(restorePolicy)
            }
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }

        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    @objc func closePopover() {
        popover.performClose(nil)
    }

    /// Runs `action` once the menu popover has finished closing, so it never shows up in a capture.
    func closePopover(then action: @escaping () -> Void) {
        guard popover.isShown else {
            action()
            return
        }
        actionsAfterPopoverClose.append(action)
        popover.performClose(nil)
    }

    func popoverDidClose(_ notification: Notification) {
        let actions = actionsAfterPopoverClose
        actionsAfterPopoverClose = []
        actions.forEach { $0() }
    }
}

// MARK: - Appearance Extension for Views
extension View {
    func applyAppTheme() -> some View {
        self.preferredColorScheme(SettingsManager.shared.settings.appearanceMode.colorScheme)
    }
}

extension AppearanceMode {
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}
