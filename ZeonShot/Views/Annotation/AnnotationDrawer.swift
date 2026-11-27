import AppKit

/// Caches redacted regions so the editor doesn't re-run Core Image on every mouse move.
final class RedactionCache {
    private struct Key: Hashable {
        let x, y, width, height: Int
        let style: RedactionStyle
        let intensity: CGFloat
    }

    private var regions: [Key: CGImage] = [:]

    func region(for rect: CGRect, style: RedactionStyle, intensity: CGFloat, make: () -> CGImage?) -> CGImage? {
        let r = rect.integral
        let key = Key(x: Int(r.minX), y: Int(r.minY), width: Int(r.width), height: Int(r.height), style: style, intensity: intensity)
        if let cached = regions[key] { return cached }
        guard let region = make() else { return nil }
        if regions.count > 64 { regions.removeAll() }
        regions[key] = region
        return region
    }
}

/// Draws annotations into a context whose y axis points down. Both the editor canvas and the
/// exporter use it, so the preview is exactly what gets saved — including real redaction.
struct AnnotationDrawer {
    /// Annotation (canvas) coordinates → context units
    var scaleX: CGFloat = 1
    var scaleY: CGFloat = 1
    /// The screenshot, used to redact and highlight real pixels
    var source: CGImage?
    /// Source pixels per context unit
    var pixelsPerUnitX: CGFloat = 1
    var pixelsPerUnitY: CGFloat = 1
    /// The canvas sits on top of the screenshot in a separate layer, so effects that read the
    /// pixels underneath (highlight) must draw them first. The exporter draws onto the image itself.
    var drawsSourceUnderEffects = false
    var cache: RedactionCache?

    private var strokeScale: CGFloat { min(scaleX, scaleY) }

    private func point(_ p: CGPoint) -> CGPoint {
        CGPoint(x: p.x * scaleX, y: p.y * scaleY)
    }

    private func rect(_ r: CGRect) -> CGRect {
        CGRect(x: r.minX * scaleX, y: r.minY * scaleY, width: r.width * scaleX, height: r.height * scaleY)
    }

    private func pixelRect(_ r: CGRect) -> CGRect {
        CGRect(x: r.minX * pixelsPerUnitX, y: r.minY * pixelsPerUnitY, width: r.width * pixelsPerUnitX, height: r.height * pixelsPerUnitY)
    }

    /// Draws every annotation. `area` is the full drawable area in context units (for spotlight dimming).
    func draw(_ annotations: [Annotation], in context: CGContext, area: CGRect) {
        withFlippedGraphicsContext(context) {
            drawSpotlights(annotations.filter { $0.type == .spotlight }, in: context, area: area)
            for annotation in annotations where annotation.type != .spotlight {
                draw(annotation, in: context)
            }
        }
    }

    /// Draws one annotation (used for the shape being dragged out in the editor).
    func drawSingle(_ annotation: Annotation, in context: CGContext, area: CGRect) {
        draw([annotation], in: context, area: area)
    }

    private func withFlippedGraphicsContext(_ context: CGContext, _ body: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        body()
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawSpotlights(_ spotlights: [Annotation], in context: CGContext, area: CGRect) {
        guard !spotlights.isEmpty else { return }
        let path = CGMutablePath()
        path.addRect(area)
        for spotlight in spotlights {
            let r = rect(spotlight.rect)
            let radius = min(12 * strokeScale, r.width / 2, r.height / 2)
            path.addRoundedRect(in: r, cornerWidth: radius, cornerHeight: radius)
        }
        context.saveGState()
        context.addPath(path)
        context.setFillColor(NSColor.black.withAlphaComponent(0.55).cgColor)
        context.fillPath(using: .evenOdd)
        context.restoreGState()
    }

    private func draw(_ annotation: Annotation, in context: CGContext) {
        let strokeWidth = annotation.strokeWidth * strokeScale
        let start = point(annotation.startPoint)
        let end = point(annotation.endPoint)
        let shapeRect = rect(annotation.rect)

        context.saveGState()
        defer { context.restoreGState() }
        context.setStrokeColor(annotation.color.cgColor)
        context.setFillColor(annotation.color.cgColor)
        context.setLineWidth(strokeWidth)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        switch annotation.type {
        case .arrow:
            drawArrow(from: start, to: end, strokeWidth: strokeWidth, in: context)

        case .rectangle:
            context.stroke(shapeRect)

        case .ellipse:
            context.strokeEllipse(in: shapeRect)

        case .line:
            context.move(to: start)
            context.addLine(to: end)
            context.strokePath()

        case .text:
            drawText(annotation, at: start)

        case .blur:
            drawRedaction(annotation.rect, style: annotation.redactionStyle, intensity: annotation.redactionIntensity, in: context)

        case .pixelate:
            drawRedaction(annotation.rect, style: .pixelate, intensity: annotation.redactionIntensity, in: context)

        case .highlight:
            if drawsSourceUnderEffects { drawSource(annotation.rect, in: context) }
            // Multiply keeps the text underneath crisp, like a real marker
            context.setBlendMode(.multiply)
            context.setFillColor(annotation.color.withAlphaComponent(0.55).cgColor)
            context.fill(shapeRect)

        case .freehand:
            strokePolyline(annotation.points.map(point), in: context)

        case .erase:
            // Older project files stored eraser strokes as white paint; keep showing them as before
            context.setStrokeColor(NSColor.white.cgColor)
            context.setLineWidth(strokeWidth * 3)
            strokePolyline(annotation.points.map(point), in: context)

        case .stepCounter:
            drawStepCounter(annotation, center: start)

        case .select, .crop, .spotlight:
            break
        }
    }

    // MARK: - Redaction

    private func drawRedaction(_ canvasRect: CGRect, style: RedactionStyle, intensity: CGFloat, in context: CGContext) {
        let target = rect(canvasRect)
        guard target.width > 0, target.height > 0 else { return }

        switch style {
        case .solidBlack, .solidWhite:
            context.setFillColor((style == .solidBlack ? NSColor.black : NSColor.white).cgColor)
            context.fill(target)
            return
        case .blur, .pixelate:
            break
        }

        let pixels = pixelRect(target)
        let make = { source.flatMap { Redactor.redactedRegion(of: $0, pixelRect: pixels, style: style, intensity: intensity) } }
        // Fail closed: if the pixels can't be processed, cover the area completely
        guard let region = cache?.region(for: pixels, style: style, intensity: intensity, make: make) ?? make() else {
            context.setFillColor(NSColor.black.cgColor)
            context.fill(target)
            return
        }
        Redactor.draw(region, in: target, context: context)
    }

    private func drawSource(_ canvasRect: CGRect, in context: CGContext) {
        let target = rect(canvasRect)
        guard let source, let region = source.cropping(to: pixelRect(target).integral) else { return }
        Redactor.draw(region, in: target, context: context)
    }

    // MARK: - Shapes

    private func strokePolyline(_ points: [CGPoint], in context: CGContext) {
        guard let first = points.first, points.count > 1 else { return }
        context.move(to: first)
        points.dropFirst().forEach { context.addLine(to: $0) }
        context.strokePath()
    }

    private func drawArrow(from start: CGPoint, to end: CGPoint, strokeWidth: CGFloat, in context: CGContext) {
        let headLength = 15 * strokeScale + strokeWidth
        let headAngle: CGFloat = .pi / 6
        let angle = atan2(end.y - start.y, end.x - start.x)

        context.move(to: start)
        context.addLine(to: end)
        context.move(to: end)
        context.addLine(to: CGPoint(x: end.x - headLength * cos(angle - headAngle), y: end.y - headLength * sin(angle - headAngle)))
        context.move(to: end)
        context.addLine(to: CGPoint(x: end.x - headLength * cos(angle + headAngle), y: end.y - headLength * sin(angle + headAngle)))
        context.strokePath()
    }

    private func drawText(_ annotation: Annotation, at origin: CGPoint) {
        guard let text = annotation.text, !text.isEmpty else { return }
        let font = NSFont.systemFont(ofSize: annotation.fontSize * strokeScale, weight: .medium)
        let string = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: annotation.color])

        if annotation.textBackground {
            let size = string.size()
            let box = CGRect(origin: origin, size: size).insetBy(dx: -6 * strokeScale, dy: -4 * strokeScale)
            let path = NSBezierPath(roundedRect: box, xRadius: 4 * strokeScale, yRadius: 4 * strokeScale)
            Self.contrastingBackground(for: annotation.color).setFill()
            path.fill()
        }
        string.draw(at: origin)
    }

    /// Dark box behind light text and vice versa, so text reads on any screenshot
    static func contrastingBackground(for color: NSColor) -> NSColor {
        let rgb = color.usingColorSpace(.sRGB) ?? color
        let luminance = 0.299 * rgb.redComponent + 0.587 * rgb.greenComponent + 0.114 * rgb.blueComponent
        return luminance > 0.6 ? NSColor.black.withAlphaComponent(0.75) : NSColor.white.withAlphaComponent(0.92)
    }

    private func drawStepCounter(_ annotation: Annotation, center: CGPoint) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: annotation.fontSize * strokeScale, weight: .bold),
            .foregroundColor: NSColor.white
        ]
        let label = annotation.stepCounterFormat.format(annotation.stepNumber ?? 1)
        let textSize = (label as NSString).size(withAttributes: attributes)
        let radius = max(textSize.width, textSize.height) / 2 + 10 * strokeScale
        let circle = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)

        annotation.color.setFill()
        NSBezierPath(ovalIn: circle).fill()
        NSColor.white.setStroke()
        let border = NSBezierPath(ovalIn: circle)
        border.lineWidth = 2 * strokeScale
        border.stroke()

        (label as NSString).draw(
            in: CGRect(x: center.x - textSize.width / 2, y: center.y - textSize.height / 2, width: textSize.width, height: textSize.height),
            withAttributes: attributes
        )
    }
}
