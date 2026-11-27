import CoreImage
import CoreGraphics

/// Produces redacted pixels for a region of a screenshot. The editor preview and the exporter
/// both use this, so what the user sees is exactly what gets saved.
nonisolated enum Redactor {
    private static let context = CIContext(options: [.cacheIntermediates: false])

    /// Redacts `pixelRect` (top-left origin, in `image` pixels) and returns just that region.
    /// Returns nil for the solid styles, which callers draw as an opaque fill.
    static func redactedRegion(of image: CGImage, pixelRect: CGRect, style: RedactionStyle, intensity: CGFloat) -> CGImage? {
        let imageBounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let region = pixelRect.integral.intersection(imageBounds)
        guard !region.isEmpty, let cropped = image.cropping(to: region) else { return nil }

        let input = CIImage(cgImage: cropped)
        let extent = input.extent
        let strength = 0.6 + 0.4 * min(max(intensity, 0), 1)
        let shortSide = min(extent.width, extent.height)

        let output: CIImage
        switch style {
        case .blur:
            // Big enough that a line of text is unreadable, not just soft
            let radius = min(max(12, shortSide * 0.5), 120) * strength
            output = input.clampedToExtent()
                .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: radius])
                .cropped(to: extent)
        case .pixelate:
            let blockSize = max(10, shortSide / 2.5 * strength)
            output = input.clampedToExtent()
                .applyingFilter("CIPixellate", parameters: [
                    kCIInputScaleKey: blockSize,
                    kCIInputCenterKey: CIVector(x: extent.minX, y: extent.minY)
                ])
                .cropped(to: extent)
        case .solidBlack, .solidWhite:
            return nil
        }
        return context.createCGImage(output, from: extent)
    }

    /// Draws `region` upright into a context whose y axis points down (canvas and export both do).
    static func draw(_ region: CGImage, in rect: CGRect, context: CGContext) {
        context.saveGState()
        context.translateBy(x: 0, y: rect.minY + rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.interpolationQuality = .none
        context.draw(region, in: rect)
        context.restoreGState()
    }
}
