import Foundation

public struct RecordingSession: Identifiable, Equatable, Sendable {
    public let id: String
    public let baseName: String
    public let folderURL: URL
    public let createdAt: Date?

    public init(baseName: String, folderURL: URL, createdAt: Date? = nil) {
        self.id = folderURL.path
        self.baseName = baseName
        self.folderURL = folderURL
        self.createdAt = createdAt
    }

    public var displayName: String { baseName }
    public var microphoneURL: URL { folderURL.appendingPathComponent("\(baseName)-microphone.caf") }
    public var systemAudioURL: URL { folderURL.appendingPathComponent("\(baseName)-system.m4a") }
    public var mixedAudioURL: URL { folderURL.appendingPathComponent("\(baseName)-mixed.m4a") }
    public var transcriptURL: URL { folderURL.appendingPathComponent("\(baseName)-transcript.txt") }
    public var summaryURL: URL { folderURL.appendingPathComponent("\(baseName)-summary.md") }
    public var hasSavedOutputs: Bool {
        FileManager.default.fileExists(atPath: transcriptURL.path)
            && FileManager.default.fileExists(atPath: summaryURL.path)
    }
}

public struct RecordingOutputs: Equatable, Sendable {
    public let transcript: String
    public let summary: String

    public init(transcript: String, summary: String) {
        self.transcript = transcript
        self.summary = summary
    }
}

public struct ImportedMediaSession: Equatable, Sendable {
    public let session: RecordingSession
    public let mediaURL: URL

    public init(session: RecordingSession, mediaURL: URL) {
        self.session = session
        self.mediaURL = mediaURL
    }
}

public enum RecordingSessionStoreError: LocalizedError, Equatable {
    case missingOutputFile(String)

    public var errorDescription: String? {
        switch self {
        case let .missingOutputFile(path):
            return "Saved meeting output is missing: \(path)"
        }
    }
}

public enum RecordingSessionStore {
    public static func defaultBaseFolder() -> URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Documents", isDirectory: true)
        return documents.appendingPathComponent("PennyScribe Recordings", isDirectory: true)
    }

    public static func timestampString(for date: Date = Date(), timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        return formatter.string(from: date)
    }

    public static func baseName(for date: Date = Date(), timeZone: TimeZone = .current) -> String {
        "PennyScribe-\(timestampString(for: date, timeZone: timeZone))"
    }

    public static func createSessionFolder(
        baseFolder: URL = defaultBaseFolder(),
        date: Date = Date(),
        timeZone: TimeZone = .current
    ) throws -> RecordingSession {
        try FileManager.default.createDirectory(at: baseFolder, withIntermediateDirectories: true)
        let initialBaseName = baseName(for: date, timeZone: timeZone)
        var candidateBaseName = initialBaseName
        var folder = baseFolder.appendingPathComponent(candidateBaseName, isDirectory: true)
        var suffix = 2
        while FileManager.default.fileExists(atPath: folder.path) {
            candidateBaseName = "\(initialBaseName)-\(suffix)"
            folder = baseFolder.appendingPathComponent(candidateBaseName, isDirectory: true)
            suffix += 1
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return RecordingSession(baseName: candidateBaseName, folderURL: folder, createdAt: date)
    }

    public static func importMedia(
        fileURL: URL,
        baseFolder: URL = defaultBaseFolder(),
        date: Date = Date(),
        timeZone: TimeZone = .current
    ) throws -> ImportedMediaSession {
        let session = try createSessionFolder(baseFolder: baseFolder, date: date, timeZone: timeZone)
        do {
            let sourceExtension = fileURL.pathExtension.isEmpty ? "media" : fileURL.pathExtension.lowercased()
            let copiedURL = session.folderURL.appendingPathComponent("\(session.baseName)-source.\(sourceExtension)")
            if FileManager.default.fileExists(atPath: copiedURL.path) {
                try FileManager.default.removeItem(at: copiedURL)
            }
            try FileManager.default.copyItem(at: fileURL, to: copiedURL)
            return ImportedMediaSession(session: session, mediaURL: copiedURL)
        } catch {
            try? FileManager.default.removeItem(at: session.folderURL)
            throw error
        }
    }

    public static func saveOutputs(transcript: String, summary: String, for session: RecordingSession) throws {
        try FileManager.default.createDirectory(at: session.folderURL, withIntermediateDirectories: true)
        try transcript.write(to: session.transcriptURL, atomically: true, encoding: .utf8)
        try summary.write(to: session.summaryURL, atomically: true, encoding: .utf8)
    }

    public static func loadOutputs(for session: RecordingSession) throws -> RecordingOutputs {
        guard FileManager.default.fileExists(atPath: session.transcriptURL.path) else {
            throw RecordingSessionStoreError.missingOutputFile(session.transcriptURL.path)
        }
        guard FileManager.default.fileExists(atPath: session.summaryURL.path) else {
            throw RecordingSessionStoreError.missingOutputFile(session.summaryURL.path)
        }
        let transcript = try String(contentsOf: session.transcriptURL, encoding: .utf8)
        let summary = try String(contentsOf: session.summaryURL, encoding: .utf8)
        return RecordingOutputs(transcript: transcript, summary: summary)
    }

    public static func listSessions(baseFolder: URL = defaultBaseFolder()) throws -> [RecordingSession] {
        try sessions(baseFolder: baseFolder, requireSavedOutputs: true)
    }

    public static func listRecordingSessions(baseFolder: URL = defaultBaseFolder()) throws -> [RecordingSession] {
        try sessions(baseFolder: baseFolder, requireSavedOutputs: false)
    }

    private static func sessions(baseFolder: URL, requireSavedOutputs: Bool) throws -> [RecordingSession] {
        guard FileManager.default.fileExists(atPath: baseFolder.path) else { return [] }
        let urls = try FileManager.default.contentsOfDirectory(
            at: baseFolder,
            includingPropertiesForKeys: [.isDirectoryKey, .creationDateKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        )

        let sessions = try urls.compactMap { url -> RecordingSession? in
            let values = try url.resourceValues(forKeys: [.isDirectoryKey, .creationDateKey, .contentModificationDateKey])
            guard values.isDirectory == true else { return nil }
            let folderName = url.lastPathComponent
            let baseName = normalizedBaseName(forFolderName: folderName)
            let session = RecordingSession(baseName: baseName, folderURL: url, createdAt: values.creationDate ?? values.contentModificationDate)
            guard !requireSavedOutputs || session.hasSavedOutputs else { return nil }
            return session
        }

        return sessions.sorted { lhs, rhs in
            if let leftDate = lhs.createdAt, let rightDate = rhs.createdAt, leftDate != rightDate {
                return leftDate > rightDate
            }
            return lhs.folderURL.lastPathComponent > rhs.folderURL.lastPathComponent
        }
    }

    private static func normalizedBaseName(forFolderName folderName: String) -> String {
        folderName
    }
}
