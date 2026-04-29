import Foundation

public struct TranscriptionResult: Equatable {
    public let text: String
    public let detailText: String

    public init(text: String, detailText: String? = nil) {
        self.text = text
        self.detailText = detailText ?? text
    }

    public static func parse(_ data: Data) throws -> TranscriptionResult {
        let object = try JSONSerialization.jsonObject(with: data)
        guard let dict = object as? [String: Any] else {
            let raw = String(decoding: data, as: UTF8.self)
            return TranscriptionResult(text: raw)
        }

        let text = (dict["text"] as? String)
            ?? (dict["output_text"] as? String)
            ?? extractTextFromResponsesOutput(dict)
            ?? String(decoding: data, as: UTF8.self)

        let segments = dict["segments"] as? [[String: Any]] ?? []
        if segments.isEmpty {
            return TranscriptionResult(text: text)
        }

        let lines = segments.compactMap { segment -> String? in
            let segmentText = segment["text"] as? String ?? ""
            guard !segmentText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            let speaker = (segment["speaker"] as? String)
                ?? (segment["speaker_label"] as? String)
                ?? (segment["speaker_id"] as? String)
                ?? "Speaker"
            let start = secondsString(segment["start"])
            let end = secondsString(segment["end"])
            if let start, let end {
                return "[\(start)–\(end)] \(speaker): \(segmentText.trimmingCharacters(in: .whitespacesAndNewlines))"
            }
            return "\(speaker): \(segmentText.trimmingCharacters(in: .whitespacesAndNewlines))"
        }

        return TranscriptionResult(text: text, detailText: lines.joined(separator: "\n"))
    }

    private static func secondsString(_ value: Any?) -> String? {
        if let number = value as? NSNumber {
            return String(format: "%.1fs", number.doubleValue)
        }
        if let double = value as? Double {
            return String(format: "%.1fs", double)
        }
        if let string = value as? String, let double = Double(string) {
            return String(format: "%.1fs", double)
        }
        return nil
    }

    private static func extractTextFromResponsesOutput(_ dict: [String: Any]) -> String? {
        guard let output = dict["output"] as? [[String: Any]] else { return nil }
        var chunks: [String] = []
        for item in output {
            guard let content = item["content"] as? [[String: Any]] else { continue }
            for part in content {
                if let text = part["text"] as? String {
                    chunks.append(text)
                }
            }
        }
        return chunks.isEmpty ? nil : chunks.joined(separator: "\n")
    }
}
