import SwiftUI
import AppKit

/// Backdrop styling applied around an exported screenshot.
struct BackdropStyle {
    var type: BackdropType
    var solidColor: Color
    var gradient: GradientPreset
    var gradientDirection: GradientDirection
    var shadowEnabled: Bool
    var shadowBlur: CGFloat
    var shadowOffset: CGFloat
    var shadowOpacity: CGFloat
    var innerRadius: CGFloat
    var outerRadius: CGFloat
}

/// Flattens a screenshot and its annotations into the exported image, independent of any view.
struct AnnotationRenderer {
    let image: NSImage
    let annotations: [Annotation]
    /// Size the annotations were drawn at (the fitted canvas); used to scale them to the image.
    let canvasSize: CGSize
    /// Normalized crop (0...1, top-left origin) applied before the backdrop
    var cropRect: CGRect? = nil
    let backdrop: BackdropStyle?

    func render() -> NSImage {
        let output = crop(flatten())
        guard let backdrop else { return output }
        return renderImageWithBackdrop(originalImage: output, backdrop: backdrop)
    }

    /// The screenshot with every annotation burned into its pixels, at the screenshot's own resolution
    private func flatten() -> NSImage {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return image }
        let sourcePixels = image.cgImage(forProposedRect: nil, context: nil, hints: nil)

        let flattened = NSImage.rendered(size: size, scale: image.pixelScale) { context in
            image.draw(in: NSRect(origin: .zero, size: size))

            // Annotations use the canvas's top-left origin; flip to match
            context.saveGState()
            context.translateBy(x: 0, y: size.height)
            context.scaleBy(x: 1, y: -1)
            let drawer = AnnotationDrawer(
                scaleX: canvasSize.width > 0 ? size.width / canvasSize.width : 1,
                scaleY: canvasSize.height > 0 ? size.height / canvasSize.height : 1,
                source: sourcePixels,
                pixelsPerUnitX: CGFloat(sourcePixels?.width ?? 0) / size.width,
                pixelsPerUnitY: CGFloat(sourcePixels?.height ?? 0) / size.height
            )
            drawer.draw(annotations, in: context, area: CGRect(origin: .zero, size: size))
            context.restoreGState()
        }
        return flattened ?? image
    }

    /// Applies the normalized (0...1, top-left origin) crop rectangle, if any
    private func crop(_ flat: NSImage) -> NSImage {
        guard let cropRect, let cgImage = flat.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return flat }
        let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
        let normalized = cropRect.intersection(unit)
        guard !normalized.isEmpty, normalized != unit else { return flat }

        let pixels = CGRect(
            x: normalized.minX * CGFloat(cgImage.width),
            y: normalized.minY * CGFloat(cgImage.height),
            width: normalized.width * CGFloat(cgImage.width),
            height: normalized.height * CGFloat(cgImage.height)
        ).integral
        guard let cropped = cgImage.cropping(to: pixels) else { return flat }
        return NSImage(cgImage: cropped, size: NSSize(width: normalized.width * flat.size.width, height: normalized.height * flat.size.height))
    }

    private func renderImageWithBackdrop(originalImage: NSImage, backdrop: BackdropStyle) -> NSImage {
        let imageSize = originalImage.size

        // Add padding for backdrop (proportional to image size, matching preview)
        // Use 8% to match the visual appearance of 40pt on typical preview sizes
        let paddingPercent: CGFloat = 0.08
        let paddingX = imageSize.width * paddingPercent
        let paddingY = imageSize.height * paddingPercent
        let backdropSize = NSSize(
            width: imageSize.width + paddingX * 2,
            height: imageSize.height + paddingY * 2
        )

        // Scale radius values proportionally to the output image size
        // The preview uses ~500px width, so we scale relative to that
        let previewWidth: CGFloat = 500.0
        let scaleFactor = imageSize.width / previewWidth
        let scaledOuterRadius = backdrop.outerRadius * scaleFactor
        let scaledInnerRadius = backdrop.innerRadius * scaleFactor

        let rendered = NSImage.rendered(size: backdropSize, scale: originalImage.pixelScale) { context in

            // Draw backdrop with scaled radius
            let backdropRect = NSRect(origin: .zero, size: backdropSize)
            let backdropPath = NSBezierPath(roundedRect: backdropRect, xRadius: scaledOuterRadius, yRadius: scaledOuterRadius)

            switch backdrop.type {
            case .solid:
                NSColor(backdrop.solidColor).setFill()
                backdropPath.fill()

            case .gradient:
                // Draw gradient
                let colors = backdrop.gradient.colors.map { NSColor($0) }
                let nsColors = colors as [NSColor]
                let cgColors = nsColors.map { $0.cgColor } as CFArray

                if backdrop.gradientDirection == .linear {
                    if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cgColors, locations: nil) {
                        context.saveGState()
                        backdropPath.addClip()
                        context.drawLinearGradient(
                            gradient,
                            start: CGPoint(x: 0, y: backdropSize.height),
                            end: CGPoint(x: backdropSize.width, y: 0),
                            options: []
                        )
                        context.restoreGState()
                    }
                } else {
                    if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cgColors, locations: nil) {
                        context.saveGState()
                        backdropPath.addClip()
                        let center = CGPoint(x: backdropSize.width / 2, y: backdropSize.height / 2)
                        let radius = max(backdropSize.width, backdropSize.height)
                        context.drawRadialGradient(
                            gradient,
                            startCenter: center,
                            startRadius: 0,
                            endCenter: center,
                            endRadius: radius,
                            options: []
                        )
                        context.restoreGState()
                    }
                }

            case .transparent:
                // Don't fill backdrop - leave it transparent
                // The backdrop area still provides padding and allows shadow/corner rounding
                break
            }

            // Calculate image rect (centered with padding)
            let imageRect = NSRect(
                x: paddingX,
                y: paddingY,
                width: imageSize.width,
                height: imageSize.height
            )

            // Draw shadow if enabled
            if backdrop.shadowEnabled {
                context.saveGState()
                context.setShadow(
                    offset: CGSize(width: 0, height: -backdrop.shadowOffset * scaleFactor),
                    blur: backdrop.shadowBlur * scaleFactor,
                    color: NSColor.black.withAlphaComponent(backdrop.shadowOpacity).cgColor
                )

                // Draw a rounded rect for shadow
                let shadowPath = NSBezierPath(roundedRect: imageRect, xRadius: scaledInnerRadius, yRadius: scaledInnerRadius)
                NSColor.black.setFill()
                shadowPath.fill()
                context.restoreGState()
            }

            // Clip to rounded rect for the image
            context.saveGState()
            let imagePath = NSBezierPath(roundedRect: imageRect, xRadius: scaledInnerRadius, yRadius: scaledInnerRadius)
            imagePath.addClip()

            // Annotations and crop are already applied
            originalImage.draw(in: imageRect)

            context.restoreGState()
        }
        return rendered ?? originalImage
    }
}
