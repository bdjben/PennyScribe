import Foundation

public enum SummaryModel: String, CaseIterable, Identifiable, Codable, Sendable {
    case gpt54Mini = "gpt-5.4-mini"
    case gpt54 = "gpt-5.4"
    case gpt55 = "gpt-5.5"

    public var id: String { rawValue }
    public var apiID: String { rawValue }

    public var displayName: String {
        switch self {
        case .gpt54Mini: "GPT-5.4-mini"
        case .gpt54: "GPT-5.4"
        case .gpt55: "GPT-5.5"
        }
    }
}

public enum SummaryPromptBuilder {
    public static func prompt(transcript: String) -> String {
        """
        You are an expert executive meeting analyst. Create a detailed, useful meeting summary from the diarized transcript below.

        Requirements:
        - Preserve important names, dates, numbers, product names, decisions, and open questions.
        - Separate facts from inferred context. If something is unclear, say so.
        - Prefer concise bullets, but include enough detail that someone who missed the meeting can act.
        - Include speaker-specific ownership when the transcript supports it.

        Output format:
        1. Executive summary
        2. Attendees / speakers inferred from transcript
        3. Key discussion points
        4. Decisions
        5. Action items with owner and due date if available
        6. Risks / blockers
        7. Open questions
        8. Follow-up email draft

        Diarized transcript:
        ---
        \(transcript)
        ---
        """
    }
}

public struct APIKeyProfile: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public let createdAt: Date

    public init(id: UUID = UUID(), name: String, createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
    }
}
