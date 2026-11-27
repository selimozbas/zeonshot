import AppKit

/// Corner or end-point handle used to resize a selected annotation
enum ResizeHandle: CaseIterable {
    case topLeft, topRight, bottomLeft, bottomRight
    case start, end
}

extension Annotation {
    /// Normalized rectangle between start and end point (top-left origin)
    var rect: CGRect {
        CGRect(
            x: min(startPoint.x, endPoint.x),
            y: min(startPoint.y, endPoint.y),
            width: abs(endPoint.x - startPoint.x),
            height: abs(endPoint.y - startPoint.y)
        )
    }

    var stepCounterRadius: CGFloat {
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: fontSize, weight: .bold)]
        let textSize = (stepCounterFormat.format(stepNumber ?? 1) as NSString).size(withAttributes: attributes)
        return max(textSize.width, textSize.height) / 2 + 10
    }

    var textFont: NSFont {
        NSFont.systemFont(ofSize: fontSize, weight: .medium)
    }

    var textSize: CGSize {
        guard let text, !text.isEmpty else { return CGSize(width: 100, height: 30) }
        return (text as NSString).size(withAttributes: [.font: textFont])
    }

    /// Area the annotation covers, used for selection, hit testing and eraser
    var bounds: CGRect {
        switch type {
        case .stepCounter:
            let radius = stepCounterRadius
            return CGRect(x: startPoint.x - radius, y: startPoint.y - radius, width: radius * 2, height: radius * 2)
        case .text:
            let size = textSize
            return CGRect(origin: startPoint, size: size).insetBy(dx: textBackground ? -6 : 0, dy: textBackground ? -4 : 0)
        case .freehand, .erase:
            guard let first = points.first else { return CGRect(origin: startPoint, size: .zero) }
            return points.reduce(CGRect(origin: first, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
        case .select, .crop:
            return .zero
        default:
            return rect
        }
    }

    func contains(_ point: CGPoint, tolerance: CGFloat = 10) -> Bool {
        switch type {
        case .arrow, .line:
            return Self.distance(from: point, toSegment: startPoint, endPoint) < tolerance
        case .stepCounter:
            return hypot(point.x - startPoint.x, point.y - startPoint.y) <= stepCounterRadius + tolerance
        case .freehand, .erase:
            return zip(points, points.dropFirst()).contains { Self.distance(from: point, toSegment: $0, $1) < tolerance }
                || points.contains { hypot($0.x - point.x, $0.y - point.y) < tolerance }
        case .select, .crop:
            return false
        default:
            return bounds.insetBy(dx: -tolerance, dy: -tolerance).contains(point)
        }
    }

    func moved(by delta: CGVector) -> Annotation {
        var copy = self
        copy.startPoint = CGPoint(x: startPoint.x + delta.dx, y: startPoint.y + delta.dy)
        copy.endPoint = CGPoint(x: endPoint.x + delta.dx, y: endPoint.y + delta.dy)
        copy.points = points.map { CGPoint(x: $0.x + delta.dx, y: $0.y + delta.dy) }
        return copy
    }

    /// Scales every coordinate, e.g. when the editor canvas changes size
    func scaled(x sx: CGFloat, y sy: CGFloat) -> Annotation {
        var copy = self
        copy.startPoint = CGPoint(x: startPoint.x * sx, y: startPoint.y * sy)
        copy.endPoint = CGPoint(x: endPoint.x * sx, y: endPoint.y * sy)
        copy.points = points.map { CGPoint(x: $0.x * sx, y: $0.y * sy) }
        return copy
    }

    /// Handles shown for the selected annotation; empty when it can't be resized
    var resizeHandles: [(handle: ResizeHandle, point: CGPoint)] {
        if type == .arrow || type == .line {
            return [(.start, startPoint), (.end, endPoint)]
        }
        guard type.isRectShaped else { return [] }
        let r = rect
        return [
            (.topLeft, CGPoint(x: r.minX, y: r.minY)),
            (.topRight, CGPoint(x: r.maxX, y: r.minY)),
            (.bottomLeft, CGPoint(x: r.minX, y: r.maxY)),
            (.bottomRight, CGPoint(x: r.maxX, y: r.maxY))
        ]
    }

    func handle(at point: CGPoint, tolerance: CGFloat = 8) -> ResizeHandle? {
        resizeHandles.first { hypot($0.point.x - point.x, $0.point.y - point.y) <= tolerance }?.handle
    }

    /// Moves one handle to `point`, keeping the opposite corner (or end) fixed
    func resized(_ handle: ResizeHandle, to point: CGPoint) -> Annotation {
        var copy = self
        switch handle {
        case .start:
            copy.startPoint = point
        case .end:
            copy.endPoint = point
        case .topLeft, .topRight, .bottomLeft, .bottomRight:
            let r = rect
            let anchor: CGPoint
            switch handle {
            case .topLeft: anchor = CGPoint(x: r.maxX, y: r.maxY)
            case .topRight: anchor = CGPoint(x: r.minX, y: r.maxY)
            case .bottomLeft: anchor = CGPoint(x: r.maxX, y: r.minY)
            default: anchor = CGPoint(x: r.minX, y: r.minY)
            }
            copy.startPoint = anchor
            copy.endPoint = point
        }
        return copy
    }

    static func distance(from point: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return hypot(point.x - a.x, point.y - a.y) }
        let t = max(0, min(1, ((point.x - a.x) * dx + (point.y - a.y) * dy) / lengthSquared))
        return hypot(point.x - (a.x + t * dx), point.y - (a.y + t * dy))
    }
}
