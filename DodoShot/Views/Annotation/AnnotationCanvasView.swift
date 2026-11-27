import SwiftUI
import AppKit

// MARK: - Annotation Canvas View
struct AnnotationCanvasView: NSViewRepresentable {
    let sourceImageData: Data
    @Binding var annotations: [Annotation]
    @Binding var currentAnnotation: Annotation?
    let selectedTool: AnnotationType
    let selectedColor: NSColor
    let strokeWidth: CGFloat
    @Binding var isAddingText: Bool
    @Binding var textPosition: CGPoint
    @Binding var currentText: String
    @Binding var selectedAnnotationId: UUID?
    let onSelectAnnotation: (CGPoint) -> Void
    let onDeleteSelected: () -> Void
    let onUndo: () -> Void
    var onColorPicked: ((Color, String) -> Void)?
    var onTextAdded: ((String, CGPoint) -> Void)?

    func makeNSView(context: Context) -> AnnotationCanvasNSView {
        let view = AnnotationCanvasNSView()
        view.delegate = context.coordinator
        context.coordinator.canvasView = view
        view.onColorPicked = onColorPicked
        view.onTextAdded = onTextAdded
        view.selectedColor = selectedColor
        if let source = CGImageSourceCreateWithData(sourceImageData as CFData, nil) {
            view.sourceImage = CGImageSourceCreateImageAtIndex(source, 0, nil)
        }
        return view
    }

    func updateNSView(_ nsView: AnnotationCanvasNSView, context: Context) {
        nsView.annotations = annotations
        nsView.currentAnnotation = currentAnnotation
        nsView.selectedTool = selectedTool
        nsView.selectedColor = selectedColor
        nsView.strokeWidth = strokeWidth
        nsView.selectedAnnotationId = selectedAnnotationId
        nsView.onDeleteSelected = onDeleteSelected
        nsView.onUndo = onUndo
        nsView.onColorPicked = onColorPicked
        nsView.onTextAdded = onTextAdded
        nsView.needsDisplay = true
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    class Coordinator: NSObject, AnnotationCanvasDelegate {
        var parent: AnnotationCanvasView
        weak var canvasView: AnnotationCanvasNSView?
        private var dragStartPoint: CGPoint?
        private var isDraggingAnnotation = false
        private var draggedAnnotationIndex: Int?
        private var dragOffset: CGPoint = .zero

        init(_ parent: AnnotationCanvasView) {
            self.parent = parent
        }

        func didStartDrawing(at point: CGPoint) {
            dragStartPoint = point

            // Get current tool from the NSView (which is updated by SwiftUI)
            let currentTool = canvasView?.selectedTool ?? parent.selectedTool
            let currentColor = canvasView?.selectedColor ?? parent.selectedColor
            let currentStrokeWidth = canvasView?.strokeWidth ?? parent.strokeWidth

            if currentTool == .text {
                // Start inline text editing
                canvasView?.startTextEditing(at: point, color: currentColor)
            } else if currentTool == .select {
                // Selection mode - check if clicking on an annotation
                // First check if clicking on already selected annotation to start dragging
                if let selectedId = parent.selectedAnnotationId,
                   let index = parent.annotations.firstIndex(where: { $0.id == selectedId }) {
                    let annotation = parent.annotations[index]
                    if annotationContainsPoint(annotation, point: point) {
                        // Start dragging the selected annotation
                        isDraggingAnnotation = true
                        draggedAnnotationIndex = index
                        // Calculate offset from click point to annotation's start point
                        dragOffset = CGPoint(
                            x: point.x - annotation.startPoint.x,
                            y: point.y - annotation.startPoint.y
                        )
                        return
                    }
                }
                // If not dragging, try to select an annotation at the point
                parent.onSelectAnnotation(point)
            } else {
                // Clear selection when starting to draw
                parent.selectedAnnotationId = nil
                isDraggingAnnotation = false
                draggedAnnotationIndex = nil

                var annotation = Annotation(
                    type: currentTool,
                    startPoint: point,
                    endPoint: point,  // Initialize endPoint to startPoint to prevent flash from origin
                    color: currentColor,
                    strokeWidth: currentStrokeWidth
                )

                // Set z-index for new annotation
                annotation.zIndex = parent.annotations.count

                // For freehand and erase, start with the first point
                if currentTool == .freehand || currentTool == .erase {
                    annotation.points = [point]
                }

                // For step counter, set auto-increment step number
                if currentTool == .stepCounter {
                    let stepAnnotations = parent.annotations.filter { $0.type == .stepCounter }
                    annotation.stepNumber = stepAnnotations.count + 1
                }

                parent.currentAnnotation = annotation
            }
        }

        func didContinueDrawing(at point: CGPoint) {
            let currentTool = canvasView?.selectedTool ?? parent.selectedTool

            // Handle annotation dragging
            if isDraggingAnnotation, let index = draggedAnnotationIndex {
                moveAnnotation(at: index, to: point)
                return
            }

            if currentTool == .freehand || currentTool == .erase {
                parent.currentAnnotation?.points.append(point)
            }
            parent.currentAnnotation?.endPoint = point
        }

        func didEndDrawing(at point: CGPoint) {
            // Finish annotation dragging
            if isDraggingAnnotation {
                if let index = draggedAnnotationIndex {
                    moveAnnotation(at: index, to: point)
                }
                isDraggingAnnotation = false
                draggedAnnotationIndex = nil
                dragOffset = .zero
                return
            }

            let currentTool = canvasView?.selectedTool ?? parent.selectedTool
            if var annotation = parent.currentAnnotation {
                annotation.endPoint = point
                if currentTool == .freehand || currentTool == .erase {
                    annotation.points.append(point)
                }

                // Only add annotation if it has meaningful size (not just a click)
                // Exception: step counter works with single clicks
                let minSize: CGFloat = 5
                let width = abs(annotation.endPoint.x - annotation.startPoint.x)
                let height = abs(annotation.endPoint.y - annotation.startPoint.y)
                let hasSize = width > minSize || height > minSize

                // For freehand/erase, check if there's actual movement
                let hasFreehandMovement = (currentTool == .freehand || currentTool == .erase) && annotation.points.count > 2

                // Step counter is point-based - always allow
                let isStepCounter = currentTool == .stepCounter

                if hasSize || hasFreehandMovement || isStepCounter {
                    parent.annotations.append(annotation)
                }
                parent.currentAnnotation = nil
            }
            dragStartPoint = nil
        }

        private func moveAnnotation(at index: Int, to point: CGPoint) {
            guard index < parent.annotations.count else { return }

            var annotation = parent.annotations[index]
            let newStartPoint = CGPoint(
                x: point.x - dragOffset.x,
                y: point.y - dragOffset.y
            )

            // Calculate the delta movement
            let deltaX = newStartPoint.x - annotation.startPoint.x
            let deltaY = newStartPoint.y - annotation.startPoint.y

            // Move start and end points
            annotation.startPoint = newStartPoint
            annotation.endPoint = CGPoint(
                x: annotation.endPoint.x + deltaX,
                y: annotation.endPoint.y + deltaY
            )

            // Move freehand/erase points if applicable
            if annotation.type == .freehand || annotation.type == .erase {
                annotation.points = annotation.points.map { pt in
                    CGPoint(x: pt.x + deltaX, y: pt.y + deltaY)
                }
            }

            parent.annotations[index] = annotation
        }

        private func annotationContainsPoint(_ annotation: Annotation, point: CGPoint) -> Bool {
            let tolerance: CGFloat = 10
            let start = annotation.startPoint
            let end = annotation.endPoint

            switch annotation.type {
            case .arrow, .line:
                return pointNearLine(point: point, lineStart: start, lineEnd: end, tolerance: tolerance)
            case .rectangle, .blur, .highlight, .pixelate:
                let rect = CGRect(
                    x: min(start.x, end.x) - tolerance,
                    y: min(start.y, end.y) - tolerance,
                    width: abs(end.x - start.x) + tolerance * 2,
                    height: abs(end.y - start.y) + tolerance * 2
                )
                return rect.contains(point)
            case .stepCounter:
                // Step counter is a circle around the start point
                let radius: CGFloat = max(annotation.strokeWidth * 2, 16) + tolerance
                let distance = hypot(point.x - start.x, point.y - start.y)
                return distance <= radius
            case .ellipse:
                let rect = CGRect(
                    x: min(start.x, end.x),
                    y: min(start.y, end.y),
                    width: abs(end.x - start.x),
                    height: abs(end.y - start.y)
                )
                return rect.insetBy(dx: -tolerance, dy: -tolerance).contains(point)
            case .text:
                let textRect = CGRect(x: start.x - tolerance, y: start.y - tolerance, width: 100 + tolerance * 2, height: 30 + tolerance * 2)
                return textRect.contains(point)
            case .freehand, .erase:
                for pathPoint in annotation.points {
                    if abs(pathPoint.x - point.x) < tolerance && abs(pathPoint.y - point.y) < tolerance {
                        return true
                    }
                }
                return false
            case .select:
                return false
            }
        }

        private func pointNearLine(point: CGPoint, lineStart: CGPoint, lineEnd: CGPoint, tolerance: CGFloat) -> Bool {
            let dx = lineEnd.x - lineStart.x
            let dy = lineEnd.y - lineStart.y
            let lengthSquared = dx * dx + dy * dy

            if lengthSquared == 0 {
                return hypot(point.x - lineStart.x, point.y - lineStart.y) < tolerance
            }

            let t = max(0, min(1, ((point.x - lineStart.x) * dx + (point.y - lineStart.y) * dy) / lengthSquared))
            let nearestX = lineStart.x + t * dx
            let nearestY = lineStart.y + t * dy
            let distance = hypot(point.x - nearestX, point.y - nearestY)

            return distance < tolerance
        }
    }
}

// MARK: - Canvas Delegate Protocol
protocol AnnotationCanvasDelegate: AnyObject {
    func didStartDrawing(at point: CGPoint)
    func didContinueDrawing(at point: CGPoint)
    func didEndDrawing(at point: CGPoint)
}

// MARK: - Annotation Canvas NSView
class AnnotationCanvasNSView: NSView, NSTextFieldDelegate {
    weak var delegate: AnnotationCanvasDelegate?

    var annotations: [Annotation] = []
    var currentAnnotation: Annotation?
    var selectedTool: AnnotationType = .arrow
    var selectedColor: NSColor = .red
    var strokeWidth: CGFloat = 3.0
    var selectedAnnotationId: UUID?
    var onDeleteSelected: (() -> Void)?
    var onColorPicked: ((Color, String) -> Void)?
    var onTextAdded: ((String, CGPoint) -> Void)?
    var sourceImage: CGImage?

    private var trackingArea: NSTrackingArea?
    private var textField: NSTextField?
    private var textEditingPosition: CGPoint?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        return true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()

        if let trackingArea = trackingArea {
            removeTrackingArea(trackingArea)
        }

        trackingArea = NSTrackingArea(
            rect: bounds,
            options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
            owner: self,
            userInfo: nil
        )

        if let trackingArea = trackingArea {
            addTrackingArea(trackingArea)
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.makeFirstResponder(self)
    }

    // MARK: - Inline Text Editing
    func startTextEditing(at point: CGPoint, color: NSColor) {
        // Remove existing text field if any
        textField?.removeFromSuperview()

        textEditingPosition = point

        let field = NSTextField(frame: NSRect(x: point.x, y: point.y - 10, width: 200, height: 24))
        field.font = NSFont.systemFont(ofSize: 16, weight: .medium)
        field.textColor = color
        field.backgroundColor = NSColor.white.withAlphaComponent(0.9)
        field.isBordered = true
        field.bezelStyle = .roundedBezel
        field.focusRingType = .none
        field.placeholderString = "Type text..."
        field.delegate = self
        field.target = self
        field.action = #selector(textFieldDidFinish(_:))

        addSubview(field)
        field.becomeFirstResponder()
        textField = field
    }

    @objc private func textFieldDidFinish(_ sender: NSTextField) {
        finishTextEditing()
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        finishTextEditing()
    }

    private func finishTextEditing() {
        guard let field = textField, let position = textEditingPosition else { return }

        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty {
            onTextAdded?(text, position)
        }

        field.removeFromSuperview()
        textField = nil
        textEditingPosition = nil
        window?.makeFirstResponder(self)
        needsDisplay = true
    }

    override func mouseMoved(with event: NSEvent) {
        let location = convert(event.locationInWindow, from: nil)

        // Update cursor based on hover state over selected annotation
        if selectedTool == .select, let selectedId = selectedAnnotationId,
           let annotation = annotations.first(where: { $0.id == selectedId }) {
            if isPointInsideAnnotation(location, annotation: annotation) {
                NSCursor.openHand.set()
            } else {
                NSCursor.arrow.set()
            }
        } else {
            NSCursor.arrow.set()
        }

        pickColorAt(location)
    }

    private func isPointInsideAnnotation(_ point: CGPoint, annotation: Annotation) -> Bool {
        let tolerance: CGFloat = 10
        let start = annotation.startPoint
        let end = annotation.endPoint

        switch annotation.type {
        case .arrow, .line:
            return isPointNearLine(point: point, lineStart: start, lineEnd: end, tolerance: tolerance)
        case .rectangle, .blur, .highlight, .pixelate:
            let rect = CGRect(
                x: min(start.x, end.x) - tolerance,
                y: min(start.y, end.y) - tolerance,
                width: abs(end.x - start.x) + tolerance * 2,
                height: abs(end.y - start.y) + tolerance * 2
            )
            return rect.contains(point)
        case .stepCounter:
            let radius: CGFloat = max(annotation.strokeWidth * 2, 16) + tolerance
            let distance = hypot(point.x - start.x, point.y - start.y)
            return distance <= radius
        case .ellipse:
            let rect = CGRect(
                x: min(start.x, end.x),
                y: min(start.y, end.y),
                width: abs(end.x - start.x),
                height: abs(end.y - start.y)
            )
            return rect.insetBy(dx: -tolerance, dy: -tolerance).contains(point)
        case .text:
            let textRect = CGRect(x: start.x - tolerance, y: start.y - tolerance, width: 100 + tolerance * 2, height: 30 + tolerance * 2)
            return textRect.contains(point)
        case .freehand, .erase:
            for pathPoint in annotation.points {
                if abs(pathPoint.x - point.x) < tolerance && abs(pathPoint.y - point.y) < tolerance {
                    return true
                }
            }
            return false
        case .select:
            return false
        }
    }

    private func isPointNearLine(point: CGPoint, lineStart: CGPoint, lineEnd: CGPoint, tolerance: CGFloat) -> Bool {
        let dx = lineEnd.x - lineStart.x
        let dy = lineEnd.y - lineStart.y
        let lengthSquared = dx * dx + dy * dy

        if lengthSquared == 0 {
            return hypot(point.x - lineStart.x, point.y - lineStart.y) < tolerance
        }

        let t = max(0, min(1, ((point.x - lineStart.x) * dx + (point.y - lineStart.y) * dy) / lengthSquared))
        let nearestX = lineStart.x + t * dx
        let nearestY = lineStart.y + t * dy
        let distance = hypot(point.x - nearestX, point.y - nearestY)

        return distance < tolerance
    }

    private func pickColorAt(_ point: CGPoint) {
        // The canvas exactly overlays the fitted screenshot, so sample the source pixels directly
        guard let image = sourceImage, bounds.width > 0, bounds.height > 0 else { return }
        let pixelX = Int(point.x / bounds.width * CGFloat(image.width))
        let pixelY = Int(point.y / bounds.height * CGFloat(image.height))
        guard let (r, g, b) = image.rgbComponents(atPixelX: pixelX, y: pixelY) else { return }

        let color = Color(
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0
        )
        let hex = String(format: "#%02X%02X%02X", r, g, b)
        onColorPicked?(color, hex)
    }

    var onUndo: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        // Handle Delete and Backspace keys
        if event.keyCode == 51 || event.keyCode == 117 { // Backspace or Delete
            if selectedAnnotationId != nil {
                onDeleteSelected?()
                return
            }
        }
        super.keyDown(with: event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // Handle CMD+Z for undo
        if event.modifierFlags.contains(.command) && event.charactersIgnoringModifiers == "z" {
            onUndo?()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        guard let context = NSGraphicsContext.current?.cgContext else { return }

        // Draw all completed annotations
        for annotation in annotations {
            drawAnnotation(annotation, in: context)

            // Draw selection highlight if this annotation is selected
            if annotation.id == selectedAnnotationId {
                drawSelectionHighlight(for: annotation, in: context)
            }
        }

        // Draw current annotation being created
        if let current = currentAnnotation {
            drawAnnotation(current, in: context)
        }
    }

    private func drawSelectionHighlight(for annotation: Annotation, in context: CGContext) {
        let selectionColor = NSColor.systemBlue.cgColor
        context.setStrokeColor(selectionColor)
        context.setLineWidth(2)
        context.setLineDash(phase: 0, lengths: [5, 3])

        let bounds = getAnnotationBounds(annotation)
        let selectionRect = bounds.insetBy(dx: -6, dy: -6)

        context.stroke(selectionRect)

        // Draw corner handles
        let handleSize: CGFloat = 8
        context.setFillColor(NSColor.white.cgColor)
        context.setLineDash(phase: 0, lengths: [])

        let corners = [
            CGPoint(x: selectionRect.minX, y: selectionRect.minY),
            CGPoint(x: selectionRect.maxX, y: selectionRect.minY),
            CGPoint(x: selectionRect.minX, y: selectionRect.maxY),
            CGPoint(x: selectionRect.maxX, y: selectionRect.maxY)
        ]

        for corner in corners {
            let handleRect = CGRect(
                x: corner.x - handleSize / 2,
                y: corner.y - handleSize / 2,
                width: handleSize,
                height: handleSize
            )
            context.fill(handleRect)
            context.stroke(handleRect)
        }

        // Reset line dash
        context.setLineDash(phase: 0, lengths: [])
    }

    private func getAnnotationBounds(_ annotation: Annotation) -> CGRect {
        let start = annotation.startPoint
        let end = annotation.endPoint

        switch annotation.type {
        case .arrow, .line:
            return CGRect(
                x: min(start.x, end.x),
                y: min(start.y, end.y),
                width: abs(end.x - start.x),
                height: abs(end.y - start.y)
            )
        case .rectangle, .ellipse, .blur, .highlight, .pixelate:
            return CGRect(
                x: min(start.x, end.x),
                y: min(start.y, end.y),
                width: abs(end.x - start.x),
                height: abs(end.y - start.y)
            )
        case .stepCounter:
            let radius: CGFloat = max(annotation.strokeWidth * 2, 16)
            return CGRect(
                x: start.x - radius,
                y: start.y - radius,
                width: radius * 2,
                height: radius * 2
            )
        case .text:
            return CGRect(x: start.x, y: start.y, width: 100, height: 30)
        case .freehand, .erase:
            guard !annotation.points.isEmpty else {
                return CGRect(origin: start, size: .zero)
            }
            var minX = annotation.points[0].x
            var maxX = annotation.points[0].x
            var minY = annotation.points[0].y
            var maxY = annotation.points[0].y
            for point in annotation.points {
                minX = min(minX, point.x)
                maxX = max(maxX, point.x)
                minY = min(minY, point.y)
                maxY = max(maxY, point.y)
            }
            return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        case .select:
            return .zero
        }
    }

    private func drawAnnotation(_ annotation: Annotation, in context: CGContext) {
        context.setStrokeColor(annotation.color.cgColor)
        context.setFillColor(annotation.color.cgColor)
        context.setLineWidth(annotation.strokeWidth)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        let start = annotation.startPoint
        let end = annotation.endPoint

        switch annotation.type {
        case .arrow:
            drawArrow(from: start, to: end, in: context, strokeWidth: annotation.strokeWidth)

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
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: 16, weight: .medium),
                    .foregroundColor: annotation.color
                ]
                let string = NSAttributedString(string: text, attributes: attributes)
                string.draw(at: start)
            }

        case .blur:
            // Draw blur effect preview (crosshatch pattern to indicate blur)
            let rect = CGRect(
                x: min(start.x, end.x),
                y: min(start.y, end.y),
                width: abs(end.x - start.x),
                height: abs(end.y - start.y)
            )
            drawRedactionPreview(in: context, rect: rect, style: annotation.redactionStyle, intensity: annotation.redactionIntensity)

        case .pixelate:
            // Draw pixelate effect preview (grid pattern to indicate pixelation)
            let rect = CGRect(
                x: min(start.x, end.x),
                y: min(start.y, end.y),
                width: abs(end.x - start.x),
                height: abs(end.y - start.y)
            )
            drawRedactionPreview(in: context, rect: rect, style: .pixelate, intensity: annotation.redactionIntensity)

        case .stepCounter:
            drawStepCounter(annotation: annotation, in: context)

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
            context.move(to: annotation.points[0])
            for i in 1..<annotation.points.count {
                context.addLine(to: annotation.points[i])
            }
            context.strokePath()

        case .erase:
            // Erase is handled differently - it removes parts of annotations
            // For now, draw a white/background colored stroke
            context.setStrokeColor(NSColor.white.cgColor)
            context.setLineWidth(annotation.strokeWidth * 3) // Wider eraser
            guard annotation.points.count > 1 else { return }
            context.move(to: annotation.points[0])
            for i in 1..<annotation.points.count {
                context.addLine(to: annotation.points[i])
            }
            context.strokePath()

        case .select:
            break
        }
    }

    private func drawArrow(from start: CGPoint, to end: CGPoint, in context: CGContext, strokeWidth: CGFloat) {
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

    // MARK: - Step Counter Drawing
    private func drawStepCounter(annotation: Annotation, in context: CGContext) {
        let center = annotation.startPoint
        let stepNumber = annotation.stepNumber ?? 1
        let format = annotation.stepCounterFormat
        let displayText = format.format(stepNumber)

        // Calculate circle size based on text
        let fontSize = annotation.fontSize
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: fontSize, weight: .bold),
            .foregroundColor: NSColor.white
        ]
        let textSize = (displayText as NSString).size(withAttributes: attributes)
        let circleRadius = max(textSize.width, textSize.height) / 2 + 10

        // Draw filled circle
        let circleRect = CGRect(
            x: center.x - circleRadius,
            y: center.y - circleRadius,
            width: circleRadius * 2,
            height: circleRadius * 2
        )

        context.setFillColor(annotation.color.cgColor)
        context.fillEllipse(in: circleRect)

        // Draw white border
        context.setStrokeColor(NSColor.white.cgColor)
        context.setLineWidth(2)
        context.strokeEllipse(in: circleRect)

        // Draw number/letter
        let textRect = CGRect(
            x: center.x - textSize.width / 2,
            y: center.y - textSize.height / 2,
            width: textSize.width,
            height: textSize.height
        )
        let attributedString = NSAttributedString(string: displayText, attributes: attributes)
        attributedString.draw(in: textRect)
    }

    // MARK: - Redaction Preview Drawing
    private func drawRedactionPreview(in context: CGContext, rect: CGRect, style: RedactionStyle, intensity: CGFloat) {
        switch style {
        case .blur:
            // Draw crosshatch pattern to indicate blur
            context.saveGState()
            context.clip(to: rect)

            // Semi-transparent fill
            context.setFillColor(NSColor.gray.withAlphaComponent(0.4 * intensity).cgColor)
            context.fill(rect)

            // Crosshatch lines
            context.setStrokeColor(NSColor.gray.withAlphaComponent(0.6).cgColor)
            context.setLineWidth(1)

            let spacing: CGFloat = 8
            // Diagonal lines one direction
            var x = rect.minX - rect.height
            while x < rect.maxX {
                context.move(to: CGPoint(x: x, y: rect.maxY))
                context.addLine(to: CGPoint(x: x + rect.height, y: rect.minY))
                x += spacing
            }
            context.strokePath()

            // Border
            context.setStrokeColor(NSColor.systemBlue.withAlphaComponent(0.5).cgColor)
            context.setLineWidth(2)
            context.setLineDash(phase: 0, lengths: [4, 4])
            context.stroke(rect)

            context.restoreGState()

        case .pixelate:
            // Draw grid pattern to indicate pixelation
            context.saveGState()
            context.clip(to: rect)

            let blockSize: CGFloat = max(8, 20 * (1 - intensity))

            // Draw checkerboard-like pattern
            var y = rect.minY
            var rowIndex = 0
            while y < rect.maxY {
                var x = rect.minX
                var colIndex = rowIndex % 2
                while x < rect.maxX {
                    let blockRect = CGRect(x: x, y: y, width: blockSize, height: blockSize)
                    let shade = colIndex % 2 == 0 ? 0.3 : 0.5
                    context.setFillColor(NSColor.gray.withAlphaComponent(shade * intensity).cgColor)
                    context.fill(blockRect)
                    x += blockSize
                    colIndex += 1
                }
                y += blockSize
                rowIndex += 1
            }

            // Border
            context.setStrokeColor(NSColor.systemOrange.withAlphaComponent(0.5).cgColor)
            context.setLineWidth(2)
            context.setLineDash(phase: 0, lengths: [4, 4])
            context.stroke(rect)

            context.restoreGState()

        case .solidBlack:
            context.setFillColor(NSColor.black.cgColor)
            context.fill(rect)

        case .solidWhite:
            context.setFillColor(NSColor.white.cgColor)
            context.fill(rect)
            context.setStrokeColor(NSColor.gray.cgColor)
            context.setLineWidth(1)
            context.stroke(rect)
        }
    }

    override func mouseDown(with event: NSEvent) {
        let location = convert(event.locationInWindow, from: nil)

        // Show closed hand cursor if clicking on selected annotation
        if selectedTool == .select, let selectedId = selectedAnnotationId,
           let annotation = annotations.first(where: { $0.id == selectedId }),
           isPointInsideAnnotation(location, annotation: annotation) {
            NSCursor.closedHand.set()
        }

        delegate?.didStartDrawing(at: location)
    }

    override func mouseDragged(with event: NSEvent) {
        let location = convert(event.locationInWindow, from: nil)
        delegate?.didContinueDrawing(at: location)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let location = convert(event.locationInWindow, from: nil)
        delegate?.didEndDrawing(at: location)

        // Reset cursor after drag
        if selectedTool == .select {
            NSCursor.arrow.set()
        }

        needsDisplay = true
    }
}
