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
    let backdrop: BackdropStyle?

    func render() -> NSImage {
        let originalImage = image
        let imageSize = originalImage.size

        // If backdrop is enabled, render with backdrop
        if let backdrop {
            return renderImageWithBackdrop(originalImage: originalImage, backdrop: backdrop)
        }

        // Create a new image with the same size
        let rendered = NSImage.rendered(size: imageSize, scale: originalImage.pixelScale) { context in
            // Draw the original image
            originalImage.draw(in: NSRect(origin: .zero, size: imageSize))


            // Calculate scale factor between canvas size and actual image size
            // The canvas displays the image fitted within the view, so we need to scale annotations
            let scaleX = imageSize.width / canvasSize.width
            let scaleY = imageSize.height / canvasSize.height

            // The annotation canvas NSView uses isFlipped=true (Y=0 at top, increases downward)
            // but the bitmap context has Y=0 at bottom (Cocoa default).
            // Flip the context so annotation coordinates render correctly.
            context.saveGState()
            context.translateBy(x: 0, y: imageSize.height)
            context.scaleBy(x: 1, y: -1)

            // Draw all annotations
            for annotation in annotations {
                drawAnnotationOnImage(annotation, in: context, scaleX: scaleX, scaleY: scaleY)
            }

            context.restoreGState()
        }
        return rendered ?? originalImage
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

            // Draw the original image
            originalImage.draw(in: imageRect)

            // Draw annotations
            let scaleX = imageSize.width / canvasSize.width
            let scaleY = imageSize.height / canvasSize.height

            // Translate context to image origin, and flip Y axis.
            // Annotations use top-left origin (isFlipped=true canvas), but NSImage
            // render context uses bottom-left origin. We need to flip within the
            // image rect so annotations land in the correct position.
            context.translateBy(x: paddingX, y: paddingY + imageSize.height)
            context.scaleBy(x: 1, y: -1)

            for annotation in annotations {
                drawAnnotationOnImage(annotation, in: context, scaleX: scaleX, scaleY: scaleY)
            }

            context.restoreGState()
        }
        return rendered ?? originalImage
    }

    private func drawAnnotationOnImage(_ annotation: Annotation, in context: CGContext, scaleX: CGFloat, scaleY: CGFloat) {
        // Scale points
        let start = CGPoint(x: annotation.startPoint.x * scaleX, y: annotation.startPoint.y * scaleY)
        let end = CGPoint(x: annotation.endPoint.x * scaleX, y: annotation.endPoint.y * scaleY)
        let scaledStrokeWidth = annotation.strokeWidth * min(scaleX, scaleY)

        context.setStrokeColor(annotation.color.cgColor)
        context.setFillColor(annotation.color.cgColor)
        context.setLineWidth(scaledStrokeWidth)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        switch annotation.type {
        case .arrow:
            drawArrowOnImage(from: start, to: end, in: context, strokeWidth: scaledStrokeWidth)

        case .rectangle:
            let rect = CGRect(
                x: min(start.x, end.x),
                y: min(start.y, end.y),
                width: abs(end.x - start.x),
                height: abs(end.y - start.y)
            )
            context.stroke(rect)

        case .ellipse:
            let rect = CGRect(
                x: min(start.x, end.x),
                y: min(start.y, end.y),
                width: abs(end.x - start.x),
                height: abs(end.y - start.y)
            )
            context.strokeEllipse(in: rect)

        case .line:
            context.move(to: start)
            context.addLine(to: end)
            context.strokePath()

        case .text:
            if let text = annotation.text {
                let fontSize = 16 * min(scaleX, scaleY)
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: fontSize, weight: .medium),
                    .foregroundColor: annotation.color
                ]
                let string = NSAttributedString(string: text, attributes: attributes)
                // Un-flip context so text renders right-side up
                context.saveGState()
                context.translateBy(x: start.x, y: start.y)
                context.scaleBy(x: 1, y: -1)
                string.draw(at: .zero)
                context.restoreGState()
            }

        case .blur:
            let rect = CGRect(
                x: min(start.x, end.x),
                y: min(start.y, end.y),
                width: abs(end.x - start.x),
                height: abs(end.y - start.y)
            )
            context.setFillColor(NSColor.gray.withAlphaComponent(0.5).cgColor)
            context.fill(rect)

        case .highlight:
            let rect = CGRect(
                x: min(start.x, end.x),
                y: min(start.y, end.y),
                width: abs(end.x - start.x),
                height: abs(end.y - start.y)
            )
            context.setFillColor(annotation.color.withAlphaComponent(0.3).cgColor)
            context.fill(rect)

        case .freehand:
            guard annotation.points.count > 1 else { return }
            let scaledPoints = annotation.points.map { CGPoint(x: $0.x * scaleX, y: $0.y * scaleY) }
            context.move(to: scaledPoints[0])
            for i in 1..<scaledPoints.count {
                context.addLine(to: scaledPoints[i])
            }
            context.strokePath()

        case .erase:
            // Erase draws white over the image
            context.setStrokeColor(NSColor.white.cgColor)
            context.setLineWidth(scaledStrokeWidth * 3)
            guard annotation.points.count > 1 else { return }
            let scaledPoints = annotation.points.map { CGPoint(x: $0.x * scaleX, y: $0.y * scaleY) }
            context.move(to: scaledPoints[0])
            for i in 1..<scaledPoints.count {
                context.addLine(to: scaledPoints[i])
            }
            context.strokePath()

        case .pixelate:
            let rect = CGRect(
                x: min(start.x, end.x),
                y: min(start.y, end.y),
                width: abs(end.x - start.x),
                height: abs(end.y - start.y)
            )
            // Draw pixelation pattern for export
            drawPixelateOnImage(in: context, rect: rect, intensity: annotation.redactionIntensity)

        case .stepCounter:
            // Draw step counter circle with number
            let fontSize = 16 * min(scaleX, scaleY)
            let radius = max(scaledStrokeWidth * 2, 16)
            let stepNumber = annotation.stepNumber ?? 1
            let displayText = annotation.stepCounterFormat.format(stepNumber)

            // Draw filled circle
            let circleRect = CGRect(
                x: start.x - radius,
                y: start.y - radius,
                width: radius * 2,
                height: radius * 2
            )
            context.setFillColor(annotation.color.cgColor)
            context.fillEllipse(in: circleRect)

            // Draw text — un-flip context so text renders right-side up
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: fontSize, weight: .bold),
                .foregroundColor: NSColor.white
            ]
            let string = NSAttributedString(string: displayText, attributes: attributes)
            let textSize = string.size()

            context.saveGState()
            // Un-flip at the text center point
            context.translateBy(x: start.x, y: start.y)
            context.scaleBy(x: 1, y: -1)
            let textPoint = CGPoint(
                x: -textSize.width / 2,
                y: -textSize.height / 2
            )
            string.draw(at: textPoint)
            context.restoreGState()

        case .select:
            break
        }
    }

    private func drawPixelateOnImage(in context: CGContext, rect: CGRect, intensity: CGFloat) {
        // Draw a grid pattern to represent pixelation
        let pixelSize = max(4, (1.0 - intensity) * 20 + 4)
        context.saveGState()
        context.clip(to: rect)

        var y = rect.minY
        while y < rect.maxY {
            var x = rect.minX
            var colorIndex = 0
            while x < rect.maxX {
                let gray = colorIndex % 2 == 0 ? 0.4 : 0.6
                context.setFillColor(NSColor(white: CGFloat(gray), alpha: 0.8).cgColor)
                let pixelRect = CGRect(x: x, y: y, width: pixelSize, height: pixelSize)
                context.fill(pixelRect)
                x += pixelSize
                colorIndex += 1
            }
            y += pixelSize
        }

        context.restoreGState()
    }

    private func drawArrowOnImage(from start: CGPoint, to end: CGPoint, in context: CGContext, strokeWidth: CGFloat) {
        let headLength: CGFloat = 15 + strokeWidth
        let headAngle: CGFloat = .pi / 6

        let angle = atan2(end.y - start.y, end.x - start.x)

        // Draw line
        context.move(to: start)
        context.addLine(to: end)
        context.strokePath()

        // Draw arrowhead
        let arrowPoint1 = CGPoint(
            x: end.x - headLength * cos(angle - headAngle),
            y: end.y - headLength * sin(angle - headAngle)
        )
        let arrowPoint2 = CGPoint(
            x: end.x - headLength * cos(angle + headAngle),
            y: end.y - headLength * sin(angle + headAngle)
        )

        context.move(to: end)
        context.addLine(to: arrowPoint1)
        context.move(to: end)
        context.addLine(to: arrowPoint2)
        context.strokePath()
    }
}
