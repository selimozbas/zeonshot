import Foundation
import AppKit

/// Service for generating AI descriptions of screenshots
nonisolated final class LLMService: Sendable {
    static let shared = LLMService()

    private static let prompt = "Please describe this screenshot concisely. Focus on the main content and purpose of what's shown. Keep the description under 100 words."

    /// Longest edge sent to the vision APIs; larger images exceed provider size limits
    /// (Anthropic rejects images over 5 MB / 8000 px) without improving the description.
    private static let maxImageDimension: CGFloat = 1568

    private init() {}

    /// Generate a description of an image using the configured LLM provider
    @MainActor
    func describeImage(_ image: NSImage) async throws -> String {
        let settings = SettingsManager.shared.settings
        let apiKey = settings.llmApiKey
        guard !apiKey.isEmpty else { throw LLMError.noAPIKey }
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            throw LLMError.invalidImage
        }
        return try await describe(cgImage, provider: settings.llmProvider, apiKey: apiKey)
    }

    /// Image encoding and the network round trip don't need the main actor
    @concurrent
    private func describe(_ cgImage: CGImage, provider: LLMProvider, apiKey: String) async throws -> String {
        guard let base64Image = Self.base64PNG(of: cgImage) else { throw LLMError.invalidImage }

        switch provider {
        case .anthropic:
            return try await describeWithAnthropic(base64Image: base64Image, apiKey: apiKey)
        case .openai:
            return try await describeWithOpenAI(base64Image: base64Image, apiKey: apiKey)
        }
    }

    // MARK: - Anthropic API

    private func describeWithAnthropic(base64Image: String, apiKey: String) async throws -> String {
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        request.httpMethod = "POST"
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")
        request.addValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.addValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.httpBody = try JSONEncoder().encode(AnthropicRequest(
            model: "claude-sonnet-4-20250514",
            maxTokens: 1024,
            messages: [.init(role: "user", content: [
                .image(.init(mediaType: "image/png", data: base64Image)),
                .text(Self.prompt)
            ])]
        ))

        let response = try await send(request, decoding: AnthropicResponse.self)
        guard let text = response.content.first(where: { $0.type == "text" })?.text else {
            throw LLMError.invalidResponse
        }
        return text
    }

    // MARK: - OpenAI API

    private func describeWithOpenAI(base64Image: String, apiKey: String) async throws -> String {
        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/chat/completions")!)
        request.httpMethod = "POST"
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")
        request.addValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(OpenAIRequest(
            model: "gpt-4o",
            maxTokens: 500,
            messages: [.init(role: "user", content: [
                .text(Self.prompt),
                .imageURL("data:image/png;base64,\(base64Image)")
            ])]
        ))

        let response = try await send(request, decoding: OpenAIResponse.self)
        guard let content = response.choices.first?.message.content else {
            throw LLMError.invalidResponse
        }
        return content
    }

    // MARK: - Networking

    private func send<Response: Decodable>(_ request: URLRequest, decoding: Response.Type) async throws -> Response {
        let (data, response) = try await URLSession.shared.data(for: request)
        let decoder = JSONDecoder()
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0

        guard (200..<300).contains(status) else {
            // Both providers report failures as {"error": {"message": ...}}; the body may also be HTML from a proxy
            if let apiError = try? decoder.decode(APIErrorResponse.self, from: data) {
                throw LLMError.apiError(apiError.error.message)
            }
            throw LLMError.apiError("HTTP \(status)")
        }
        return try decoder.decode(Response.self, from: data)
    }

    // MARK: - Helpers

    private static func base64PNG(of cgImage: CGImage) -> String? {
        let longestEdge = CGFloat(max(cgImage.width, cgImage.height))
        let scale = min(1, maxImageDimension / longestEdge)
        let width = max(1, Int(CGFloat(cgImage.width) * scale))
        let height = max(1, Int(CGFloat(cgImage.height) * scale))

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil,
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        context.interpolationQuality = .high
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        guard let resized = context.makeImage(),
              let pngData = NSBitmapImageRep(cgImage: resized).representation(using: .png, properties: [:]) else {
            return nil
        }
        return pngData.base64EncodedString()
    }
}

// MARK: - Wire Types

nonisolated private struct AnthropicRequest: Encodable {
    struct Message: Encodable {
        let role: String
        let content: [Content]
    }

    struct ImageSource: Encodable {
        let type = "base64"
        let mediaType: String
        let data: String

        enum CodingKeys: String, CodingKey {
            case type, data
            case mediaType = "media_type"
        }
    }

    enum Content: Encodable {
        case image(ImageSource)
        case text(String)

        private enum CodingKeys: String, CodingKey { case type, source, text }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            switch self {
            case .image(let source):
                try container.encode("image", forKey: .type)
                try container.encode(source, forKey: .source)
            case .text(let text):
                try container.encode("text", forKey: .type)
                try container.encode(text, forKey: .text)
            }
        }
    }

    let model: String
    let maxTokens: Int
    let messages: [Message]

    enum CodingKeys: String, CodingKey {
        case model, messages
        case maxTokens = "max_tokens"
    }
}

nonisolated private struct AnthropicResponse: Decodable {
    struct Block: Decodable {
        let type: String
        let text: String?
    }

    let content: [Block]
}

nonisolated private struct OpenAIRequest: Encodable {
    struct Message: Encodable {
        let role: String
        let content: [Content]
    }

    enum Content: Encodable {
        case text(String)
        case imageURL(String)

        private enum CodingKeys: String, CodingKey { case type, text, imageURL = "image_url" }
        private struct ImageURL: Encodable { let url: String }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            switch self {
            case .text(let text):
                try container.encode("text", forKey: .type)
                try container.encode(text, forKey: .text)
            case .imageURL(let url):
                try container.encode("image_url", forKey: .type)
                try container.encode(ImageURL(url: url), forKey: .imageURL)
            }
        }
    }

    let model: String
    let maxTokens: Int
    let messages: [Message]

    enum CodingKeys: String, CodingKey {
        case model, messages
        case maxTokens = "max_tokens"
    }
}

nonisolated private struct OpenAIResponse: Decodable {
    struct Choice: Decodable {
        struct Message: Decodable { let content: String }
        let message: Message
    }

    let choices: [Choice]
}

nonisolated private struct APIErrorResponse: Decodable {
    struct Detail: Decodable { let message: String }
    let error: Detail
}

// MARK: - LLM Errors
nonisolated enum LLMError: LocalizedError {
    case noAPIKey
    case invalidImage
    case invalidResponse
    case apiError(String)

    var errorDescription: String? {
        switch self {
        case .noAPIKey:
            return "No API key configured. Please add your API key in Settings."
        case .invalidImage:
            return "Could not process the image"
        case .invalidResponse:
            return "Invalid response from API"
        case .apiError(let message):
            return message
        }
    }
}
