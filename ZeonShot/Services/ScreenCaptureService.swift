import Foundation
import os
import AppKit

@Observable
class ScreenCaptureService {
    static let shared = ScreenCaptureService()

    var recentCaptures: [Screenshot] = []
    var currentCapture: Screenshot?
    var isCapturing = false

    private var captureWindows: [NSWindow] = []

    private init() {}

    // MARK: - Public Methods

    func startCapture(type: CaptureType) {
        isCapturing = true

        switch type {
        case .area:
            startAreaCapture()
        case .window:
            startWindowCapture()
        case .fullscreen:
            captureFullscreen()
        }
    }

    func clearRecents() {
        recentCaptures.removeAll()
    }

    func startScrollingCapture() {
        isCapturing = true

        // Get windows using CGWindowList API (no permission dialog)
        let windows = WindowInfo.getVisibleWindows()

        if windows.isEmpty {
            Logger.capture.notice("No windows found for scrolling capture")
            isCapturing = false
            return
        }

        showWindowPickerForScrolling(windows: windows)
    }

    /// Show the timed capture modal for selecting delay
    func showTimedCaptureModal() {
        guard let screen = NSScreen.main else { return }

        let windowSize = NSSize(width: 280, height: 200)
        let windowOrigin = NSPoint(
            x: (screen.visibleFrame.width - windowSize.width) / 2 + screen.visibleFrame.origin.x,
            y: (screen.visibleFrame.height - windowSize.height) / 2 + screen.visibleFrame.origin.y
        )

        let window = NSWindow(
            contentRect: NSRect(origin: windowOrigin, size: windowSize),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )

        window.title = "Timed capture"
        window.level = .floating
        window.isReleasedWhenClosed = false

        let modalView = TimedCaptureModalView(
            onSelect: { [weak self] seconds in
                window.close()
                self?.startTimedCapture(delay: Double(seconds))
            },
            onCancel: {
                window.close()
            }
        )

        window.contentView = NSHostingView(rootView: modalView)
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    /// Start a timed fullscreen capture after a delay (useful for capturing menus/dropdowns)
    func startTimedCapture(delay: Double) {
        isCapturing = true

        // Capture when the countdown finishes, leaving its own window out of the shot
        showTimedCaptureCountdown(seconds: Int(delay)) { [weak self] countdownWindowID in
            self?.captureFullscreen(excludingWindowIDs: [countdownWindowID])
        }
    }

    private func showTimedCaptureCountdown(seconds: Int, onFinished: @escaping (CGWindowID) -> Void) {
        // Show a small floating countdown window
        guard let screen = NSScreen.main else { return }

        let windowSize = NSSize(width: 120, height: 120)
        let windowOrigin = NSPoint(
            x: (screen.visibleFrame.width - windowSize.width) / 2 + screen.visibleFrame.origin.x,
            y: (screen.visibleFrame.height - windowSize.height) / 2 + screen.visibleFrame.origin.y
        )

        let window = NSWindow(
            contentRect: NSRect(origin: windowOrigin, size: windowSize),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        window.level = .floating
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let countdownView = TimedCaptureCountdownView(seconds: seconds) {
            onFinished(CGWindowID(window.windowNumber))
            window.close()
        }

        window.contentView = NSHostingView(rootView: countdownView)
        window.orderFront(nil)
    }

    /// The capture we last put on the clipboard, and the pasteboard state right after
    @ObservationIgnored private var clipboardOwner: (id: UUID, changeCount: Int)?

    func copyToClipboard(_ screenshot: Screenshot) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([screenshot.image])
        clipboardOwner = (screenshot.id, pasteboard.changeCount)
    }

    /// True while the clipboard still holds this capture as we put it there
    func ownsClipboard(for id: UUID) -> Bool {
        guard let clipboardOwner else { return false }
        return clipboardOwner.id == id && clipboardOwner.changeCount == NSPasteboard.general.changeCount
    }

    /// Replaces our own clipboard image (e.g. with the redacted version); never touches content
    /// the user copied from somewhere else in the meantime.
    func replaceClipboardImage(with image: NSImage, for id: UUID) {
        guard ownsClipboard(for: id) else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([image])
        clipboardOwner = (id, pasteboard.changeCount)
    }

    /// Start OCR capture - select an area and extract text
    func startOCRCapture() {
        isCapturing = true

        guard let screen = NSScreen.main else {
            isCapturing = false
            return
        }

        let window = createCaptureOverlayWindow(for: screen)
        let contentView = AreaSelectionView(
            onComplete: { [weak self] rect in
                self?.captureAreaForOCR(rect: rect, screen: screen)
            },
            onCancel: { [weak self] in
                self?.cancelCapture()
            }
        )

        window.contentView = NSHostingView(rootView: contentView)
        window.makeKeyAndOrderFront(nil)
        captureWindows.append(window)
    }

    private func captureAreaForOCR(rect: CGRect, screen: NSScreen) {
        let overlayIDs = captureWindowIDs

        Task { [weak self] in
            guard let self else { return }

            guard let cgImage = await self.captureImage({ try await self.captureLocalRect(rect, on: screen, excluding: overlayIDs) }) else {
                self.isCapturing = false
                self.closeCaptureWindows()
                return
            }

            // Use rect.size (points) not cgImage size (pixels) for correct Retina display
            let nsImage = NSImage(cgImage: cgImage, size: rect.size)
            self.closeCaptureWindows()
            self.isCapturing = false

            do {
                let text = try await OCRService.shared.extractText(from: nsImage)
                OCRService.shared.copyToClipboard(text)
                self.showOCRResult(text: text)
            } catch {
                self.showOCRError(error: error)
            }
        }
    }

    private func showOCRResult(text: String) {
        guard let screen = NSScreen.main else { return }

        let windowSize = NSSize(width: 400, height: 300)
        let windowOrigin = NSPoint(
            x: (screen.visibleFrame.width - windowSize.width) / 2 + screen.visibleFrame.origin.x,
            y: (screen.visibleFrame.height - windowSize.height) / 2 + screen.visibleFrame.origin.y
        )

        let window = NSWindow(
            contentRect: NSRect(origin: windowOrigin, size: windowSize),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )

        window.title = "Extracted text"
        window.level = .floating
        window.isReleasedWhenClosed = false

        let resultView = OCRResultView(text: text) {
            window.close()
        }

        window.contentView = NSHostingView(rootView: resultView)
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    private func showOCRError(error: Error) {
        NSAlert.presentWarning("OCR failed", message: error.localizedDescription)
    }

    /// Saves the screenshot and tells the user when it fails. Returns the written file.
    @discardableResult
    func saveToFile(_ screenshot: Screenshot, url: URL? = nil) -> URL? {
        let saveURL = url ?? getDefaultSaveURL()
        let settings = SettingsManager.shared.settings

        do {
            try FileManager.default.createDirectory(
                at: saveURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let savedURL = try ImageFormatAnalyzer.shared.saveImage(
                screenshot.image,
                to: saveURL,
                format: settings.imageFormat,
                jpgQuality: settings.jpgQuality
            )
            Logger.capture.info("Screenshot saved to \(savedURL.path)")
            return savedURL
        } catch {
            NSAlert.presentWarning("Could not save screenshot", message: "\(saveURL.deletingLastPathComponent().path)\n\n\(error.localizedDescription)")
            return nil
        }
    }

    // MARK: - Area Capture

    private func startAreaCapture() {
        // Close any existing capture windows first
        closeCaptureWindows()

        // Get all screens for multi-monitor support
        let screens = NSScreen.screens

        // Create overlay windows for each screen
        for screen in screens {
            let window = createCaptureOverlayWindow(for: screen)
            let contentView = AreaSelectionView(
                onComplete: { [weak self] rect in
                    self?.captureArea(rect: rect, screen: screen)
                },
                onCancel: { [weak self] in
                    self?.cancelCapture()
                }
            )

            window.contentView = NSHostingView(rootView: contentView)
            window.makeKeyAndOrderFront(nil)
            captureWindows.append(window)
        }
    }

    private func createCaptureOverlayWindow(for screen: NSScreen) -> CaptureWindow {
        let window = CaptureWindow(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        window.level = .screenSaver
        window.isOpaque = false
        window.backgroundColor = .clear
        window.ignoresMouseEvents = false
        window.acceptsMouseMovedEvents = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isReleasedWhenClosed = false
        window.onEscape = { [weak self] in
            self?.cancelCapture()
        }

        return window
    }

    private func captureArea(rect: CGRect, screen: NSScreen) {
        let overlayIDs = captureWindowIDs

        Task { [weak self] in
            guard let self else { return }

            // Round the rect to integer values to avoid fractional pixel issues
            let roundedRect = CGRect(
                x: round(rect.origin.x),
                y: round(rect.origin.y),
                width: round(rect.width),
                height: round(rect.height)
            )

            guard let cgImage = await self.captureImage({ try await self.captureLocalRect(roundedRect, on: screen, excluding: overlayIDs) }) else {
                self.isCapturing = false
                self.closeCaptureWindows()
                return
            }

            // Create NSImage with the rounded rect size (in points)
            // The cgImage contains high-res pixels, NSImage size is in points
            let nsImage = NSImage(cgImage: cgImage, size: roundedRect.size)
            self.closeCaptureWindows()
            self.completeCapture(image: nsImage, type: .area)
        }
    }

    // MARK: - Window Capture

    private func startWindowCapture() {
        // Get windows using CGWindowList API (no permission dialog)
        let windows = WindowInfo.getVisibleWindows()

        if windows.isEmpty {
            Logger.capture.notice("No windows found for capture")
            isCapturing = false
            return
        }

        // Auto-capture the frontmost window (first in the list, excluding ZeonShot itself)
        if let frontmostWindow = windows.first(where: { $0.ownerName != "ZeonShot" }) {
            captureWindow(frontmostWindow)
        } else if let firstWindow = windows.first {
            // Fallback to first window if all are ZeonShot windows
            captureWindow(firstWindow)
        } else {
            isCapturing = false
        }
    }

    private func showWindowPicker(windows: [WindowInfo]) {
        guard let screen = NSScreen.main else { return }

        let window = createCaptureOverlayWindow(for: screen)
        let contentView = WindowSelectionView(
            windows: windows,
            onSelect: { [weak self] selectedWindow in
                self?.captureWindow(selectedWindow)
            },
            onCancel: { [weak self] in
                self?.cancelCapture()
            }
        )

        window.contentView = NSHostingView(rootView: contentView)
        window.makeKeyAndOrderFront(nil)
        captureWindows.append(window)
    }

    private func captureWindow(_ windowInfo: WindowInfo) {
        closeCaptureWindows()

        Task {
            guard let cgImage = await captureImage({ try await ScreenCapturer.capture(windowID: windowInfo.windowID) }) else {
                isCapturing = false
                return
            }

            // Use windowInfo.frame.size (points) not cgImage size (pixels) for correct Retina display
            let nsImage = NSImage(cgImage: cgImage, size: windowInfo.frame.size)
            completeCapture(image: nsImage, type: .window)
        }
    }

    // MARK: - Scrolling Capture

    private func showWindowPickerForScrolling(windows: [WindowInfo]) {
        guard let screen = NSScreen.main else { return }

        let window = createCaptureOverlayWindow(for: screen)
        let contentView = WindowSelectionView(
            windows: windows,
            onSelect: { [weak self] selectedWindow in
                self?.startScrollingCaptureForWindow(selectedWindow)
            },
            onCancel: { [weak self] in
                self?.cancelCapture()
            },
            title: "Select window for scrolling capture"
        )

        window.contentView = NSHostingView(rootView: contentView)
        window.makeKeyAndOrderFront(nil)
        captureWindows.append(window)
    }

    private func startScrollingCaptureForWindow(_ windowInfo: WindowInfo) {
        closeCaptureWindows()

        ScrollingCaptureService.shared.startScrollingCapture(for: windowInfo) { [weak self] image in
            guard let self = self, let image = image else {
                self?.isCapturing = false
                return
            }

            self.completeCapture(image: image, type: .fullscreen) // Using fullscreen type for scrolling
        }
    }

    // MARK: - Fullscreen Capture

    private func captureFullscreen(excludingWindowIDs: [CGWindowID] = []) {
        let mouseLocation = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) }) ?? NSScreen.main else {
            isCapturing = false
            return
        }

        Task { [weak self] in
            guard let self else { return }

            let fullRect = CGRect(origin: .zero, size: screen.frame.size)
            guard let cgImage = await self.captureImage({
                try await self.captureLocalRect(fullRect, on: screen, excluding: excludingWindowIDs)
            }) else {
                self.isCapturing = false
                return
            }

            // Use screen.frame.size (points) not cgImage size (pixels) for correct Retina display
            let nsImage = NSImage(cgImage: cgImage, size: screen.frame.size)
            self.completeCapture(image: nsImage, type: .fullscreen)
        }
    }

    // MARK: - Capture Completion

    private func completeCapture(image: NSImage, type: CaptureType) {
        Logger.capture.debug("completeCapture started")

        // Convert NSImage to PNG Data ONCE
        // This creates a completely independent byte buffer with no references to the original image
        guard let tiffData = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiffData),
              let pngData = bitmap.representation(using: .png, properties: [:]) else {
            Logger.capture.error("Failed to convert image to PNG data")
            isCapturing = false
            return
        }

        let imageSize = image.size
        Logger.capture.debug("PNG data created: \(pngData.count) bytes, \(imageSize.width)x\(imageSize.height) pt")

        // Create screenshot directly from PNG data - no NSImage intermediaries
        // Use a single shared ID so history and editor refer to the same logical screenshot
        let screenshotId = UUID()
        let capturedAt = Date()

        let screenshot = Screenshot(
            id: screenshotId,
            pngData: pngData,
            imageSize: imageSize,
            capturedAt: capturedAt,
            captureType: type
        )

        Logger.capture.debug("Screenshot created with id \(screenshotId.uuidString)")

        currentCapture = screenshot

        // Only save to history if enabled in settings
        if SettingsManager.shared.settings.saveHistory {
            recentCaptures.insert(screenshot, at: 0)

            // Keep only last 10 captures
            if recentCaptures.count > 10 {
                recentCaptures = Array(recentCaptures.prefix(10))
            }
        }

        // Auto copy to clipboard
        if SettingsManager.shared.settings.autoCopyToClipboard {
            copyToClipboard(screenshot)
        }

        // Open the annotation editor
        // Pass the PNG data and metadata directly to avoid any reference issues
        openEditorDirectly(
            pngData: pngData,
            imageSize: imageSize,
            screenshotId: screenshotId,
            capturedAt: capturedAt,
            captureType: type
        )

        isCapturing = false
        Logger.capture.debug("completeCapture finished")
    }

    /// Opens the annotation editor directly using PNG data (avoids all reference issues)
    private func openEditorDirectly(
        pngData: Data,
        imageSize: CGSize,
        screenshotId: UUID,
        capturedAt: Date,
        captureType: CaptureType
    ) {
        Logger.capture.debug("Opening editor for screenshot \(screenshotId.uuidString)")

        // Create a fresh Screenshot from the PNG data for the editor
        // This is completely independent - just bytes in memory
        let editorScreenshot = Screenshot(
            id: screenshotId,
            pngData: pngData,
            imageSize: imageSize,
            capturedAt: capturedAt,
            captureType: captureType
        )

        AnnotationEditorWindowController.shared.showEditor(for: editorScreenshot) { updatedScreenshot in
            ScreenCaptureService.shared.saveToFile(updatedScreenshot) != nil
        }
    }

    // MARK: - Helpers

    /// Runs a capture and reports failures to the user instead of failing silently.
    private func captureImage(_ capture: () async throws -> CGImage) async -> CGImage? {
        do {
            return try await capture()
        } catch {
            Logger.capture.error("Capture failed: \(error.localizedDescription)")
            NSAlert.presentWarning("Capture failed", message: error.localizedDescription)
            return nil
        }
    }

    private var captureWindowIDs: [CGWindowID] {
        captureWindows.map { CGWindowID($0.windowNumber) }
    }

    private func captureLocalRect(_ rect: CGRect, on screen: NSScreen, excluding windowIDs: [CGWindowID]) async throws -> CGImage {
        try await ScreenCapturer.capture(
            localRect: rect,
            on: screen,
            excludingWindowIDs: windowIDs,
            excludingDesktopIcons: SettingsManager.shared.settings.hideDesktopIcons
        )
    }

    private func closeCaptureWindows() {
        for window in captureWindows {
            window.close()
        }
        captureWindows.removeAll()
    }

    private func cancelCapture() {
        closeCaptureWindows()
        isCapturing = false
    }

    private func getDefaultSaveURL() -> URL {
        let filename = SettingsManager.shared.settings
            .generateFilename(extension: "png")
            .replacingOccurrences(of: "/", with: "-")

        let saveLocation = (SettingsManager.shared.settings.saveLocation as NSString).expandingTildeInPath
        return URL(fileURLWithPath: saveLocation).appendingPathComponent(filename)
    }
}

// MARK: - NSHostingView Helper
import SwiftUI

// Removed problematic NSHostingView extension that caused infinite recursion

// MARK: - OCR Result View
struct OCRResultView: View {
    let text: String
    let onDismiss: () -> Void

    @State private var copied = false

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.system(size: 18))
                Text("Text copied to clipboard")
                    .font(.system(size: 14, weight: .medium))
                Spacer()
            }

            ScrollView {
                Text(text)
                    .font(.system(size: 13, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.primary.opacity(0.05))
            )

            HStack {
                Button(action: {
                    OCRService.shared.copyToClipboard(text)
                    copied = true
                }) {
                    HStack(spacing: 6) {
                        Image(systemName: copied ? "checkmark" : "doc.on.clipboard")
                        Text(copied ? "Copied" : "Copy again")
                    }
                    .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.primary.opacity(0.08))
                )

                Spacer()

                Button("Close") {
                    onDismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 400, height: 300)
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { copied = false }
        }
    }
}

// MARK: - Timed Capture Modal View
struct TimedCaptureModalView: View {
    let onSelect: (Int) -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            Text("Select timer delay")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.secondary)

            HStack(spacing: 16) {
                TimerOptionButton(seconds: 3, onSelect: onSelect)
                TimerOptionButton(seconds: 5, onSelect: onSelect)
                TimerOptionButton(seconds: 10, onSelect: onSelect)
            }

            Button("Cancel") {
                onCancel()
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .font(.system(size: 12))
        }
        .padding(24)
        .frame(width: 280, height: 180)
    }
}

struct TimerOptionButton: View {
    let seconds: Int
    let onSelect: (Int) -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: { onSelect(seconds) }) {
            VStack(spacing: 6) {
                Text("\(seconds)")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(isHovered ? .white : .primary)

                Text("sec")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(isHovered ? .white.opacity(0.8) : .secondary)
            }
            .frame(width: 70, height: 70)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isHovered ? Color.orange : Color.primary.opacity(0.08))
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                isHovered = hovering
            }
        }
    }
}

// MARK: - Timed Capture Countdown View
struct TimedCaptureCountdownView: View {
    let seconds: Int
    let onComplete: () -> Void

    @State private var countdown: Int

    init(seconds: Int, onComplete: @escaping () -> Void) {
        self.seconds = seconds
        self.onComplete = onComplete
        self._countdown = State(initialValue: seconds)
    }

    var body: some View {
        ZStack {
            // Background
            Circle()
                .fill(Color.black.opacity(0.85))
                .frame(width: 100, height: 100)

            // Progress ring
            Circle()
                .stroke(Color.white.opacity(0.2), lineWidth: 6)
                .frame(width: 90, height: 90)

            Circle()
                .trim(from: 0, to: CGFloat(countdown) / CGFloat(seconds))
                .stroke(Color.orange, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .frame(width: 90, height: 90)
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 1), value: countdown)

            // Countdown number
            Text("\(countdown)")
                .font(.system(size: 44, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
        }
        .frame(width: 120, height: 120)
        .task {
            while countdown > 1 {
                try? await Task.sleep(for: .seconds(1))
                countdown -= 1
            }
            try? await Task.sleep(for: .seconds(1))
            onComplete()
        }
    }
}

// MARK: - Capture Window (handles ESC key)
class CaptureWindow: NSWindow {
    var onEscape: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // ESC key
            onEscape?()
            // Don't call super - consume the event completely
        } else {
            super.keyDown(with: event)
        }
    }

    override func cancelOperation(_ sender: Any?) {
        // Handle ESC/Cmd+. - don't propagate to prevent app termination
        onEscape?()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.keyCode == 53 { // ESC key
            onEscape?()
            return true // Event handled, don't propagate
        }
        return super.performKeyEquivalent(with: event)
    }
}
