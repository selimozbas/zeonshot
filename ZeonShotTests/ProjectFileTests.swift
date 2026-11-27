import AppKit
import Testing
@testable import ZeonShot

struct ProjectFileTests {
    @Test func projectRoundTripsImageAndAnnotations() throws {
        let image = try #require(NSImage.rendered(size: NSSize(width: 8, height: 8), scale: 2) { _ in
            NSColor.green.setFill()
            NSRect(x: 0, y: 0, width: 8, height: 8).fill()
        })
        let rep = try #require(image.representations.first as? NSBitmapImageRep)
        let pngData = try #require(rep.representation(using: .png, properties: [:]))

        let screenshot = Screenshot(pngData: pngData, imageSize: image.size, captureType: .area)
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).\(ZeonShotProject.fileExtension)")
        defer { try? FileManager.default.removeItem(at: url) }

        try ZeonShotProject(screenshot: screenshot).save(to: url)
        let loaded = try #require(ZeonShotProject.load(from: url).toScreenshot())

        #expect(loaded.pngData == pngData)
        #expect(loaded.captureType == .area)
    }
}
