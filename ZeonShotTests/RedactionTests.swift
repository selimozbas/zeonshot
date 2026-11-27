import AppKit
import Testing
@testable import ZeonShot

struct RedactionTests {
    /// 100×40 pt black-on-white stripes at 2x: the kind of high-contrast detail text has
    private func stripedImage() throws -> NSImage {
        try #require(NSImage.rendered(size: NSSize(width: 100, height: 40), scale: 2) { _ in
            NSColor.white.setFill()
            NSRect(x: 0, y: 0, width: 100, height: 40).fill()
            NSColor.black.setFill()
            for x in stride(from: 0, to: 100, by: 4) {
                NSRect(x: CGFloat(x), y: 0, width: 2, height: 40).fill()
            }
        })
    }

    /// Spread between darkest and lightest pixel along a row; stripes give ~255, blur gives little
    private func contrast(_ image: CGImage, row: Int, columns: Range<Int>) -> Int {
        let values = columns.compactMap { image.rgbComponents(atPixelX: $0, y: row).map { Int($0.r) } }
        return (values.max() ?? 0) - (values.min() ?? 0)
    }

    private func flattened(_ annotations: [Annotation], crop: CGRect? = nil) throws -> CGImage {
        let image = try stripedImage()
        let output = AnnotationRenderer(image: image, annotations: annotations, canvasSize: image.size, cropRect: crop, backdrop: nil).render()
        return try #require(output.cgImage(forProposedRect: nil, context: nil, hints: nil))
    }

    private func redaction(_ style: RedactionStyle) -> Annotation {
        Annotation(type: .blur, startPoint: CGPoint(x: 10, y: 5), endPoint: CGPoint(x: 90, y: 35), redactionStyle: style)
    }

    @Test func blurDestroysDetailInExport() throws {
        let output = try flattened([redaction(.blur)])
        #expect(contrast(output, row: 40, columns: 60..<140) < 40)
        // Outside the redaction the stripes are untouched
        #expect(contrast(output, row: 40, columns: 184..<200) > 200)
    }

    @Test func pixelateDestroysDetailInExport() throws {
        let output = try flattened([redaction(.pixelate)])
        // Blocks are ~21 px and start at the region's edge (x = 20 px): 41..<62 is one block
        #expect(contrast(output, row: 40, columns: 42..<61) < 10)
    }

    @Test func solidStylesCoverCompletely() throws {
        let black = try flattened([redaction(.solidBlack)])
        let white = try flattened([redaction(.solidWhite)])
        #expect(black.rgbComponents(atPixelX: 100, y: 40)?.r == 0)
        #expect(white.rgbComponents(atPixelX: 102, y: 40)?.r == 255)
        #expect(contrast(black, row: 40, columns: 40..<160) == 0)
    }

    @Test func cropKeepsOnlyTheSelectedRegion() throws {
        let output = try flattened([], crop: CGRect(x: 0.25, y: 0, width: 0.5, height: 0.5))
        #expect(output.width == 100)
        #expect(output.height == 40)
    }

    @Test func spotlightDimsEverythingElse() throws {
        let spotlight = Annotation(type: .spotlight, startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 50, y: 40))
        let output = try flattened([spotlight])
        // Stripes are black at x = 0...3 px of every 8; a white pixel inside stays white, one outside is darkened
        #expect(output.rgbComponents(atPixelX: 5, y: 40)?.r == 255)
        let outside = try #require(output.rgbComponents(atPixelX: 151, y: 40))
        #expect(outside.r < 150)
    }
}
