import AppKit
import ScreenCaptureKit

/// Thin wrapper over ScreenCaptureKit's screenshot APIs. All rects are in CoreGraphics
/// global display coordinates (top-left origin of the primary display, in points).
enum ScreenCapturer {
    enum CaptureError: LocalizedError {
        case noImage
        case windowNotFound
        case displayNotFound

        var errorDescription: String? {
            switch self {
            case .noImage: return "The screenshot could not be captured"
            case .windowNotFound: return "The selected window is no longer available"
            case .displayNotFound: return "The display could not be found"
            }
        }
    }

    /// Captures `localRect` (top-left origin, points, relative to `screen`) at the display's
    /// full pixel density. Our own overlay windows are filtered out instead of hidden first,
    /// and desktop icons can be left out without restarting Finder.
    static func capture(
        localRect: CGRect,
        on screen: NSScreen,
        excludingWindowIDs: [CGWindowID] = [],
        excludingDesktopIcons: Bool
    ) async throws -> CGImage {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let display = try display(for: screen, in: content)

        let excludedIDs = Set(excludingWindowIDs)
        let excludedWindows = content.windows.filter { window in
            excludedIDs.contains(window.windowID)
                || (excludingDesktopIcons && window.owningApplication?.bundleIdentifier == "com.apple.finder" && window.windowLayer < 0)
        }
        let filter = SCContentFilter(display: display, excludingWindows: excludedWindows)

        let output = try await SCScreenshotManager.captureScreenshot(
            contentFilter: filter,
            configuration: makeConfiguration(pixelSizeFor: filter)
        )
        guard let displayImage = output.sdrImage else { throw CaptureError.noImage }

        let rect = pixelRect(
            for: localRect,
            imagePixelSize: CGSize(width: displayImage.width, height: displayImage.height),
            displayPointSize: filter.contentRect.size
        )
        guard let cropped = displayImage.cropping(to: rect) else { throw CaptureError.noImage }
        return cropped
    }

    /// Maps a top-left-origin rect in display points to whole pixels of the captured display image.
    nonisolated static func pixelRect(for localRect: CGRect, imagePixelSize: CGSize, displayPointSize: CGSize) -> CGRect {
        let scaleX = imagePixelSize.width / displayPointSize.width
        let scaleY = imagePixelSize.height / displayPointSize.height
        return CGRect(
            x: localRect.minX * scaleX,
            y: localRect.minY * scaleY,
            width: localRect.width * scaleX,
            height: localRect.height * scaleY
        ).integral
    }

    static func capture(windowID: CGWindowID) async throws -> CGImage {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let window = content.windows.first(where: { $0.windowID == windowID }) else {
            throw CaptureError.windowNotFound
        }

        let filter = SCContentFilter(desktopIndependentWindow: window)
        let configuration = makeConfiguration(pixelSizeFor: filter)
        configuration.ignoreShadows = true

        let output = try await SCScreenshotManager.captureScreenshot(contentFilter: filter, configuration: configuration)
        guard let image = output.sdrImage else { throw CaptureError.noImage }
        return image
    }

    /// Captures the whole display backing `screen`, leaving out this app's own windows.
    static func captureDisplayExcludingOwnWindows(of screen: NSScreen) async throws -> CGImage {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let display = try display(for: screen, in: content)

        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ownApps = content.applications.filter { $0.processID == ownPID }
        let filter = SCContentFilter(display: display, excludingApplications: ownApps, exceptingWindows: [])

        let output = try await SCScreenshotManager.captureScreenshot(
            contentFilter: filter,
            configuration: makeConfiguration(pixelSizeFor: filter)
        )
        guard let image = output.sdrImage else { throw CaptureError.noImage }
        return image
    }

    private static func display(for screen: NSScreen, in content: SCShareableContent) throws -> SCDisplay {
        guard let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              let display = content.displays.first(where: { $0.displayID == displayID }) else {
            throw CaptureError.displayNotFound
        }
        return display
    }

    private static func makeConfiguration(pixelSizeFor filter: SCContentFilter? = nil) -> SCScreenshotConfiguration {
        let configuration = SCScreenshotConfiguration()
        configuration.showsCursor = false
        configuration.dynamicRange = .sdr
        if let filter {
            let scale = CGFloat(filter.pointPixelScale)
            configuration.width = Int((filter.contentRect.width * scale).rounded())
            configuration.height = Int((filter.contentRect.height * scale).rounded())
        }
        return configuration
    }
}

extension CGImage {
    /// Reads one pixel as sRGB bytes, independent of the image's byte order (captures are often BGRA).
    func rgbComponents(atPixelX x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8)? {
        guard x >= 0, y >= 0, x < width, y < height,
              let pixel = cropping(to: CGRect(x: x, y: y, width: 1, height: 1)),
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }

        var bytes = [UInt8](repeating: 0, count: 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: 1,
                height: 1,
                bitsPerComponent: 8,
                bytesPerRow: 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        return drawn ? (bytes[0], bytes[1], bytes[2]) : nil
    }
}
