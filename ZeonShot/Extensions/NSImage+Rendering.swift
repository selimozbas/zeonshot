import AppKit

extension NSImage {
    /// Pixels per point of the image's best representation (2 for Retina captures).
    var pixelScale: CGFloat {
        guard size.width > 0,
              let cgImage = cgImage(forProposedRect: nil, context: nil, hints: nil) else { return 1 }
        return max(1, CGFloat(cgImage.width) / size.width)
    }

    /// Draws into a bitmap of `size` points at `scale` pixels per point. Unlike `lockFocus()`,
    /// the output resolution doesn't depend on whichever screen happens to be main.
    /// The current graphics context is set during `drawing`, with a bottom-left origin.
    static func rendered(size: NSSize, scale: CGFloat, drawing: (CGContext) -> Void) -> NSImage? {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: max(1, Int((size.width * scale).rounded())),
            pixelsHigh: max(1, Int((size.height * scale).rounded())),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ), let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        rep.size = size

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x: scale, y: scale)
        drawing(context.cgContext)
        NSGraphicsContext.restoreGraphicsState()

        let image = NSImage(size: size)
        image.addRepresentation(rep)
        return image
    }
}
