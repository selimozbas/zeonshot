import SwiftUI
import AppKit
import os

struct AnnotationEditorView: View {
    @Environment(\.settingsManager) private var settingsManager
    @Environment(\.captureService) private var captureService
    // All data is passed as simple value types - no Screenshot struct
    let screenshotId: UUID
    let screenshotCapturedAt: Date
    let screenshotCaptureType: CaptureType
    let screenshotImageSize: CGSize
    let screenshotExtractedText: String?
    let screenshotAiDescription: String?

    // Image stored as Data - completely independent bytes
    @State private var imageData: Data

    let onSave: @MainActor (Screenshot) -> Bool
    let onCancel: () -> Void

    // Computed property creates fresh NSImage each time
    private var displayImage: NSImage {
        NSImage(data: imageData) ?? NSImage(size: NSSize(width: 1, height: 1))
    }

    // New initializer that takes raw data directly - no Screenshot parameter
    init(
        screenshotId: UUID,
        imageData: Data,
        imageSize: CGSize,
        capturedAt: Date,
        captureType: CaptureType,
        annotations: [Annotation],
        extractedText: String?,
        aiDescription: String?,
        cropRect: CGRect? = nil,
        annotationCanvasSize: CGSize? = nil,
        onSave: @escaping @MainActor (Screenshot) -> Bool,
        onCancel: @escaping () -> Void
    ) {
        self.screenshotId = screenshotId
        self.screenshotCapturedAt = capturedAt
        self.screenshotCaptureType = captureType
        self.screenshotImageSize = imageSize
        self.screenshotExtractedText = extractedText
        self.screenshotAiDescription = aiDescription
        self.onSave = onSave
        self.onCancel = onCancel

        // Store the PNG data directly - it's already independent bytes
        _imageData = State(initialValue: imageData)
        _annotations = State(initialValue: annotations)
        _cropRect = State(initialValue: cropRect)
        _annotationSpaceSize = State(initialValue: annotationCanvasSize)
    }

    // Keep old initializer for compatibility but convert to new format
    init(screenshot: Screenshot, onSave: @escaping @MainActor (Screenshot) -> Bool, onCancel: @escaping () -> Void) {
        self.init(
            screenshotId: screenshot.id,
            imageData: Data(screenshot.pngData),  // Force copy
            imageSize: screenshot.imageSize,
            capturedAt: screenshot.capturedAt,
            captureType: screenshot.captureType,
            annotations: screenshot.annotations,
            extractedText: screenshot.extractedText,
            aiDescription: screenshot.aiDescription,
            cropRect: screenshot.cropRect,
            annotationCanvasSize: screenshot.annotationCanvasSize,
            onSave: onSave,
            onCancel: onCancel
        )
    }

    // Reconstruct Screenshot when saving - use PNG data directly
    private func createScreenshot() -> Screenshot {
        return Screenshot(
            id: screenshotId,
            pngData: imageData,
            imageSize: screenshotImageSize,
            capturedAt: screenshotCapturedAt,
            captureType: screenshotCaptureType,
            annotations: annotations,
            extractedText: screenshotExtractedText,
            aiDescription: screenshotAiDescription,
            cropRect: cropRect,
            annotationCanvasSize: imageSize
        )
    }

    @State private var selectedTool: AnnotationType = .arrow
    @State private var selectedColor: Color = .red
    @State private var strokeWidth: CGFloat = 3.0
    @State private var isColorPickerHovered = false
    @State private var actualImageSize: CGSize = .zero
    @State private var annotations: [Annotation]
    @State private var currentAnnotation: Annotation?
    @State private var imageSize: CGSize = .zero
    @State private var zoom: CGFloat = 1.0
    @State private var selectedAnnotationId: UUID? = nil
    @State private var isPerformingOCR = false
    @State private var ocrResult: String? = nil
    @State private var showOCRResult = false
    @State private var isDescribingImage = false
    @State private var aiDescriptionResult: String? = nil
    @State private var aiDescriptionIsError = false
    @State private var showAIDescription = false
    @State private var hasLLMApiKey = false

    // HUD feedback state
    @State private var showCopiedHUD = false
    @State private var showSavedHUD = false
    @State private var hudMessage: String = ""

    // Color picker state
    @State private var hoveredColor: Color? = nil
    @State private var hoveredColorHex: String = ""

    // Backdrop state
    @State private var showBackdropPanel = false
    @State private var backdropEnabled = false
    @State private var backdropType: BackdropType = .solid
    @State private var selectedSolidColor: Color = .blue
    @State private var selectedGradient: GradientPreset = .oceanBlue
    @State private var gradientDirection: GradientDirection = .linear
    @State private var shadowEnabled = false
    @State private var shadowBlur: CGFloat = 20
    @State private var shadowOffset: CGFloat = 10
    @State private var shadowOpacity: CGFloat = 0.3
    @State private var innerRadius: CGFloat = 12
    @State private var outerRadius: CGFloat = 20

    // Crop, redaction, text and history
    /// Normalized crop (0...1, top-left origin)
    @State private var cropRect: CGRect?
    @State private var redactionStyle: RedactionStyle = .blur
    @State private var textBackground = false
    @State private var history = EditorHistory()
    @State private var pendingSnapshot: EditorHistory.Snapshot?
    @State private var isRestoringHistory = false
    @State private var isDetectingSensitiveData = false
    /// Canvas size the incoming annotations were drawn at; they're rescaled once the canvas is laid out
    @State private var annotationSpaceSize: CGSize?

    private let colors: [Color] = [
        .red, .orange, .yellow, .green, .blue, .purple, .pink, .white, .black
    ]

    private func deleteSelectedAnnotation() {
        if let selectedId = selectedAnnotationId {
            annotations.removeAll { $0.id == selectedId }
            selectedAnnotationId = nil
        }
    }

    private func updateSelectedAnnotationStrokeWidth(_ newWidth: CGFloat) {
        if let selectedId = selectedAnnotationId,
           let index = annotations.firstIndex(where: { $0.id == selectedId }) {
            annotations[index].strokeWidth = newWidth
        }
    }

    private func updateSelectedAnnotationColor(_ newColor: Color) {
        if let selectedId = selectedAnnotationId,
           let index = annotations.firstIndex(where: { $0.id == selectedId }) {
            annotations[index].color = NSColor(newColor)
        }
    }

    // MARK: - Layer Management (Z-Order)

    /// Bring selected annotation forward (one layer up)
    private func bringForward() {
        guard let selectedId = selectedAnnotationId,
              let index = annotations.firstIndex(where: { $0.id == selectedId }),
              index < annotations.count - 1 else { return }

        annotations.swapAt(index, index + 1)
        updateZIndices()
    }

    /// Send selected annotation backward (one layer down)
    private func sendBackward() {
        guard let selectedId = selectedAnnotationId,
              let index = annotations.firstIndex(where: { $0.id == selectedId }),
              index > 0 else { return }

        annotations.swapAt(index, index - 1)
        updateZIndices()
    }

    /// Bring selected annotation to front (top layer)
    private func bringToFront() {
        guard let selectedId = selectedAnnotationId,
              let index = annotations.firstIndex(where: { $0.id == selectedId }) else { return }

        let annotation = annotations.remove(at: index)
        annotations.append(annotation)
        updateZIndices()
    }

    /// Send selected annotation to back (bottom layer)
    private func sendToBack() {
        guard let selectedId = selectedAnnotationId,
              let index = annotations.firstIndex(where: { $0.id == selectedId }) else { return }

        let annotation = annotations.remove(at: index)
        annotations.insert(annotation, at: 0)
        updateZIndices()
    }

    /// Update z-index values based on array position
    private func updateZIndices() {
        for (index, _) in annotations.enumerated() {
            annotations[index].zIndex = index
        }
    }

    /// Get current step counter number (for auto-increment)
    private func getNextStepNumber() -> Int {
        let stepAnnotations = annotations.filter { $0.type == .stepCounter }
        return stepAnnotations.count + 1
    }

    var body: some View {
        VStack(spacing: 0) {
            // Toolbar
            toolbar
                .frame(height: 60)

            Divider()

            // Main content area with canvas and optional backdrop panel
            HStack(spacing: 0) {
                // Canvas area - fills remaining space
                ZStack {
                    // Background pattern
                    CanvasBackground()

                    GeometryReader { geometry in
                        let availableWidth = geometry.size.width - 48
                        let availableHeight = geometry.size.height - 48

                        ScrollView([.horizontal, .vertical], showsIndicators: true) {
                            ZStack {
                                // Backdrop (if enabled)
                                if backdropEnabled {
                                    backdropView
                                }

                                // Screenshot image with backdrop styling
                                screenshotImageView(maxWidth: availableWidth, maxHeight: availableHeight)
                            }
                            .frame(
                                minWidth: availableWidth,
                                minHeight: availableHeight
                            )
                        }
                    }
                    .padding(24)

                }
                .clipped()
                .cmdScrollZoom(zoom: $zoom)
                .overlay(
                    // OCR result notification (placed outside clipped area)
                    Group {
                        if showOCRResult, let result = ocrResult {
                            ocrResultOverlay(result: result)
                        }
                    }
                )
                .overlay(
                    // AI description result
                    Group {
                        if showAIDescription, let result = aiDescriptionResult {
                            aiDescriptionOverlay(result: result)
                        }
                    }
                )
                .overlay(
                    // HUD feedback for copy/save actions
                    Group {
                        if showCopiedHUD || showSavedHUD {
                            hudOverlay
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                )

                // Backdrop settings panel (right side)
                if showBackdropPanel {
                    Divider()
                    backdropSettingsPanel
                }
            }

            Divider()

            // Bottom action bar
            bottomBar
                .frame(height: 50)
        }
        .frame(minWidth: 1100, idealWidth: showBackdropPanel ? 1300 : 1100, minHeight: 700)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            hasLLMApiKey = !settingsManager.settings.llmApiKey.isEmpty
        }
        .onChange(of: redactionStyle) { _, style in
            if let id = selectedAnnotationId, let index = annotations.firstIndex(where: { $0.id == id }), annotations[index].type == .blur {
                annotations[index].redactionStyle = style
            }
        }
        .onChange(of: selectedAnnotationId) { _, id in
            if let selected = annotations.first(where: { $0.id == id }), selected.type == .blur {
                redactionStyle = selected.redactionStyle
            }
        }
        .onChange(of: snapshot) { old, _ in
            if isRestoringHistory {
                isRestoringHistory = false
            } else if pendingSnapshot == nil {
                pendingSnapshot = old
            }
        }
        // A burst of changes (e.g. dragging) becomes one undo step once it settles
        .task(id: snapshot) {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            commitPendingSnapshot()
            syncClipboard()
        }
        // Each HUD hides itself; showing it again restarts the timer and closing the editor cancels it
        .task(id: showSavedHUD) { await hide($showSavedHUD, after: 2) }
        .task(id: showOCRResult) { await hide($showOCRResult, after: 3) }
        .task(id: showAIDescription) {
            if aiDescriptionIsError { await hide($showAIDescription, after: 5) }
        }
    }

    // MARK: - Screenshot Image View
    @ViewBuilder
    private func screenshotImageView(maxWidth: CGFloat, maxHeight: CGFloat) -> some View {
        // Calculate the fitted size while maintaining aspect ratio
        let imageOriginalSize = displayImage.size
        let imageAspect = imageOriginalSize.width / imageOriginalSize.height
        let containerAspect = maxWidth / maxHeight

        let fittedSize: CGSize = {
            if imageAspect > containerAspect {
                // Image is wider, constrain by width
                let width = min(imageOriginalSize.width, maxWidth)
                let height = width / imageAspect
                return CGSize(width: width, height: height)
            } else {
                // Image is taller, constrain by height
                let height = min(imageOriginalSize.height, maxHeight)
                let width = height * imageAspect
                return CGSize(width: width, height: height)
            }
        }()

        // Group image and annotations together so they scale together
        ZStack {
            Image(nsImage: displayImage)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: fittedSize.width, height: fittedSize.height)
                .background(
                    GeometryReader { imageGeometry in
                        Color.clear
                            .onAppear {
                                canvasSizeChanged(to: imageGeometry.size)
                            }
                            .onChange(of: imageGeometry.size) { _, newSize in
                                canvasSizeChanged(to: newSize)
                            }
                    }
                )
                .overlay(
                    AnnotationCanvasView(
                        sourceImageData: imageData,
                        annotations: $annotations,
                        currentAnnotation: $currentAnnotation,
                        selectedAnnotationId: $selectedAnnotationId,
                        cropRect: $cropRect,
                        selectedTool: selectedTool,
                        selectedColor: NSColor(selectedColor),
                        strokeWidth: strokeWidth,
                        redactionStyle: redactionStyle,
                        onDeleteSelected: deleteSelectedAnnotation,
                        onUndo: undo,
                        onRedo: redo,
                        onSelectTool: { tool in
                            withAnimation(.easeInOut(duration: 0.15)) { selectedTool = tool }
                        },
                        onColorPicked: { color, hex in
                            hoveredColor = color
                            hoveredColorHex = hex
                        },
                        onTextAdded: { text, position in
                            addTextAnnotationDirect(text: text, position: position)
                        },
                        onTextEdited: editText
                    )
                )
        }
        .clipShape(RoundedRectangle(cornerRadius: backdropEnabled ? innerRadius : 8))
        .overlay(
            RoundedRectangle(cornerRadius: backdropEnabled ? innerRadius : 8)
                .stroke(Color.white.opacity(0.1), lineWidth: 1)
        )
        .shadow(
            color: shadowEnabled ? .black.opacity(shadowOpacity) : .black.opacity(0.4),
            radius: shadowEnabled ? shadowBlur : 20,
            y: shadowEnabled ? shadowOffset : 5
        )
        .scaleEffect(zoom)
    }

    // MARK: - Backdrop View
    private var backdropView: some View {
        GeometryReader { geometry in
            let padding: CGFloat = 40
            let imageAspect = displayImage.size.width / displayImage.size.height
            let containerAspect = geometry.size.width / geometry.size.height

            let fittedSize: CGSize = {
                if imageAspect > containerAspect {
                    let width = geometry.size.width
                    let height = width / imageAspect
                    return CGSize(width: width, height: height)
                } else {
                    let height = geometry.size.height
                    let width = height * imageAspect
                    return CGSize(width: width, height: height)
                }
            }()

            let backdropWidth = fittedSize.width * zoom + padding * 2
            let backdropHeight = fittedSize.height * zoom + padding * 2

            Group {
                switch backdropType {
                case .solid:
                    RoundedRectangle(cornerRadius: outerRadius)
                        .fill(selectedSolidColor)
                case .gradient:
                    RoundedRectangle(cornerRadius: outerRadius)
                        .fill(selectedGradient.gradient(direction: gradientDirection))
                case .transparent:
                    // Transparent backdrop - show checkerboard pattern for preview
                    RoundedRectangle(cornerRadius: outerRadius)
                        .fill(Color.clear)
                        .background(
                            CheckerboardPattern()
                                .clipShape(RoundedRectangle(cornerRadius: outerRadius))
                        )
                }
            }
            .frame(width: backdropWidth, height: backdropHeight)
            .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
        }
    }

    private func addTextAnnotationDirect(text: String, position: CGPoint) {
        let annotation = Annotation(
            type: .text,
            startPoint: position,
            color: NSColor(selectedColor),
            text: text,
            zIndex: annotations.count,
            textBackground: textBackground
        )
        annotations.append(annotation)
    }

    private func editText(id: UUID, text: String) {
        if text.isEmpty {
            annotations.removeAll { $0.id == id }
            selectedAnnotationId = nil
        } else if let index = annotations.firstIndex(where: { $0.id == id }) {
            annotations[index].text = text
        }
    }

    // MARK: - Backdrop Settings Panel
    private var backdropSettingsPanel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Header
                HStack {
                    Text("Backdrop")
                        .font(.system(size: 15, weight: .semibold))
                    Spacer()
                    Toggle("", isOn: $backdropEnabled)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }

                if backdropEnabled {
                    // Backdrop Type
                    HStack {
                        Text("Type")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Picker("", selection: $backdropType) {
                            ForEach(BackdropType.allCases, id: \.self) { type in
                                Text(type.rawValue).tag(type)
                            }
                        }
                        .pickerStyle(.menu)
                        .frame(width: 120)
                    }

                    Divider()

                    // Colors (not shown for transparent)
                    if backdropType == .solid {
                        solidColorPicker
                    } else if backdropType == .gradient {
                        gradientPicker
                    }
                    // Transparent backdrop shows nothing here - it's just transparent

                    Divider()

                    // Shadow
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("Shadow")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Toggle("", isOn: $shadowEnabled)
                                .toggleStyle(.switch)
                                .controlSize(.small)
                        }

                        if shadowEnabled {
                            VStack(spacing: 12) {
                                SliderRow(label: "Blur", value: $shadowBlur, range: 0...50)
                                SliderRow(label: "Offset", value: $shadowOffset, range: 0...30)
                                SliderRow(label: "Opacity", value: $shadowOpacity, range: 0...1, format: "%.0f%%", multiplier: 100)
                            }
                        }
                    }

                    Divider()

                    // Border Radius
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Border radius")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)

                        SliderRow(label: "Inner", value: $innerRadius, range: 0...50)
                        SliderRow(label: "Outer", value: $outerRadius, range: 0...50)
                    }
                }
            }
            .padding(16)
        }
        .frame(width: 280)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - Solid Color Picker
    private var solidColorPicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Solid colors")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                ForEach(0..<SolidColorPalette.colors.count, id: \.self) { index in
                    let color = SolidColorPalette.colors[index]
                    Button(action: { selectedSolidColor = color }) {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(color)
                            .frame(height: 36)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(selectedSolidColor == color ? Color.white : Color.primary.opacity(0.1), lineWidth: selectedSolidColor == color ? 2 : 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Gradient Picker
    private var gradientPicker: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Direction toggle
            HStack {
                Text("Direction")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                HStack(spacing: 4) {
                    ForEach(GradientDirection.allCases, id: \.self) { dir in
                        Button(action: { gradientDirection = dir }) {
                            Image(systemName: dir.icon)
                                .font(.system(size: 12))
                                .foregroundStyle(gradientDirection == dir ? .white : .primary)
                                .frame(width: 28, height: 28)
                                .background(
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(gradientDirection == dir ? Color.purple : Color.primary.opacity(0.06))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Text("Gradients")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach(GradientPreset.allCases, id: \.self) { preset in
                    Button(action: { selectedGradient = preset }) {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(preset.gradient(direction: gradientDirection))
                            .frame(height: 36)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(selectedGradient == preset ? Color.white : Color.clear, lineWidth: 2)
                            )
                    }
                    .buttonStyle(.plain)
                    .help(preset.rawValue)
                }
            }
        }
    }

    // MARK: - OCR Result Overlay
    private func ocrResultOverlay(result: String) -> some View {
        VStack {
            Spacer()

            HStack(spacing: 12) {
                if result.hasPrefix("Error:") {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                } else {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(result.hasPrefix("Error:") ? "OCR failed" : "Text copied to clipboard")
                        .font(.system(size: 13, weight: .semibold))

                    if !result.hasPrefix("Error:") {
                        Text("\(result.prefix(100))\(result.count > 100 ? "..." : "")")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    } else {
                        Text(result.replacingOccurrences(of: "Error: ", with: ""))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                Button(action: { showOCRResult = false }) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(nsColor: .windowBackgroundColor))
                    .shadow(color: .black.opacity(0.2), radius: 10, y: 4)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.primary.opacity(0.1), lineWidth: 1)
            )
            .frame(maxWidth: 400)
            .padding(.bottom, 80)
        }
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .animation(.spring(response: 0.3), value: showOCRResult)
    }

    // MARK: - AI Description Overlay
    private func aiDescriptionOverlay(result: String) -> some View {
        VStack {
            Spacer()

            HStack(alignment: .top, spacing: 12) {
                Image(systemName: aiDescriptionIsError ? "exclamationmark.triangle.fill" : "sparkles")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(aiDescriptionIsError ? .orange : .purple)

                VStack(alignment: .leading, spacing: 4) {
                    Text(aiDescriptionIsError ? "Description failed" : "AI description")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)

                    Text(result)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(4)

                    if !aiDescriptionIsError {
                        Text("Copied to clipboard")
                            .font(.system(size: 10))
                            .foregroundStyle(.purple.opacity(0.8))
                            .padding(.top, 2)
                    }
                }

                Spacer()

                Button(action: { showAIDescription = false }) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(nsColor: .windowBackgroundColor))
                    .shadow(color: .black.opacity(0.2), radius: 10, y: 4)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.primary.opacity(0.1), lineWidth: 1)
            )
            .frame(maxWidth: 400)
            .padding(.bottom, 80)
        }
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .animation(.spring(response: 0.3), value: showAIDescription)
    }

    // MARK: - HUD Overlay for Copy/Save Feedback
    private var hudOverlay: some View {
        VStack {
            Spacer()

            HStack(spacing: 12) {
                Image(systemName: showCopiedHUD ? "doc.on.clipboard.fill" : "checkmark.circle.fill")
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(showCopiedHUD ? .blue : .green)

                Text(hudMessage)
                    .font(.system(size: 15, weight: .semibold))
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(nsColor: .windowBackgroundColor))
                    .shadow(color: .black.opacity(0.25), radius: 15, y: 5)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.primary.opacity(0.1), lineWidth: 1)
            )

            Spacer()
        }
        .animation(.spring(response: 0.3), value: showCopiedHUD)
        .animation(.spring(response: 0.3), value: showSavedHUD)
    }

    // MARK: - Toolbar
    private var toolbar: some View {
        HStack(spacing: 16) {
            // Tool selection
            HStack(spacing: 2) {
                ForEach(AnnotationType.allCases, id: \.self) { tool in
                    AnnotationToolButton(
                        tool: tool,
                        isSelected: selectedTool == tool,
                        action: {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                selectedTool = tool
                            }
                        }
                    )
                }
            }
            .padding(4)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.primary.opacity(0.04))
            )

            // Options for the active tool
            if selectedTool == .blur || selectedAnnotation?.type == .blur {
                Picker("Redaction", selection: $redactionStyle) {
                    ForEach(RedactionStyle.allCases, id: \.self) { style in
                        Image(systemName: style.icon).tag(style)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 140)
                .help("Blur, pixelate, black or white. Solid black or white is safest for passwords and keys.")
            }
            if selectedTool == .text {
                Toggle(isOn: $textBackground) {
                    Image(systemName: "character.textbox")
                }
                .toggleStyle(.button)
                .help("Put a contrasting box behind new text so it reads on any background")
            }

            // Separator
            Rectangle()
                .fill(Color.primary.opacity(0.1))
                .frame(width: 1, height: 28)

            // Color picker
            HStack(spacing: 4) {
                ForEach(colors, id: \.self) { color in
                    AnnotationColorButton(
                        color: color,
                        isSelected: selectedColor == color,
                        action: {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                selectedColor = color
                                // Also update selected annotation if any
                                updateSelectedAnnotationColor(color)
                            }
                        }
                    )
                }
            }

            // Separator
            Rectangle()
                .fill(Color.primary.opacity(0.1))
                .frame(width: 1, height: 28)

            // Stroke width
            HStack(spacing: 10) {
                Image(systemName: "lineweight")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)

                HStack(spacing: 6) {
                    ForEach([2, 4, 6, 8], id: \.self) { width in
                        StrokeWidthButton(
                            width: CGFloat(width),
                            isSelected: strokeWidth == CGFloat(width),
                            color: selectedColor
                        ) {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                strokeWidth = CGFloat(width)
                                // Also update selected annotation if any
                                updateSelectedAnnotationStrokeWidth(CGFloat(width))
                            }
                        }
                    }
                }
            }

            Spacer()

            // Zoom controls
            HStack(spacing: 8) {
                Button(action: {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        zoom = max(0.25, zoom - 0.25)
                    }
                }) {
                    Image(systemName: "minus.magnifyingglass")
                        .font(.system(size: 13))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)

                Text("\(Int(zoom * 100))%")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 44)

                Button(action: {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        zoom = min(3.0, zoom + 0.25)
                    }
                }) {
                    Image(systemName: "plus.magnifyingglass")
                        .font(.system(size: 13))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.primary.opacity(0.04))
            )

            // Separator
            Rectangle()
                .fill(Color.primary.opacity(0.1))
                .frame(width: 1, height: 28)

            // Color under cursor display (clickable to copy hex)
            if hoveredColor != nil {
                Button(action: {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(hoveredColorHex, forType: .string)
                }) {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(hoveredColor ?? .clear)
                            .frame(width: 24, height: 24)
                            .overlay(
                                Circle()
                                    .stroke(Color.primary.opacity(0.2), lineWidth: 1)
                            )

                        Text(hoveredColorHex)
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(isColorPickerHovered ? .primary : .secondary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(isColorPickerHovered ? Color.primary.opacity(0.08) : Color.primary.opacity(0.04))
                    )
                }
                .buttonStyle(.plain)
                .help("Click to copy hex code")
                .onHover { hovering in
                    isColorPickerHovered = hovering
                }
            }

            // Separator
            Rectangle()
                .fill(Color.primary.opacity(0.1))
                .frame(width: 1, height: 28)

            // Backdrop button
            Button(action: {
                withAnimation(.easeInOut(duration: 0.2)) {
                    showBackdropPanel.toggle()
                    if showBackdropPanel && !backdropEnabled {
                        backdropEnabled = true
                    }
                }
            }) {
                Image(systemName: "rectangle.on.rectangle")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(showBackdropPanel ? .white : .primary.opacity(0.8))
                    .frame(width: 28, height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(showBackdropPanel ? Color.purple : Color.primary.opacity(0.05))
                    )
            }
            .buttonStyle(.plain)
            .help("Backdrop settings")

            // Separator
            Rectangle()
                .fill(Color.primary.opacity(0.1))
                .frame(width: 1, height: 28)

            // Hiding information
            HStack(spacing: 6) {
                ToolbarActionButton(
                    icon: isDetectingSensitiveData ? "hourglass" : "eye.slash",
                    label: "Hide sensitive info",
                    isDisabled: isDetectingSensitiveData,
                    action: hideSensitiveData
                )
                if cropRect != nil {
                    ToolbarActionButton(
                        icon: "crop.rotate",
                        label: "Reset crop",
                        isDisabled: false,
                        action: { cropRect = nil }
                    )
                }
            }

            // Undo/Redo/Clear
            HStack(spacing: 6) {
                ToolbarActionButton(
                    icon: "arrow.uturn.backward",
                    label: L10n.Annotation.undo,
                    isDisabled: !history.canUndo && pendingSnapshot == nil,
                    action: undo
                )

                ToolbarActionButton(
                    icon: "arrow.uturn.forward",
                    label: "Redo",
                    isDisabled: !history.canRedo,
                    action: redo
                )

                ToolbarActionButton(
                    icon: "trash",
                    label: L10n.Annotation.clear,
                    isDisabled: annotations.isEmpty,
                    isDestructive: true,
                    action: clearAll
                )
            }

            // Layer controls (only shown when annotation is selected)
            if selectedAnnotationId != nil {
                Rectangle()
                    .fill(Color.primary.opacity(0.1))
                    .frame(width: 1, height: 28)

                HStack(spacing: 4) {
                    ToolbarActionButton(
                        icon: "square.3.layers.3d.down.left",
                        label: "Back",
                        isDisabled: false,
                        action: sendToBack
                    )

                    ToolbarActionButton(
                        icon: "square.2.layers.3d.bottom.filled",
                        label: "↓",
                        isDisabled: false,
                        action: sendBackward
                    )

                    ToolbarActionButton(
                        icon: "square.2.layers.3d.top.filled",
                        label: "↑",
                        isDisabled: false,
                        action: bringForward
                    )

                    ToolbarActionButton(
                        icon: "square.3.layers.3d.down.right",
                        label: "Front",
                        isDisabled: false,
                        action: bringToFront
                    )
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(
            ZStack {
                Color(nsColor: .windowBackgroundColor)
                Color.primary.opacity(0.02)
            }
        )
    }

    // MARK: - Bottom Bar
    private var bottomBar: some View {
        HStack(spacing: 16) {
            // Cancel button
            Button(action: onCancel) {
                HStack(spacing: 5) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .medium))
                    Text(L10n.Annotation.cancel)
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.primary.opacity(0.06))
                )
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.escape)

            Spacer()

            // Annotations count
            if !annotations.isEmpty {
                HStack(spacing: 4) {
                    Image(systemName: "pencil.and.scribble")
                        .font(.system(size: 11))
                    Text(L10n.Annotation.annotations(annotations.count))
                        .font(.system(size: 11))
                }
                .foregroundStyle(.secondary)
            }

            Spacer()

            // Action buttons
            HStack(spacing: 10) {
                // OCR Button
                Button(action: performOCR) {
                    HStack(spacing: 5) {
                        if isPerformingOCR {
                            ProgressView()
                                .scaleEffect(0.6)
                                .frame(width: 12, height: 12)
                        } else {
                            Image(systemName: "text.viewfinder")
                                .font(.system(size: 10, weight: .medium))
                        }
                        Text("OCR")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color.primary.opacity(0.06))
                    )
                }
                .buttonStyle(.plain)
                .disabled(isPerformingOCR)
                .help("Extract text from image and copy to clipboard")

                // AI Describe Button
                if hasLLMApiKey {
                    Button(action: performAIDescribe) {
                        HStack(spacing: 5) {
                            if isDescribingImage {
                                ProgressView()
                                    .scaleEffect(0.6)
                                    .frame(width: 12, height: 12)
                            } else {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 10, weight: .medium))
                            }
                            Text("Describe")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(Color.primary.opacity(0.06))
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(isDescribingImage)
                    .help("Generate AI description of this screenshot")
                }

                Button(action: copyToClipboard) {
                    HStack(spacing: 5) {
                        Image(systemName: "doc.on.clipboard")
                            .font(.system(size: 10, weight: .medium))
                        Text(L10n.Overlay.copy)
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color.primary.opacity(0.06))
                    )
                }
                .buttonStyle(.plain)

                // Save as editable project
                Button(action: saveProject) {
                    HStack(spacing: 5) {
                        Image(systemName: "doc.badge.plus")
                            .font(.system(size: 10, weight: .medium))
                        Text("Save project")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color.primary.opacity(0.06))
                    )
                }
                .buttonStyle(.plain)
                .help("Save as editable .zeon project file")

                Button(action: saveImage) {
                    HStack(spacing: 5) {
                        Image(systemName: "square.and.arrow.down")
                            .font(.system(size: 10, weight: .medium))
                        Text(L10n.Overlay.save)
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color.accentColor)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            ZStack {
                Color(nsColor: .windowBackgroundColor)
                Color.primary.opacity(0.02)
            }
        )
    }

    // MARK: - Actions
    private var selectedAnnotation: Annotation? {
        guard let selectedAnnotationId else { return nil }
        return annotations.first { $0.id == selectedAnnotationId }
    }

    private var snapshot: EditorHistory.Snapshot {
        EditorHistory.Snapshot(annotations: annotations, cropRect: cropRect)
    }

    private func commitPendingSnapshot() {
        if let pending = pendingSnapshot, pending != snapshot {
            history.record(pending)
        }
        pendingSnapshot = nil
    }

    private func undo() {
        commitPendingSnapshot()
        guard let previous = history.undo(from: snapshot) else { return }
        apply(previous)
    }

    private func redo() {
        commitPendingSnapshot()
        guard let next = history.redo(from: snapshot) else { return }
        apply(next)
    }

    private func apply(_ state: EditorHistory.Snapshot) {
        guard state != snapshot else { return }
        isRestoringHistory = true
        annotations = state.annotations
        cropRect = state.cropRect
        selectedAnnotationId = nil
    }

    /// Annotations are stored in canvas coordinates, so keep them on the same spot of the
    /// screenshot when the window (and with it the canvas) changes size.
    private func canvasSizeChanged(to newSize: CGSize) {
        let reference = annotationSpaceSize ?? (imageSize == .zero ? nil : imageSize)
        if let reference, reference.width > 0, reference.height > 0, newSize.width > 0, newSize.height > 0, reference != newSize {
            let sx = newSize.width / reference.width
            let sy = newSize.height / reference.height
            if !annotations.isEmpty {
                isRestoringHistory = true
                annotations = annotations.map { $0.scaled(x: sx, y: sy) }
            }
            history.rescale(x: sx, y: sy)
            pendingSnapshot = pendingSnapshot.map {
                EditorHistory.Snapshot(annotations: $0.annotations.map { $0.scaled(x: sx, y: sy) }, cropRect: $0.cropRect)
            }
        }
        annotationSpaceSize = nil
        imageSize = newSize
        actualImageSize = newSize
    }

    /// While the raw capture we put on the clipboard is still there, keep it in sync with the
    /// edits so redacted information never lingers on the clipboard.
    private func syncClipboard() {
        guard settingsManager.settings.autoCopyToClipboard,
              captureService.ownsClipboard(for: screenshotId) else { return }
        captureService.replaceClipboardImage(with: renderAnnotatedImage(), for: screenshotId)
    }

    private func hideSensitiveData() {
        isDetectingSensitiveData = true
        let source = displayImage
        Task {
            defer { isDetectingSensitiveData = false }
            let regions: [CGRect]
            do {
                regions = try await OCRService.shared.sensitiveTextRegions(in: source)
            } catch OCRError.noTextFound {
                regions = []
            } catch {
                hudMessage = "Could not scan: \(error.localizedDescription)"
                withAnimation(.spring(response: 0.3)) { showSavedHUD = true }
                return
            }

            let existing = annotations.filter { $0.type.isRedaction }.map(\.rect)
            let newRedactions = regions
                .map { region in
                    CGRect(
                        x: region.minX * imageSize.width,
                        y: region.minY * imageSize.height,
                        width: region.width * imageSize.width,
                        height: region.height * imageSize.height
                    ).insetBy(dx: -3, dy: -3)
                }
                .filter { rect in !existing.contains { $0.contains(CGPoint(x: rect.midX, y: rect.midY)) } }
                .enumerated()
                .map { offset, rect in
                    Annotation(
                        type: .blur,
                        startPoint: rect.origin,
                        endPoint: CGPoint(x: rect.maxX, y: rect.maxY),
                        redactionStyle: redactionStyle,
                        zIndex: annotations.count + offset
                    )
                }
            annotations.append(contentsOf: newRedactions)

            hudMessage = newRedactions.isEmpty ? "No sensitive info found" : "Hid \(newRedactions.count) item\(newRedactions.count == 1 ? "" : "s")"
            withAnimation(.spring(response: 0.3)) { showSavedHUD = true }
        }
    }

    private func clearAll() {
        withAnimation(.easeInOut(duration: 0.2)) {
            annotations.removeAll()
        }
    }

    private func copyToClipboard() {
        let finalImage = renderAnnotatedImage()
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([finalImage])

        // Show HUD feedback then close
        withAnimation(.spring(response: 0.3)) {
            hudMessage = "Copied to clipboard"
            showCopiedHUD = true
        }

        Task {
            try? await Task.sleep(for: .seconds(0.6))
            onCancel()
        }
    }

    private func performOCR() {
        isPerformingOCR = true

        Task {
            do {
                // Read what the user will share, so redacted text stays hidden
                let text = try await OCRService.shared.extractText(from: renderAnnotatedImage())
                OCRService.shared.copyToClipboard(text)
                ocrResult = text
            } catch {
                ocrResult = "Error: \(error.localizedDescription)"
            }
            isPerformingOCR = false
            withAnimation(.spring(response: 0.3)) {
                showOCRResult = true
            }
        }
    }

    private func performAIDescribe() {
        isDescribingImage = true

        Task {
            do {
                // Never send redacted information to a third-party service
                let description = try await LLMService.shared.describeImage(renderAnnotatedImage())
                isDescribingImage = false
                aiDescriptionIsError = false
                aiDescriptionResult = description

                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(description, forType: .string)

                withAnimation(.spring(response: 0.3)) {
                    showAIDescription = true
                }
            } catch {
                isDescribingImage = false
                aiDescriptionIsError = true
                aiDescriptionResult = error.localizedDescription

                withAnimation(.spring(response: 0.3)) {
                    showAIDescription = true
                }
            }
        }
    }

    private func saveImage() {
        let finalImage = renderAnnotatedImage()

        // Create a completely independent copy by going through PNG data
        guard let tiffData = finalImage.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiffData),
              let pngData = bitmap.representation(using: .png, properties: [:]) else {
            Logger.editor.error("Failed to create PNG data")
            return
        }

        // Create a new screenshot using PNG data directly
        let updatedScreenshot = Screenshot(
            id: screenshotId,
            pngData: pngData,
            imageSize: screenshotImageSize,
            capturedAt: screenshotCapturedAt,
            captureType: screenshotCaptureType,
            annotations: annotations,
            extractedText: screenshotExtractedText,
            aiDescription: screenshotAiDescription,
            cropRect: cropRect,
            annotationCanvasSize: imageSize
        )

        // The caller decides where this goes (PNG export, or back into an opened project file)
        guard onSave(updatedScreenshot) else { return }

        withAnimation(.spring(response: 0.3)) {
            hudMessage = "Saved"
            showSavedHUD = true
        }
    }

    private func hide(_ flag: Binding<Bool>, after seconds: Double) async {
        guard flag.wrappedValue else { return }
        try? await Task.sleep(for: .seconds(seconds))
        guard !Task.isCancelled else { return }
        withAnimation(.spring(response: 0.3)) {
            flag.wrappedValue = false
        }
    }

    private func saveProject() {
        // Update screenshot with current annotations
        var projectScreenshot = createScreenshot()
        projectScreenshot.annotations = annotations

        let savePanel = NSSavePanel()
        savePanel.allowedContentTypes = [.init(filenameExtension: ZeonShotProject.fileExtension)!]
        savePanel.nameFieldStringValue = "Screenshot_\(DateFormatter.localizedString(from: Date(), dateStyle: .short, timeStyle: .short).replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-"))"

        let hidesInformation = annotations.contains { $0.type.isRedaction } || cropRect != nil

        Task {
            let window = NSApp.keyWindow
            // A project keeps the untouched screenshot so it can be edited again; anything
            // blurred or cropped can be recovered from it, so it must not be shared.
            if hidesInformation {
                let alert = NSAlert()
                alert.messageText = "Project files keep the original screenshot"
                alert.informativeText = "Blurred, pixelated or cropped-out areas can be recovered from a .zeon file. Share an exported image instead."
                alert.alertStyle = .warning
                alert.addButton(withTitle: "Save Project")
                alert.addButton(withTitle: "Cancel")
                let choice = if let window { await alert.beginSheetModal(for: window) } else { alert.runModal() }
                guard choice == .alertFirstButtonReturn else { return }
            }

            let response = if let window {
                await savePanel.beginSheetModal(for: window)
            } else {
                savePanel.runModal()
            }
            guard response == .OK, let url = savePanel.url else { return }

            do {
                try ZeonShotProject(screenshot: projectScreenshot).save(to: url)
            } catch {
                Logger.editor.error("Failed to save project: \(error)")
                NSAlert.presentWarning("Could not save project", message: error.localizedDescription)
            }
        }
    }

    private func renderAnnotatedImage() -> NSImage {
        AnnotationRenderer(
            image: displayImage,
            annotations: annotations,
            canvasSize: imageSize,
            cropRect: cropRect,
            backdrop: backdropEnabled ? BackdropStyle(
                type: backdropType,
                solidColor: selectedSolidColor,
                gradient: selectedGradient,
                gradientDirection: gradientDirection,
                shadowEnabled: shadowEnabled,
                shadowBlur: shadowBlur,
                shadowOffset: shadowOffset,
                shadowOpacity: shadowOpacity,
                innerRadius: innerRadius,
                outerRadius: outerRadius
            ) : nil
        ).render()
    }
}
