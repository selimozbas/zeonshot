import AppKit
import Testing
@testable import ZeonShot

struct ImageTests {
    /// A 2×1 image in the BGRA layout ScreenCaptureKit returns: red, then blue.
    private func bgraImage() throws -> CGImage {
        var bytes: [UInt8] = [0, 0, 255, 255, 255, 0, 0, 255]
        let context = try #require(CGContext(
            data: &bytes,
            width: 2,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 8,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ))
        return try #require(context.makeImage())
    }

    @Test func rgbComponentsIgnoreByteOrder() throws {
        let image = try bgraImage()

        let red = try #require(image.rgbComponents(atPixelX: 0, y: 0))
        let blue = try #require(image.rgbComponents(atPixelX: 1, y: 0))

        #expect(red.r == 255 && red.g == 0 && red.b == 0)
        #expect(blue.r == 0 && blue.g == 0 && blue.b == 255)
    }

    @Test func rgbComponentsRejectOutOfBounds() throws {
        let image = try bgraImage()

        #expect(image.rgbComponents(atPixelX: 2, y: 0) == nil)
        #expect(image.rgbComponents(atPixelX: -1, y: 0) == nil)
    }

    @Test func renderedImageHasRequestedPixelDensity() throws {
        let image = try #require(NSImage.rendered(size: NSSize(width: 100, height: 50), scale: 2) { _ in
            NSColor.red.setFill()
            NSRect(x: 0, y: 0, width: 100, height: 50).fill()
        })

        #expect(image.size == NSSize(width: 100, height: 50))
        #expect(image.pixelScale == 2)
    }

    @Test func pixelRectScalesPointsToRetinaPixels() {
        let rect = ScreenCapturer.pixelRect(
            for: CGRect(x: 10.25, y: 20, width: 100, height: 50.5),
            imagePixelSize: CGSize(width: 3024, height: 1964),
            displayPointSize: CGSize(width: 1512, height: 982)
        )

        #expect(rect == CGRect(x: 20, y: 40, width: 201, height: 101))
    }

    @Test func savingNeverOverwritesExistingFile() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let image = try #require(NSImage.rendered(size: NSSize(width: 4, height: 4), scale: 1) { _ in })
        let target = directory.appending(path: "Shot.png")

        let first = try ImageFormatAnalyzer.shared.saveImage(image, to: target, format: .png)
        let second = try ImageFormatAnalyzer.shared.saveImage(image, to: target, format: .png)

        #expect(first.lastPathComponent == "Shot.png")
        #expect(second.lastPathComponent == "Shot_2.png")
    }
}
