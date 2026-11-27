import SwiftUI
import AppKit

// MARK: - Annotation Canvas View
struct AnnotationCanvasView: NSViewRepresentable {
    let sourceImageData: Data
    @Binding var annotations: [Annotation]
    @Binding var currentAnnotation: Annotation?
    @Binding var selectedAnnotationId: UUID?
    /// Normalized crop (0...1, top-left origin)
    @Binding var cropRect: CGRect?
    let selectedTool: AnnotationType
    let selectedColor: NSColor
    let strokeWidth: CGFloat
    let redactionStyle: RedactionStyle
    let onDeleteSelected: () -> Void
    let onUndo: () -> Void
    let onRedo: () -> Void
    let onSelectTool: (AnnotationType) -> Void
    var onColorPicked: ((Color, String) -> Void)?
    var onTextAdded: ((String, CGPoint) -> Void)?
    var onTextEdited: ((UUID, String) -> Void)?

    func makeNSView(context: Context) -> AnnotationCanvasNSView {
        let view = AnnotationCanvasNSView()
        view.delegate = context.coordinator
        context.coordinator.canvasView = view
        if let source = CGImageSourceCreateWithData(sourceImageData as CFData, nil) {
            view.sourceImage = CGImageSourceCreateImageAtIndex(source, 0, nil)
        }
        update(view)
        return view
    }

    func updateNSView(_ nsView: AnnotationCanvasNSView, context: Context) {
        context.coordinator.parent = self
        update(nsView)
    }

    private func update(_ view: AnnotationCanvasNSView) {
        view.annotations = annotations
        view.currentAnnotation = currentAnnotation
        view.selectedTool = selectedTool
        view.selectedColor = selectedColor
        view.selectedAnnotationId = selectedAnnotationId
        view.cropRect = cropRect
        view.onDeleteSelected = onDeleteSelected
        view.onUndo = onUndo
        view.onRedo = onRedo
        view.onSelectTool = onSelectTool
        view.onColorPicked = onColorPicked
        view.onTextAdded = onTextAdded
        view.onTextEdited = onTextEdited
        view.needsDisplay = true
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    // MARK: - Coordinator (gesture handling)

    class Coordinator: NSObject, AnnotationCanvasDelegate {
        private enum Gesture {
            case none
            case drawing
            case moving(id: UUID, last: CGPoint)
            case resizing(id: UUID, handle: ResizeHandle)
            case erasing
            case cropping(start: CGPoint)
        }

        var parent: AnnotationCanvasView
        weak var canvasView: AnnotationCanvasNSView?
        private var gesture: Gesture = .none

        init(_ parent: AnnotationCanvasView) {
            self.parent = parent
        }

        private func index(of id: UUID) -> Int? {
            parent.annotations.firstIndex { $0.id == id }
        }

        /// Topmost annotation under the point (later in the array draws on top)
        private func annotation(at point: CGPoint) -> Annotation? {
            parent.annotations.last { $0.contains(point) }
        }

        func didStartDrawing(at point: CGPoint, clickCount: Int) {
            switch parent.selectedTool {
            case .select:
                if let id = parent.selectedAnnotationId, let i = index(of: id) {
                    let selected = parent.annotations[i]
                    if let handle = selected.handle(at: point) {
                        gesture = .resizing(id: id, handle: handle)
                        return
                    }
                }
                guard let hit = annotation(at: point) else {
                    parent.selectedAnnotationId = nil
                    gesture = .none
                    return
                }
                parent.selectedAnnotationId = hit.id
                if clickCount == 2, hit.type == .text {
                    canvasView?.startTextEditing(at: hit.startPoint, color: hit.color, editing: hit)
                    gesture = .none
                } else {
                    gesture = .moving(id: hit.id, last: point)
                }

            case .text:
                canvasView?.startTextEditing(at: point, color: parent.selectedColor, editing: nil)

            case .erase:
                parent.selectedAnnotationId = nil
                gesture = .erasing
                erase(at: point)

            case .crop:
                parent.selectedAnnotationId = nil
                gesture = .cropping(start: point)
                canvasView?.pendingCrop = CGRect(origin: point, size: .zero)

            default:
                parent.selectedAnnotationId = nil
                var annotation = Annotation(
                    type: parent.selectedTool,
                    startPoint: point,
                    endPoint: point,
                    color: parent.selectedColor,
                    strokeWidth: parent.strokeWidth,
                    redactionStyle: parent.redactionStyle,
                    zIndex: parent.annotations.count
                )
                if parent.selectedTool == .freehand {
                    annotation.points = [point]
                }
                if parent.selectedTool == .stepCounter {
                    annotation.stepNumber = parent.annotations.filter { $0.type == .stepCounter }.count + 1
                }
                parent.currentAnnotation = annotation
                gesture = .drawing
            }
        }

        func didContinueDrawing(at point: CGPoint) {
            switch gesture {
            case .moving(let id, let last):
                guard let i = index(of: id) else { return }
                parent.annotations[i] = parent.annotations[i].moved(by: CGVector(dx: point.x - last.x, dy: point.y - last.y))
                gesture = .moving(id: id, last: point)
            case .resizing(let id, let handle):
                guard let i = index(of: id) else { return }
                parent.annotations[i] = parent.annotations[i].resized(handle, to: point)
            case .erasing:
                erase(at: point)
            case .cropping(let start):
                canvasView?.pendingCrop = Self.rect(from: start, to: point)
            case .drawing:
                if parent.currentAnnotation?.type == .freehand {
                    parent.currentAnnotation?.points.append(point)
                }
                parent.currentAnnotation?.endPoint = point
            case .none:
                break
            }
        }

        func didEndDrawing(at point: CGPoint) {
            defer { gesture = .none }
            switch gesture {
            case .cropping(let start):
                canvasView?.pendingCrop = nil
                guard let bounds = canvasView?.bounds, bounds.width > 0, bounds.height > 0 else { return }
                let r = Self.rect(from: start, to: point).intersection(bounds)
                guard r.width > 10, r.height > 10 else { return }
                parent.cropRect = CGRect(
                    x: r.minX / bounds.width,
                    y: r.minY / bounds.height,
                    width: r.width / bounds.width,
                    height: r.height / bounds.height
                )
            case .drawing:
                guard var annotation = parent.currentAnnotation else { return }
                annotation.endPoint = point
                if annotation.type == .freehand {
                    annotation.points.append(point)
                }
                let hasSize = annotation.rect.width > 5 || annotation.rect.height > 5
                let hasStroke = annotation.type == .freehand && annotation.points.count > 2
                if hasSize || hasStroke || annotation.type == .stepCounter {
                    parent.annotations.append(annotation)
                }
                parent.currentAnnotation = nil
            default:
                didContinueDrawing(at: point)
            }
        }

        private func erase(at point: CGPoint) {
            guard let hit = annotation(at: point) else { return }
            parent.annotations.removeAll { $0.id == hit.id }
        }

        private static func rect(from a: CGPoint, to b: CGPoint) -> CGRect {
            CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
        }
    }
}

// MARK: - Canvas Delegate Protocol
protocol AnnotationCanvasDelegate: AnyObject {
    func didStartDrawing(at point: CGPoint, clickCount: Int)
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
    var selectedAnnotationId: UUID?
    var cropRect: CGRect?
    /// Crop being dragged out, in canvas coordinates
    var pendingCrop: CGRect? {
        didSet { needsDisplay = true }
    }
    var sourceImage: CGImage?

    var onDeleteSelected: (() -> Void)?
    var onUndo: (() -> Void)?
    var onRedo: (() -> Void)?
    var onSelectTool: ((AnnotationType) -> Void)?
    var onColorPicked: ((Color, String) -> Void)?
    var onTextAdded: ((String, CGPoint) -> Void)?
    var onTextEdited: ((UUID, String) -> Void)?

    private let redactionCache = RedactionCache()
    private var trackingArea: NSTrackingArea?
    private var textField: NSTextField?
    private var textEditingPosition: CGPoint?
    private var textEditingId: UUID?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.makeFirstResponder(self)
    }

    // MARK: - Inline Text Editing

    func startTextEditing(at point: CGPoint, color: NSColor, editing annotation: Annotation?) {
        textField?.removeFromSuperview()
        textEditingPosition = point
        textEditingId = annotation?.id

        let field = NSTextField(frame: NSRect(x: point.x, y: point.y - 4, width: 220, height: 24))
        field.font = NSFont.systemFont(ofSize: annotation?.fontSize ?? 16, weight: .medium)
        field.textColor = color
        field.backgroundColor = NSColor.white.withAlphaComponent(0.9)
        field.isBordered = true
        field.bezelStyle = .roundedBezel
        field.focusRingType = .none
        field.placeholderString = "Type text..."
        field.stringValue = annotation?.text ?? ""
        field.delegate = self
        field.target = self
        field.action = #selector(textFieldDidFinish(_:))

        addSubview(field)
        window?.makeFirstResponder(field)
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

        if let id = textEditingId {
            // Clearing an existing text removes it
            onTextEdited?(id, text)
        } else if !text.isEmpty {
            onTextAdded?(text, position)
        }

        field.removeFromSuperview()
        textField = nil
        textEditingPosition = nil
        textEditingId = nil
        window?.makeFirstResponder(self)
        needsDisplay = true
    }

    // MARK: - Mouse

    override func mouseMoved(with event: NSEvent) {
        let location = convert(event.locationInWindow, from: nil)
        updateCursor(at: location)
        pickColorAt(location)
    }

    private func updateCursor(at location: CGPoint) {
        switch selectedTool {
        case .select:
            if let selected = selectedAnnotation, selected.handle(at: location) != nil {
                NSCursor.crosshair.set()
            } else if annotations.last(where: { $0.contains(location) }) != nil {
                NSCursor.openHand.set()
            } else {
                NSCursor.arrow.set()
            }
        case .text:
            NSCursor.iBeam.set()
        case .erase:
            NSCursor.pointingHand.set()
        default:
            NSCursor.crosshair.set()
        }
    }

    private var selectedAnnotation: Annotation? {
        guard let selectedAnnotationId else { return nil }
        return annotations.first { $0.id == selectedAnnotationId }
    }

    override func mouseDown(with event: NSEvent) {
        let location = convert(event.locationInWindow, from: nil)
        delegate?.didStartDrawing(at: location, clickCount: event.clickCount)
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let location = convert(event.locationInWindow, from: nil)
        delegate?.didContinueDrawing(at: location)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let location = convert(event.locationInWindow, from: nil)
        delegate?.didEndDrawing(at: location)
        updateCursor(at: location)
        needsDisplay = true
    }

    private func pickColorAt(_ point: CGPoint) {
        // The canvas exactly overlays the fitted screenshot, so sample the source pixels directly
        guard let image = sourceImage, bounds.width > 0, bounds.height > 0 else { return }
        let pixelX = Int(point.x / bounds.width * CGFloat(image.width))
        let pixelY = Int(point.y / bounds.height * CGFloat(image.height))
        guard let (r, g, b) = image.rgbComponents(atPixelX: pixelX, y: pixelY) else { return }

        let color = Color(red: Double(r) / 255.0, green: Double(g) / 255.0, blue: Double(b) / 255.0)
        onColorPicked?(color, String(format: "#%02X%02X%02X", r, g, b))
    }

    // MARK: - Keyboard

    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control])

        switch event.keyCode {
        case 51, 117: // Backspace, Delete
            if selectedAnnotationId != nil {
                onDeleteSelected?()
                return
            }
        case 53: // Escape
            pendingCrop = nil
            onSelectTool?(.select)
            return
        default:
            if modifiers.isEmpty,
               let key = event.charactersIgnoringModifiers?.lowercased().first,
               let tool = AnnotationType.tool(forShortcut: key) {
                onSelectTool?(tool)
                return
            }
        }
        super.keyDown(with: event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.modifierFlags.contains(.command), event.charactersIgnoringModifiers?.lowercased() == "z" else {
            return super.performKeyEquivalent(with: event)
        }
        if event.modifierFlags.contains(.shift) {
            onRedo?()
        } else {
            onUndo?()
        }
        return true
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let context = NSGraphicsContext.current?.cgContext else { return }

        // Same drawer as the exporter, so the preview matches the saved image exactly
        let drawer = AnnotationDrawer(
            source: sourceImage,
            pixelsPerUnitX: bounds.width > 0 ? CGFloat(sourceImage?.width ?? 0) / bounds.width : 1,
            pixelsPerUnitY: bounds.height > 0 ? CGFloat(sourceImage?.height ?? 0) / bounds.height : 1,
            drawsSourceUnderEffects: true,
            cache: redactionCache
        )
        drawer.draw(annotations + [currentAnnotation].compactMap { $0 }, in: context, area: bounds)

        if let selectedAnnotation {
            drawSelection(for: selectedAnnotation, in: context)
        }
        drawCropOverlay(in: context)
    }

    private func drawSelection(for annotation: Annotation, in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }

        context.setStrokeColor(NSColor.systemBlue.cgColor)
        context.setLineWidth(1.5)
        context.setLineDash(phase: 0, lengths: [5, 3])
        context.stroke(annotation.bounds.insetBy(dx: -4, dy: -4))
        context.setLineDash(phase: 0, lengths: [])

        let handleSize: CGFloat = 9
        for (_, point) in annotation.resizeHandles {
            let handle = CGRect(x: point.x - handleSize / 2, y: point.y - handleSize / 2, width: handleSize, height: handleSize)
            context.setFillColor(NSColor.white.cgColor)
            context.fillEllipse(in: handle)
            context.setStrokeColor(NSColor.systemBlue.cgColor)
            context.strokeEllipse(in: handle)
        }
    }

    private func drawCropOverlay(in context: CGContext) {
        let crop: CGRect
        if let pendingCrop {
            crop = pendingCrop
        } else if let cropRect {
            crop = CGRect(
                x: cropRect.minX * bounds.width,
                y: cropRect.minY * bounds.height,
                width: cropRect.width * bounds.width,
                height: cropRect.height * bounds.height
            )
        } else {
            return
        }

        context.saveGState()
        defer { context.restoreGState() }
        let path = CGMutablePath()
        path.addRect(bounds)
        path.addRect(crop)
        context.addPath(path)
        context.setFillColor(NSColor.black.withAlphaComponent(0.5).cgColor)
        context.fillPath(using: .evenOdd)

        context.setStrokeColor(NSColor.white.cgColor)
        context.setLineWidth(1.5)
        context.setLineDash(phase: 0, lengths: [6, 4])
        context.stroke(crop)
    }
}
