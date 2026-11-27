import Foundation
import AppKit
import CoreGraphics

/// Represents a captured screenshot with metadata.
/// IMPORTANT: This is a STRUCT that stores image as PNG Data.
/// Being a value type, it's copied on assignment, avoiding all reference issues.
struct Screenshot: Identifiable {
    let id: UUID
    /// Store PNG data - completely independent, value-type storage
    let pngData: Data
    /// Cached size
    let imageSize: CGSize
    let capturedAt: Date
    let captureType: CaptureType
    var annotations: [Annotation]
    var extractedText: String?
    var aiDescription: String?
    /// Normalized crop (0...1, top-left origin) applied on export
    var cropRect: CGRect?
    /// Canvas size the annotations were drawn at; nil for older projects
    var annotationCanvasSize: CGSize?

    /// Returns a NEW NSImage each time from the stored PNG data.
    var image: NSImage {
        guard let img = NSImage(data: pngData) else {
            return NSImage(size: NSSize(width: 1, height: 1))
        }
        return img
    }

    /// Initialize from NSImage - converts to PNG data immediately
    init(
        id: UUID = UUID(),
        image: NSImage,
        capturedAt: Date = Date(),
        captureType: CaptureType,
        annotations: [Annotation] = [],
        extractedText: String? = nil,
        aiDescription: String? = nil
    ) {
        self.id = id
        self.capturedAt = capturedAt
        self.captureType = captureType
        self.annotations = annotations
        self.extractedText = extractedText
        self.aiDescription = aiDescription
        self.imageSize = image.size

        // Convert to PNG data immediately
        if let tiffData = image.tiffRepresentation,
           let bitmap = NSBitmapImageRep(data: tiffData),
           let png = bitmap.representation(using: .png, properties: [:]) {
            self.pngData = png
        } else if let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let bitmapRep = NSBitmapImageRep(cgImage: cgImage)
            self.pngData = bitmapRep.representation(using: .png, properties: [:]) ?? Data()
        } else {
            self.pngData = Data()
        }
    }

    /// Initialize directly from PNG data
    init(
        id: UUID = UUID(),
        pngData: Data,
        imageSize: CGSize,
        capturedAt: Date = Date(),
        captureType: CaptureType,
        annotations: [Annotation] = [],
        extractedText: String? = nil,
        aiDescription: String? = nil,
        cropRect: CGRect? = nil,
        annotationCanvasSize: CGSize? = nil
    ) {
        self.id = id
        self.pngData = pngData
        self.imageSize = imageSize
        self.capturedAt = capturedAt
        self.captureType = captureType
        self.annotations = annotations
        self.extractedText = extractedText
        self.aiDescription = aiDescription
        self.cropRect = cropRect
        self.annotationCanvasSize = annotationCanvasSize
    }
}

/// Type of screen capture
enum CaptureType: String, Codable, CaseIterable {
    case area = "Area"
    case window = "Window"
    case fullscreen = "Fullscreen"

    var icon: String {
        switch self {
        case .area: return "rectangle.dashed"
        case .window: return "macwindow"
        case .fullscreen: return "rectangle.inset.filled"
        }
    }

    var shortcut: String {
        let hotkeys = SettingsManager.shared.settings.hotkeys
        switch self {
        case .area: return hotkeys.areaCapture.displayString
        case .window: return hotkeys.windowCapture.displayString
        case .fullscreen: return hotkeys.fullscreenCapture.displayString
        }
    }
}

/// Callout arrow direction
enum CalloutArrowDirection: String, Codable, CaseIterable {
    case bottomLeft = "Bottom Left"
    case bottomRight = "Bottom Right"
    case topLeft = "Top Left"
    case topRight = "Top Right"
}

/// Annotation on a screenshot
struct Annotation: Identifiable, Codable, Equatable {
    let id: UUID
    var type: AnnotationType
    var startPoint: CGPoint
    var endPoint: CGPoint
    var colorHex: String
    var strokeWidth: CGFloat
    var text: String?
    var points: [CGPoint]  // For freehand drawing
    var fontSize: CGFloat
    var fontWeight: String
    var fontName: String
    var calloutArrowDirection: CalloutArrowDirection  // For callout annotations
    var stepNumber: Int?  // For step counter annotations
    var stepCounterFormat: StepCounterFormat  // Format for step counter
    var redactionStyle: RedactionStyle  // For blur/pixelate redaction
    var redactionIntensity: CGFloat  // 0.0 to 1.0 for blur/pixelate intensity
    var zIndex: Int  // For layer ordering (higher = on top)
    var textBackground: Bool  // Draw a contrasting box behind text so it reads on any screenshot

    // Computed property for NSColor (not encoded)
    var color: NSColor {
        get { NSColor(hex: colorHex) ?? .systemRed }
        set { colorHex = newValue.hexString }
    }

    init(
        id: UUID = UUID(),
        type: AnnotationType,
        startPoint: CGPoint,
        endPoint: CGPoint = .zero,
        color: NSColor = .systemRed,
        strokeWidth: CGFloat = 3.0,
        text: String? = nil,
        points: [CGPoint] = [],
        fontSize: CGFloat = 16,
        fontWeight: String = "medium",
        fontName: String = "System",
        calloutArrowDirection: CalloutArrowDirection = .bottomLeft,
        stepNumber: Int? = nil,
        stepCounterFormat: StepCounterFormat = .numeric,
        redactionStyle: RedactionStyle = .blur,
        redactionIntensity: CGFloat = 0.7,
        zIndex: Int = 0,
        textBackground: Bool = false
    ) {
        self.id = id
        self.type = type
        self.startPoint = startPoint
        self.endPoint = endPoint
        self.colorHex = color.hexString
        self.strokeWidth = strokeWidth
        self.text = text
        self.points = points
        self.fontSize = fontSize
        self.fontWeight = fontWeight
        self.fontName = fontName
        self.calloutArrowDirection = calloutArrowDirection
        self.stepNumber = stepNumber
        self.stepCounterFormat = stepCounterFormat
        self.redactionStyle = redactionStyle
        self.redactionIntensity = redactionIntensity
        self.zIndex = zIndex
        self.textBackground = textBackground
    }

    enum CodingKeys: String, CodingKey {
        case id, type, startPoint, endPoint, colorHex, strokeWidth, text, points, fontSize, fontWeight, fontName, calloutArrowDirection, stepNumber, stepCounterFormat, redactionStyle, redactionIntensity, zIndex, textBackground
    }

    // Custom decoder to handle missing keys from older project files
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        type = try container.decode(AnnotationType.self, forKey: .type)
        startPoint = try container.decode(CGPoint.self, forKey: .startPoint)
        endPoint = try container.decode(CGPoint.self, forKey: .endPoint)
        colorHex = try container.decode(String.self, forKey: .colorHex)
        strokeWidth = try container.decode(CGFloat.self, forKey: .strokeWidth)
        text = try container.decodeIfPresent(String.self, forKey: .text)
        points = try container.decode([CGPoint].self, forKey: .points)
        fontSize = try container.decode(CGFloat.self, forKey: .fontSize)
        fontWeight = try container.decode(String.self, forKey: .fontWeight)
        fontName = try container.decode(String.self, forKey: .fontName)
        calloutArrowDirection = try container.decodeIfPresent(CalloutArrowDirection.self, forKey: .calloutArrowDirection) ?? .bottomLeft
        // New fields with defaults for backward compatibility
        // Project files are untrusted input; keep step numbers in a range format(_:) handles
        stepNumber = try container.decodeIfPresent(Int.self, forKey: .stepNumber).map { min(max($0, 1), 999) }
        stepCounterFormat = try container.decodeIfPresent(StepCounterFormat.self, forKey: .stepCounterFormat) ?? .numeric
        redactionStyle = try container.decodeIfPresent(RedactionStyle.self, forKey: .redactionStyle) ?? .blur
        redactionIntensity = try container.decodeIfPresent(CGFloat.self, forKey: .redactionIntensity) ?? 0.7
        zIndex = try container.decodeIfPresent(Int.self, forKey: .zIndex) ?? 0
        textBackground = try container.decodeIfPresent(Bool.self, forKey: .textBackground) ?? false
    }
}

/// Step counter format for numbered annotations
enum StepCounterFormat: String, Codable, CaseIterable {
    case numeric = "1, 2, 3"
    case alphabeticUpper = "A, B, C"
    case alphabeticLower = "a, b, c"
    case romanUpper = "I, II, III"
    case romanLower = "i, ii, iii"

    func format(_ number: Int) -> String {
        switch self {
        case .numeric:
            return "\(number)"
        case .alphabeticUpper, .alphabeticLower:
            guard (1...26).contains(number) else { return "\(number)" }
            let base: UInt8 = self == .alphabeticUpper ? 64 : 96
            return String(UnicodeScalar(base + UInt8(number)))
        case .romanUpper, .romanLower:
            guard (1...3999).contains(number) else { return "\(number)" }
            let roman = toRoman(number)
            return self == .romanUpper ? roman.uppercased() : roman.lowercased()
        }
    }

    private func toRoman(_ number: Int) -> String {
        let romanValues: [(Int, String)] = [
            (1000, "M"), (900, "CM"), (500, "D"), (400, "CD"),
            (100, "C"), (90, "XC"), (50, "L"), (40, "XL"),
            (10, "X"), (9, "IX"), (5, "V"), (4, "IV"), (1, "I")
        ]
        var result = ""
        var remaining = number
        for (value, numeral) in romanValues {
            while remaining >= value {
                result += numeral
                remaining -= value
            }
        }
        return result
    }
}

/// Redaction style for privacy tools
enum RedactionStyle: String, Codable, CaseIterable {
    case blur = "Blur"
    case pixelate = "Pixelate"
    case solidBlack = "Black"
    case solidWhite = "White"

    var icon: String {
        switch self {
        case .blur: return "drop.halffull"
        case .pixelate: return "square.grid.3x3"
        case .solidBlack: return "rectangle.fill"
        case .solidWhite: return "rectangle"
        }
    }
}

/// Types of annotations available
enum AnnotationType: String, Codable, CaseIterable {
    case select = "Select"
    case arrow = "Arrow"
    case rectangle = "Rectangle"
    case ellipse = "Ellipse"
    case line = "Line"
    case text = "Text"
    case blur = "Blur"
    case pixelate = "Pixelate"
    case highlight = "Highlight"
    case freehand = "Freehand"
    case erase = "Erase"
    case stepCounter = "Step"
    case spotlight = "Spotlight"
    case crop = "Crop"

    var icon: String {
        switch self {
        case .select: return "cursorarrow"
        case .arrow: return "arrow.up.right"
        case .rectangle: return "rectangle"
        case .ellipse: return "circle"
        case .line: return "line.diagonal"
        case .text: return "textformat"
        case .blur: return "drop.halffull"
        case .pixelate: return "square.grid.3x3"
        case .highlight: return "highlighter"
        case .freehand: return "pencil.tip"
        case .erase: return "eraser"
        case .stepCounter: return "number.circle"
        case .spotlight: return "flashlight.on.fill"
        case .crop: return "crop"
        }
    }

    /// Single-key shortcut in the editor (no modifiers)
    var shortcutKey: Character {
        switch self {
        case .select: return "v"
        case .arrow: return "a"
        case .rectangle: return "r"
        case .ellipse: return "o"
        case .line: return "l"
        case .text: return "t"
        case .blur: return "b"
        case .pixelate: return "p"
        case .highlight: return "h"
        case .freehand: return "d"
        case .erase: return "e"
        case .stepCounter: return "n"
        case .spotlight: return "s"
        case .crop: return "c"
        }
    }

    static func tool(forShortcut key: Character) -> AnnotationType? {
        allCases.first { $0.shortcutKey == key }
    }

    /// Tools whose shape is the rectangle between start and end point
    var isRectShaped: Bool {
        switch self {
        case .rectangle, .ellipse, .blur, .pixelate, .highlight, .spotlight: return true
        default: return false
        }
    }

    /// Tools that hide what's underneath
    var isRedaction: Bool { self == .blur || self == .pixelate }
}

/// App appearance mode
enum AppearanceMode: String, Codable, CaseIterable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"

    var icon: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max"
        case .dark: return "moon.fill"
        }
    }
}

/// Image format for saving
enum ImageFormat: String, Codable, CaseIterable {
    case png = "PNG"
    case jpg = "JPG"
    case webp = "WebP"
    case pdf = "PDF"
    case auto = "Auto"

    var icon: String {
        switch self {
        case .png: return "doc.richtext"
        case .jpg: return "photo"
        case .webp: return "doc.zipper"
        case .pdf: return "doc.fill"
        case .auto: return "wand.and.stars"
        }
    }

    var fileExtension: String {
        switch self {
        case .png: return "png"
        case .jpg: return "jpg"
        case .webp: return "webp"
        case .pdf: return "pdf"
        case .auto: return "png" // Default for auto
        }
    }
}

/// Text annotation settings
struct TextAnnotationSettings: Codable, Equatable {
    var fontName: String
    var fontSize: CGFloat
    var fontWeight: String
    var colorHex: String

    static var `default`: TextAnnotationSettings {
        TextAnnotationSettings(
            fontName: "System",
            fontSize: 16,
            fontWeight: "medium",
            colorHex: "#FF0000"
        )
    }

    var nsFont: NSFont {
        let weight: NSFont.Weight
        switch fontWeight {
        case "ultralight": weight = .ultraLight
        case "thin": weight = .thin
        case "light": weight = .light
        case "regular": weight = .regular
        case "medium": weight = .medium
        case "semibold": weight = .semibold
        case "bold": weight = .bold
        case "heavy": weight = .heavy
        case "black": weight = .black
        default: weight = .medium
        }

        if fontName == "System" {
            return NSFont.systemFont(ofSize: fontSize, weight: weight)
        } else {
            return NSFont(name: fontName, size: fontSize) ?? NSFont.systemFont(ofSize: fontSize, weight: weight)
        }
    }
}

/// App settings model
struct AppSettings: Codable {
    var anthropicApiKey: String
    var openaiApiKey: String
    var llmProvider: LLMProvider

    // Computed property for current provider's API key (not encoded)
    var llmApiKey: String {
        get {
            switch llmProvider {
            case .anthropic: return anthropicApiKey
            case .openai: return openaiApiKey
            }
        }
        set {
            switch llmProvider {
            case .anthropic: anthropicApiKey = newValue
            case .openai: openaiApiKey = newValue
            }
        }
    }
    var saveLocation: String

    // Custom CodingKeys - exclude llmApiKey as it's computed
    enum CodingKeys: String, CodingKey {
        case anthropicApiKey, openaiApiKey, llmProvider, saveLocation, autoCopyToClipboard
        case hideDesktopIcons
        case hotkeys, appearanceMode, launchAtStartup, imageFormat, jpgQuality
        case filenameTemplate, sequentialNumber
        case showInDock
        case saveHistory
        // Legacy key for backward compatibility
        case llmApiKey
    }

    // Custom decoder for backward compatibility with old settings
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        // Handle API keys - check for new format first, fall back to legacy
        if let anthropic = try container.decodeIfPresent(String.self, forKey: .anthropicApiKey) {
            anthropicApiKey = anthropic
            openaiApiKey = try container.decodeIfPresent(String.self, forKey: .openaiApiKey) ?? ""
        } else if let legacyKey = try container.decodeIfPresent(String.self, forKey: .llmApiKey) {
            // Migrate legacy key to the current provider
            let provider = try container.decodeIfPresent(LLMProvider.self, forKey: .llmProvider) ?? .anthropic
            if provider == .anthropic {
                anthropicApiKey = legacyKey
                openaiApiKey = ""
            } else {
                anthropicApiKey = ""
                openaiApiKey = legacyKey
            }
        } else {
            anthropicApiKey = ""
            openaiApiKey = ""
        }

        llmProvider = try container.decodeIfPresent(LLMProvider.self, forKey: .llmProvider) ?? .anthropic
        saveLocation = try container.decode(String.self, forKey: .saveLocation)
        autoCopyToClipboard = try container.decode(Bool.self, forKey: .autoCopyToClipboard)
        hideDesktopIcons = try container.decode(Bool.self, forKey: .hideDesktopIcons)
        // Older versions stored display strings only; fall back to defaults instead of losing all settings
        hotkeys = (try? container.decode(HotkeySettings.self, forKey: .hotkeys)) ?? .default
        appearanceMode = try container.decode(AppearanceMode.self, forKey: .appearanceMode)
        launchAtStartup = try container.decode(Bool.self, forKey: .launchAtStartup)
        imageFormat = try container.decodeIfPresent(ImageFormat.self, forKey: .imageFormat) ?? .auto
        jpgQuality = try container.decodeIfPresent(Double.self, forKey: .jpgQuality) ?? 0.8
        filenameTemplate = try container.decodeIfPresent(String.self, forKey: .filenameTemplate) ?? "ZeonShot_{date}_{time}"
        sequentialNumber = try container.decodeIfPresent(Int.self, forKey: .sequentialNumber) ?? 1
        showInDock = try container.decodeIfPresent(Bool.self, forKey: .showInDock) ?? false
        saveHistory = try container.decodeIfPresent(Bool.self, forKey: .saveHistory) ?? true
    }

    // Custom encoder - don't encode the computed llmApiKey
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        // API keys live in the Keychain (see KeychainStore); they are only decoded for migration
        try container.encode(llmProvider, forKey: .llmProvider)
        try container.encode(saveLocation, forKey: .saveLocation)
        try container.encode(autoCopyToClipboard, forKey: .autoCopyToClipboard)
        try container.encode(hideDesktopIcons, forKey: .hideDesktopIcons)
        try container.encode(hotkeys, forKey: .hotkeys)
        try container.encode(appearanceMode, forKey: .appearanceMode)
        try container.encode(launchAtStartup, forKey: .launchAtStartup)
        try container.encode(imageFormat, forKey: .imageFormat)
        try container.encode(jpgQuality, forKey: .jpgQuality)
        try container.encode(filenameTemplate, forKey: .filenameTemplate)
        try container.encode(sequentialNumber, forKey: .sequentialNumber)
        try container.encode(showInDock, forKey: .showInDock)
        try container.encode(saveHistory, forKey: .saveHistory)
    }
    var autoCopyToClipboard: Bool
    var hideDesktopIcons: Bool
    var hotkeys: HotkeySettings
    var appearanceMode: AppearanceMode
    var launchAtStartup: Bool
    var imageFormat: ImageFormat
    var jpgQuality: Double
    var filenameTemplate: String
    var sequentialNumber: Int
    var showInDock: Bool
    var saveHistory: Bool

    // Memberwise init (needed because we have custom Codable)
    init(
        anthropicApiKey: String,
        openaiApiKey: String,
        llmProvider: LLMProvider,
        saveLocation: String,
        autoCopyToClipboard: Bool,
        hideDesktopIcons: Bool,
        hotkeys: HotkeySettings,
        appearanceMode: AppearanceMode,
        launchAtStartup: Bool,
        imageFormat: ImageFormat,
        jpgQuality: Double,
        filenameTemplate: String,
        sequentialNumber: Int,
        showInDock: Bool,
        saveHistory: Bool
    ) {
        self.anthropicApiKey = anthropicApiKey
        self.openaiApiKey = openaiApiKey
        self.llmProvider = llmProvider
        self.saveLocation = saveLocation
        self.autoCopyToClipboard = autoCopyToClipboard
        self.hideDesktopIcons = hideDesktopIcons
        self.hotkeys = hotkeys
        self.appearanceMode = appearanceMode
        self.launchAtStartup = launchAtStartup
        self.imageFormat = imageFormat
        self.jpgQuality = jpgQuality
        self.filenameTemplate = filenameTemplate
        self.sequentialNumber = sequentialNumber
        self.showInDock = showInDock
        self.saveHistory = saveHistory
    }

    /// The default template before the rename to ZeonShot (2.5.0)
    static let legacyFilenameTemplate = "DodoShot_{date}_{time}"

    static var `default`: AppSettings {
        let desktopPath = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first?.path ?? "~/Desktop"
        let screenshotsPath = (desktopPath as NSString).appendingPathComponent("Screenshots")

        return AppSettings(
            anthropicApiKey: "",
            openaiApiKey: "",
            llmProvider: .anthropic,
            saveLocation: screenshotsPath,
            autoCopyToClipboard: true,
            hideDesktopIcons: false,
            hotkeys: .default,
            appearanceMode: .dark,
            launchAtStartup: false,
            imageFormat: .auto,
            jpgQuality: 0.8,
            filenameTemplate: "ZeonShot_{date}_{time}",
            sequentialNumber: 1,
            showInDock: false,
            saveHistory: true
        )
    }

    /// Generate filename from template
    mutating func generateFilename(extension ext: String) -> String {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        let date = dateFormatter.string(from: Date())

        dateFormatter.dateFormat = "HH-mm-ss"
        let time = dateFormatter.string(from: Date())

        let filename = filenameTemplate
            .replacingOccurrences(of: "{date}", with: date)
            .replacingOccurrences(of: "{time}", with: time)
            .replacingOccurrences(of: "{n}", with: String(format: "%04d", sequentialNumber))
            .replacingOccurrences(of: "{num}", with: String(sequentialNumber))

        // Increment sequential number
        sequentialNumber += 1

        return "\(filename).\(ext)"
    }
}

enum LLMProvider: String, Codable, CaseIterable {
    case anthropic = "Anthropic"
    case openai = "OpenAI"

    var baseURL: String {
        switch self {
        case .anthropic: return "https://api.anthropic.com/v1"
        case .openai: return "https://api.openai.com/v1"
        }
    }
}

struct Hotkey: Codable, Equatable {
    var keyCode: UInt16
    /// Raw `NSEvent.ModifierFlags`, limited to command/shift/option/control
    var modifiers: UInt
    /// Key label shown in the UI, e.g. "4"
    var key: String

    static let relevantModifiers: NSEvent.ModifierFlags = [.command, .shift, .option, .control]

    var modifierFlags: NSEvent.ModifierFlags {
        NSEvent.ModifierFlags(rawValue: modifiers).intersection(Self.relevantModifiers)
    }

    var displayString: String {
        let flags = modifierFlags
        var symbols = ""
        if flags.contains(.control) { symbols += "⌃" }
        if flags.contains(.option) { symbols += "⌥" }
        if flags.contains(.shift) { symbols += "⇧" }
        if flags.contains(.command) { symbols += "⌘" }
        return symbols + key
    }
}

struct HotkeySettings: Codable, Equatable {
    var areaCapture: Hotkey
    var windowCapture: Hotkey
    var fullscreenCapture: Hotkey

    static var `default`: HotkeySettings {
        let cmdShift = NSEvent.ModifierFlags([.command, .shift]).rawValue
        return HotkeySettings(
            areaCapture: Hotkey(keyCode: 21, modifiers: cmdShift, key: "4"),
            windowCapture: Hotkey(keyCode: 23, modifiers: cmdShift, key: "5"),
            fullscreenCapture: Hotkey(keyCode: 20, modifiers: cmdShift, key: "3")
        )
    }
}

// MARK: - NSColor Hex Extension
extension NSColor {
    var hexString: String {
        guard let rgbColor = usingColorSpace(.sRGB) else { return "#000000" }
        let r = Int(rgbColor.redComponent * 255)
        let g = Int(rgbColor.greenComponent * 255)
        let b = Int(rgbColor.blueComponent * 255)
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    convenience init?(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3: // RGB (12-bit)
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6: // RGB (24-bit)
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8: // ARGB (32-bit)
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            return nil
        }
        self.init(
            srgbRed: CGFloat(r) / 255,
            green: CGFloat(g) / 255,
            blue: CGFloat(b) / 255,
            alpha: CGFloat(a) / 255
        )
    }
}

// MARK: - ZeonShot Project File Format (.zeon, and .dodo from DodoShot)
/// A file format that stores the screenshot image and annotations together
struct ZeonShotProject: Codable {
    static let fileExtension = "zeon"
    static let utType = "com.selimozbas.zeonshot.project"
    /// Same JSON format, written by DodoShot and by ZeonShot before 2.5.0
    static let legacyFileExtension = "dodo"

    static func canOpen(_ url: URL) -> Bool {
        [fileExtension, legacyFileExtension].contains(url.pathExtension.lowercased())
    }

    let version: Int
    let createdAt: Date
    var modifiedAt: Date
    let captureType: CaptureType
    var annotations: [Annotation]
    let imageData: Data  // PNG data of the original image
    // Added in version 2; optional so version 1 files still decode
    var cropRect: CGRect?
    var annotationCanvasSize: CGSize?

    init(screenshot: Screenshot) throws {
        self.version = 2
        self.createdAt = screenshot.capturedAt
        self.modifiedAt = Date()
        self.captureType = screenshot.captureType
        self.annotations = screenshot.annotations
        self.imageData = screenshot.pngData
        self.cropRect = screenshot.cropRect
        self.annotationCanvasSize = screenshot.annotationCanvasSize
    }

    func toScreenshot() -> Screenshot? {
        guard !imageData.isEmpty else { return nil }
        guard let image = NSImage(data: imageData) else { return nil }
        return Screenshot(
            pngData: imageData,
            imageSize: image.size,
            capturedAt: createdAt,
            captureType: captureType,
            annotations: annotations,
            cropRect: cropRect,
            annotationCanvasSize: annotationCanvasSize
        )
    }

    /// Save project to file
    func save(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .prettyPrinted
        let data = try encoder.encode(self)
        try data.write(to: url)

        // Set custom file icon using thumbnail of the image
        if let thumbnailImage = createThumbnailIcon() {
            NSWorkspace.shared.setIcon(thumbnailImage, forFile: url.path, options: [])
        }
    }

    /// Create a thumbnail icon from the image data
    private func createThumbnailIcon() -> NSImage? {
        guard let originalImage = NSImage(data: imageData) else { return nil }

        let iconSize: CGFloat = 512
        // A drawing handler (not a fixed bitmap) lets Icon Services render each icon size itself;
        // handing it a bitmap makes it log a fault while building the icns.
        return NSImage(size: NSSize(width: iconSize, height: iconSize), flipped: false) { _ in
            // Calculate aspect-fit size
            let originalSize = originalImage.size
            let scale = min(iconSize / originalSize.width, iconSize / originalSize.height)
            let scaledWidth = originalSize.width * scale
            let scaledHeight = originalSize.height * scale
            let xOffset = (iconSize - scaledWidth) / 2
            let yOffset = (iconSize - scaledHeight) / 2

            // Draw rounded rect background (slightly darker)
            let bgRect = NSRect(x: 8, y: 8, width: iconSize - 16, height: iconSize - 16)
            let bgPath = NSBezierPath(roundedRect: bgRect, xRadius: 24, yRadius: 24)
            NSColor(white: 0.15, alpha: 1.0).setFill()
            bgPath.fill()

            // Draw the image scaled to fit
            let imageRect = NSRect(
                x: max(xOffset, 16),
                y: max(yOffset, 16),
                width: min(scaledWidth, iconSize - 32),
                height: min(scaledHeight, iconSize - 32)
            )

            // Clip to rounded rect
            let clipPath = NSBezierPath(roundedRect: imageRect, xRadius: 12, yRadius: 12)
            clipPath.addClip()
            originalImage.draw(in: imageRect, from: .zero, operation: .sourceOver, fraction: 1.0)
            return true
        }
    }

    /// Load project from file
    static func load(from url: URL) throws -> ZeonShotProject {
        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(ZeonShotProject.self, from: data)
    }
}

enum ZeonShotProjectError: Error, LocalizedError {
    case imageConversionFailed
    case invalidFileFormat

    var errorDescription: String? {
        switch self {
        case .imageConversionFailed:
            return "Failed to convert image to PNG format"
        case .invalidFileFormat:
            return "Invalid ZeonShot project file"
        }
    }
}
