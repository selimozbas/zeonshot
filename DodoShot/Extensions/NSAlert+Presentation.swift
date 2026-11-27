import AppKit

extension NSAlert {
    /// Shows a warning as a sheet on the frontmost titled DodoShot window, so the rest of the app
    /// keeps running. Menu bar flows often have no such window; then it falls back to a modal alert.
    static func presentWarning(_ title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning

        if let window = NSApp.keyWindow ?? NSApp.mainWindow,
           window.isVisible,
           window.styleMask.contains(.titled),
           window.attachedSheet == nil {
            alert.beginSheetModal(for: window)
        } else {
            NSApp.activate()
            alert.runModal()
        }
    }
}
