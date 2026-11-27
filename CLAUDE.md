# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Build & Run

Open in Xcode and build with ⌘R:
```bash
open ZeonShot.xcodeproj
```

Command-line build:
```bash
xcodebuild -project ZeonShot.xcodeproj -scheme ZeonShot -configuration Debug build
```

Release for distribution outside the App Store (Developer ID signed, notarized, stapled; writes `release/ZeonShot-<version>.dmg` and `.zip`):
```bash
scripts/release.sh
```
Needs the one-time notary profile: `xcrun notarytool store-credentials DodoShotNotary --apple-id <apple-id> --team-id 8SRW3TAJYW`. The Developer ID certificate is cloud-managed, so signing only works through `xcodebuild -exportArchive -allowProvisioningUpdates`, not plain `codesign`.

**IMPORTANT:** Always reset permissions when deploying a new build to test the onboarding flow:
```bash
tccutil reset ScreenCapture com.selimozbas.zeonshot
tccutil reset Accessibility com.selimozbas.zeonshot
```

Run the unit tests (Swift Testing, hosted in the app; `AppDelegate` skips its setup when `XCTestConfigurationFilePath` is set):
```bash
xcodebuild test -project ZeonShot.xcodeproj -scheme ZeonShot -destination 'platform=macOS'
```

Requires Xcode 26+, macOS 26.0+. The project builds in Swift 6 language mode with Swift 6.2 approachable concurrency and **default actor isolation = MainActor**: everything is main-actor unless marked `nonisolated`; CPU/network work that must leave the main actor is a `@concurrent` function (see `OCRService`, `LLMService`).

## Architecture

Native macOS menu bar app built with SwiftUI + AppKit. Runs as a menu bar item (NSStatusItem) with left-click popover and right-click context menu. Uses `NSApplicationDelegateAdaptor` in `ZeonShotApp.swift` to bridge SwiftUI app lifecycle with AppKit window management.

### Singleton services (all use `static let shared`)

- **ScreenCaptureService** — Central capture orchestrator. Manages area/window/fullscreen/scrolling/OCR/timed captures. Creates overlay windows per-screen, captures via ScreenCaptureKit (`ScreenCapturer` wraps `SCScreenshotManager`), and routes completed captures to the annotation editor.
- **SettingsManager** — Persists `AppSettings` to UserDefaults as JSON. Settings auto-save on `didSet` and auto-apply appearance mode.
- **HotkeyManager** — Global shortcuts, two layers. With Accessibility, a keyboard event tap sees presses before macOS, so ⌘⇧3/4/5 work without changing System Settings; it swallows what it handles. Always, Carbon `RegisterEventHotKey` (no permission) is registered as a fallback that keeps working while another app holds Secure Keyboard Entry (the tap goes blind then) but can't take combinations macOS has enabled. `SystemShortcutConflicts` reports a conflict only when the tap isn't available.
- **FloatingWindowService** — Manages pinned always-on-top screenshot windows with opacity/click-through controls.
- **PermissionManager** — Screen Recording (required) and Accessibility (optional, for the event tap; setup offers it only when macOS's shortcuts would otherwise win).
- **ScrollingCaptureService** — Auto-scrolls a window and stitches captures.
- **OCRService** — Text extraction using Apple Vision framework (on-device, no API key).
- **LLMService** — Optional AI descriptions via Anthropic or OpenAI API.

### Window controllers (singleton pattern)

- **AnnotationEditorWindowController** — Opens annotation editor for a screenshot. Entry point after every capture completes. Defined in `AnnotationEditorView.swift`.
- **PermissionOnboardingWindowController** — First-launch permission request flow. Defined in `PermissionView.swift`.

### Key design decisions

- **Screenshot stores image as `Data` (PNG bytes), not `NSImage`** — This is a struct (value type) that avoids use-after-free crashes. Each access to `Screenshot.image` returns a fresh `NSImage`. No `deepCopy()` needed.
- **Capture flow:** `ScreenCaptureService.completeCapture()` converts to PNG data once, then passes raw data (not NSImage references) to the editor via `openEditorDirectly()`.
- **Coordinate systems:** Area/OCR/fullscreen capture the whole display through an `SCContentFilter` at its pixel density and crop the overlay-local rect (top-left origin, points), so no global-coordinate conversion is needed for multi-monitor. Retina scaling: always use point sizes (not pixel sizes) when creating `NSImage` from `CGImage`.
- **API keys** live in the Keychain (`KeychainStore` in `SettingsManager.swift`), never in the UserDefaults JSON.
- **Hotkeys** are stored as key code + modifiers (`Hotkey`) and registered by `HotkeyManager`; Settings records them live (hot keys are unregistered while recording).
- **One drawing path for preview and export:** `AnnotationDrawer` draws annotations for both the editor canvas and `AnnotationRenderer`, so what the user sees is what gets saved. Never add type-specific drawing to only one of them.
- **Redaction burns real pixels:** blur/pixelate run Core Image on the screenshot (`Redactor`); solid styles are opaque fills; if processing fails the area is covered in black (fail closed). OCR and AI description read the rendered (redacted) image, never the original.
- **Annotation coordinates** are canvas points (top-left origin). `Screenshot.annotationCanvasSize` records the canvas size they were drawn at, and the editor rescales on resize. Crop is stored normalized (0...1). Project files (`.zeon`, version 2) keep the original image, so the editor warns before saving a project that hides information.
- **Undo/redo** stores whole snapshots (`EditorHistory`); bursts of changes settle into one step after 400 ms.
- **CaptureWindow** (subclass of NSWindow) — Intercepts ESC key at three levels (`keyDown`, `cancelOperation`, `performKeyEquivalent`) to prevent app termination during capture.

### File format

`.zeon` project files (and DodoShot's `.dodo`, same format) are JSON-encoded `ZeonShotProject` structs containing PNG image data + annotations. Backward-compatible decoding uses `decodeIfPresent` with defaults for newer fields.

## Required macOS permissions

- **Screen Recording** (`ScreenCapture`) — For ScreenCaptureKit
- **Accessibility** (optional) — Lets the event tap take ⌘⇧3/4/5 ahead of macOS's screenshot shortcuts

Onboarding polls every second until Screen Recording is granted; after that the app re-checks every 5 seconds, since macOS can revoke it.

## Code conventions

- Swift API Design Guidelines, SwiftUI for all views
- Don't add `@MainActor` (it's the default). Observable state uses `@Observable`, not `ObservableObject`
- SwiftUI views get services from the environment (`@Environment(\.settingsManager)`, `\.captureService`, `\.permissionManager`, defined in `Extensions/EnvironmentValues+Services.swift`); use `Bindable(settingsManager)` for bindings. AppKit controllers are the composition root and may use `.shared`
- Structured concurrency instead of `DispatchQueue`, `Timer` and completion handlers. Don't sleep to wait for UI: react to the event (e.g. `AppDelegate.closePopover(then:)`), filter our own windows out of captures instead of hiding them, and tie timed UI (HUD auto-hide) to the view with `.task(id:)`
- Don't swallow errors with `try?` unless failure is an expected outcome; log via `Logger` and tell the user with `NSAlert.presentWarning` (sheet on the frontmost window) rather than `runModal()`
- Exported images are drawn by `AnnotationRenderer` (pure, tested), not inside the editor view
- Logging through the `Logger` categories in `Extensions/Logger+ZeonShot.swift`, never `print`/`NSLog`
- UI strings live in `Resources/Localizable.xcstrings` (String Catalog, 5 languages); keys are read via `"key".localized` / `L10n`
- Draw offscreen images with `NSImage.rendered(size:scale:)` (`Extensions/NSImage+Rendering.swift`), not `lockFocus()`
- MARK comments for section organization
- Bundle ID: `com.selimozbas.zeonshot`. ZeonShot is based on DodoApps/dodoshot (bundle ID `com.dodoshot.app`) and was published as DodoShot with `com.selimozbas.dodoshot` before 2.5.0; settings are migrated once from those domains (`SettingsManager.legacyDomains`). Keep the `DodoShotSettings` defaults key and the `DodoShotNotary` notary profile name: renaming them would lose users' settings and the stored notarization credentials.
