import SwiftUI
import AppKit

// MARK: - Editor Window Delegate
// Handles window close button clicks to properly clean up
class EditorWindowDelegate: NSObject, NSWindowDelegate {
    let screenshotId: UUID
    weak var controller: AnnotationEditorWindowController?

    init(screenshotId: UUID, controller: AnnotationEditorWindowController) {
        self.screenshotId = screenshotId
        self.controller = controller
        super.init()
    }

    func windowWillClose(_ notification: Notification) {
        // Clean up when window is closed (via X button or programmatically)
        controller?.windowDidClose(for: screenshotId)
    }
}

// MARK: - Annotation Editor Window Controller
// COMPLETELY REWRITTEN: Uses a fresh window each time, no window reuse
class AnnotationEditorWindowController {
    static let shared = AnnotationEditorWindowController()

    // Track all open windows - don't reuse, just create new ones
    private var openWindows: [UUID: NSWindow] = [:]
    // Keep strong references to delegates so they don't get deallocated
    private var windowDelegates: [UUID: EditorWindowDelegate] = [:]

    private init() {}

    /// Convenience: open editor and auto-save on close
    func showEditorAndSave(for screenshot: Screenshot) {
        showEditor(for: screenshot) { updatedScreenshot in
            ScreenCaptureService.shared.saveToFile(updatedScreenshot) != nil
        }
    }

    func showEditor(for screenshot: Screenshot, onSave: @escaping @MainActor (Screenshot) -> Bool) {
        // Copy all data we need as local variables - no references to screenshot after this
        let screenshotId = screenshot.id
        let pngDataCopy = Data(screenshot.pngData)  // Force a copy
        let imageSizeCopy = screenshot.imageSize
        let capturedAtCopy = screenshot.capturedAt
        let captureTypeCopy = screenshot.captureType
        let annotationsCopy = screenshot.annotations
        let extractedTextCopy = screenshot.extractedText
        let aiDescriptionCopy = screenshot.aiDescription

        // Each capture gets its own editor so unsaved annotations elsewhere are never discarded
        if let existingWindow = openWindows[screenshotId] {
            existingWindow.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }

        // Create the editor view with copied data
        let editorView = AnnotationEditorView(
            screenshotId: screenshotId,
            imageData: pngDataCopy,
            imageSize: imageSizeCopy,
            capturedAt: capturedAtCopy,
            captureType: captureTypeCopy,
            annotations: annotationsCopy,
            extractedText: extractedTextCopy,
            aiDescription: aiDescriptionCopy,
            cropRect: screenshot.cropRect,
            annotationCanvasSize: screenshot.annotationCanvasSize,
            onSave: onSave,
            onCancel: { [weak self] in
                self?.closeEditor(for: screenshotId)
            }
        )

        // Create a completely new window
        let newWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1400, height: 800),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )

        newWindow.title = "DodoShot - Edit screenshot"
        newWindow.titlebarAppearsTransparent = false
        newWindow.titleVisibility = .visible
        newWindow.backgroundColor = NSColor.windowBackgroundColor
        newWindow.minSize = NSSize(width: 1300, height: 700)
        newWindow.level = .normal
        newWindow.collectionBehavior = [.managed, .participatesInCycle]
        newWindow.isReleasedWhenClosed = false
        newWindow.center()

        // Set up delegate to handle window close button
        let delegate = EditorWindowDelegate(screenshotId: screenshotId, controller: self)
        newWindow.delegate = delegate
        windowDelegates[screenshotId] = delegate

        newWindow.contentView = NSHostingView(rootView: editorView)
        newWindow.makeKeyAndOrderFront(nil)
        NSApp.activate()

        openWindows[screenshotId] = newWindow
    }

    // Called by delegate when window closes
    func windowDidClose(for screenshotId: UUID) {
        openWindows.removeValue(forKey: screenshotId)
        windowDelegates.removeValue(forKey: screenshotId)
    }

    func closeEditor(for screenshotId: UUID) {
        guard let windowToClose = openWindows.removeValue(forKey: screenshotId) else { return }
        windowToClose.delegate = nil  // Remove delegate before closing
        windowDelegates.removeValue(forKey: screenshotId)
        windowToClose.contentView = nil
        windowToClose.close()
    }

    func closeEditor() {
        // Close all windows
        for (_, window) in openWindows {
            window.delegate = nil
            window.contentView = nil
            window.close()
        }
        openWindows.removeAll()
        windowDelegates.removeAll()
    }
}
