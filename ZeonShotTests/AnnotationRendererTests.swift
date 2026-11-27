import AppKit
import SwiftUI
import Testing
@testable import ZeonShot

struct AnnotationRendererTests {
    private func sourceImage() throws -> NSImage {
        try #require(NSImage.rendered(size: NSSize(width: 200, height: 100), scale: 2) { _ in
            NSColor.white.setFill()
            NSRect(x: 0, y: 0, width: 200, height: 100).fill()
        })
    }

    @Test func plainExportKeepsSizeAndPixelDensity() throws {
        let image = try sourceImage()

        let output = AnnotationRenderer(image: image, annotations: [], canvasSize: image.size, backdrop: nil).render()

        #expect(output.size == image.size)
        #expect(output.pixelScale == 2)
    }

    @Test func backdropAddsPaddingAroundImage() throws {
        let image = try sourceImage()
        let backdrop = BackdropStyle(
            type: .solid,
            solidColor: .blue,
            gradient: .oceanBlue,
            gradientDirection: .linear,
            shadowEnabled: false,
            shadowBlur: 0,
            shadowOffset: 0,
            shadowOpacity: 0,
            innerRadius: 0,
            outerRadius: 0
        )

        let output = AnnotationRenderer(image: image, annotations: [], canvasSize: image.size, backdrop: backdrop).render()

        // 8% padding on each side
        #expect(abs(output.size.width - 232) < 0.001)
        #expect(abs(output.size.height - 116) < 0.001)
    }
}
