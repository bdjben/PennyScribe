import Foundation

public enum OpenAIClientError: LocalizedError {
    case invalidResponse
    case apiError(status: Int, message: String)
    case missingOutputText

    public var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "OpenAI returned a non-HTTP response."
        case let .apiError(status, message):
            return "OpenAI API error (HTTP \(status)): \(message)"
        case .missingOutputText:
            return "OpenAI response did not include output text."
        }
    }
}

public final class OpenAIClient: @unchecked Sendable {
    private let session: URLSession
    private let baseURL: URL

    public init(session: URLSession = .shared, baseURL: URL = URL(string: "https://api.openai.com/v1")!) {
        self.session = session
        self.baseURL = baseURL
    }

    public func transcribe(audioURL: URL, apiKey: String) async throws -> TranscriptionResult {
        let form = try Self.transcriptionForm(audioURL: audioURL)

        var request = URLRequest(url: baseURL.appendingPathComponent("audio/transcriptions"))
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue(form.contentType, forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 900

        let (data, response) = try await session.upload(for: request, from: form.body)
        try Self.validate(response: response, data: data)
        return try TranscriptionResult.parse(data)
    }

    public static func transcriptionForm(audioURL: URL) throws -> MultipartFormData.FinalizedForm {
        try MultipartFormData()
            .addingField(name: "model", value: "gpt-4o-transcribe-diarize")
            .addingField(name: "response_format", value: "json")
            .addingField(name: "chunking_strategy", value: "auto")
            .addingFile(name: "file", fileURL: audioURL, contentType: Self.contentType(for: audioURL))
            .finalized()
    }

    public func summarize(transcript: String, model: SummaryModel, apiKey: String) async throws -> String {
        let payload: [String: Any] = [
            "model": model.apiID,
            "input": SummaryPromptBuilder.prompt(transcript: transcript)
        ]
        var request = URLRequest(url: baseURL.appendingPathComponent("responses"))
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 900
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await session.data(for: request)
        try Self.validate(response: response, data: data)
        return try Self.outputText(from: data)
    }

    private static func validate(response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { throw OpenAIClientError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let message = extractErrorMessage(from: data) ?? String(decoding: data, as: UTF8.self)
            throw OpenAIClientError.apiError(status: http.statusCode, message: message)
        }
    }

    private static func outputText(from data: Data) throws -> String {
        let object = try JSONSerialization.jsonObject(with: data)
        if let dict = object as? [String: Any] {
            if let outputText = dict["output_text"] as? String, !outputText.isEmpty {
                return outputText
            }
            if let parsed = try? TranscriptionResult.parse(data), !parsed.text.isEmpty {
                return parsed.text
            }
        }
        throw OpenAIClientError.missingOutputText
    }

    private static func extractErrorMessage(from data: Data) -> String? {
        guard
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let error = object["error"] as? [String: Any]
        else { return nil }
        return error["message"] as? String
    }

    public static func contentType(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "mp3": return "audio/mpeg"
        case "m4a": return "audio/mp4"
        case "mp4", "m4v": return "video/mp4"
        case "mov", "qt": return "video/quicktime"
        case "webm": return "video/webm"
        case "wav": return "audio/wav"
        case "flac": return "audio/flac"
        case "ogg", "oga": return "audio/ogg"
        case "mpeg", "mpga": return "audio/mpeg"
        case "caf": return "audio/x-caf"
        default: return "application/octet-stream"
        }
    }
}
