import Foundation
import Vision
import AppKit

/// Service for performing OCR on images using Apple's Vision framework
nonisolated final class OCRService: Sendable {
    static let shared = OCRService()

    private init() {}

    /// Perform OCR on an image and return the extracted text
    @MainActor
    func extractText(from image: NSImage) async throws -> String {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            throw OCRError.invalidImage
        }
        return try await recognizeText(in: cgImage)
    }

    /// Vision runs synchronously and is slow on large captures, so keep it off the main actor
    @concurrent
    private func recognizeText(in cgImage: CGImage) async throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        // Without this Vision assumes English, which garbles Turkish and other languages
        request.automaticallyDetectsLanguage = true

        try VNImageRequestHandler(cgImage: cgImage).perform([request])
        let text = (request.results ?? [])
            .compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: "\n")
        guard !text.isEmpty else { throw OCRError.noTextFound }
        return text
    }

    /// Finds sensitive text (emails, card numbers, keys...) and returns where it is, as normalized
    /// rectangles (0...1, top-left origin) on the image.
    @MainActor
    func sensitiveTextRegions(in image: NSImage) async throws -> [CGRect] {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            throw OCRError.invalidImage
        }
        return try await locateSensitiveText(in: cgImage)
    }

    @concurrent
    private func locateSensitiveText(in cgImage: CGImage) async throws -> [CGRect] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        // Correction would "fix" tokens and card numbers into something else
        request.usesLanguageCorrection = false
        request.automaticallyDetectsLanguage = true
        try VNImageRequestHandler(cgImage: cgImage).perform([request])

        var regions: [CGRect] = []
        for observation in request.results ?? [] {
            guard let candidate = observation.topCandidates(1).first else { continue }
            for match in SensitiveDataDetector.matches(in: candidate.string) {
                // Fall back to the whole line if Vision can't box the exact characters
                let box = (try? candidate.boundingBox(for: match.range))?.boundingBox ?? observation.boundingBox
                // Vision uses a bottom-left origin
                regions.append(CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height))
            }
        }
        return regions
    }

    /// Copy extracted text to clipboard
    @MainActor
    func copyToClipboard(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }
}

nonisolated enum OCRError: LocalizedError {
    case invalidImage
    case noTextFound

    var errorDescription: String? {
        switch self {
        case .invalidImage:
            return "Could not process image for text extraction"
        case .noTextFound:
            return "No text found in image"
        }
    }
}
