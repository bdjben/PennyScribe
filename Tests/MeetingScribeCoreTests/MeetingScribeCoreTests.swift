import AVFoundation
import XCTest
@testable import MeetingScribeCore

final class MeetingScribeCoreTests: XCTestCase {
    func testSummaryModelsExposeRequestedDisplayNamesAndApiIDs() {
        XCTAssertEqual(SummaryModel.allCases.map(\.displayName), ["GPT-5.4-mini", "GPT-5.4", "GPT-5.5"])
        XCTAssertEqual(SummaryModel.gpt54Mini.apiID, "gpt-5.4-mini")
        XCTAssertEqual(SummaryModel.gpt54.apiID, "gpt-5.4")
        XCTAssertEqual(SummaryModel.gpt55.apiID, "gpt-5.5")
    }

    func testPromptIncludesTranscriptAndMeetingSummarySections() {
        let prompt = SummaryPromptBuilder.prompt(transcript: "Speaker A: Hello\nSpeaker B: Roadmap update")

        XCTAssertTrue(prompt.contains("Speaker A: Hello"))
        XCTAssertTrue(prompt.contains("Executive summary"))
        XCTAssertTrue(prompt.contains("Decisions"))
        XCTAssertTrue(prompt.contains("Action items"))
        XCTAssertTrue(prompt.contains("Risks / blockers"))
    }

    func testTranscriptionFormIncludesRequiredDiarizationChunkingStrategy() throws {
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString + ".m4a")
        try Data("audio".utf8).write(to: tmp)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let form = try OpenAIClient.transcriptionForm(audioURL: tmp)

        let body = String(decoding: form.body, as: UTF8.self)
        XCTAssertTrue(form.contentType.contains("multipart/form-data; boundary="))
        XCTAssertTrue(body.contains("name=\"model\""))
        XCTAssertTrue(body.contains("gpt-4o-transcribe-diarize"))
        XCTAssertTrue(body.contains("name=\"response_format\""))
        XCTAssertTrue(body.contains("json"))
        XCTAssertTrue(body.contains("name=\"chunking_strategy\""))
        XCTAssertTrue(body.contains("auto"))
        XCTAssertTrue(body.contains("name=\"file\""))
        XCTAssertTrue(body.contains("audio"))
    }

    func testRecordingSessionUsesTimestampedFolderAndFileNames() throws {
        let baseFolder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
        let date = Date(timeIntervalSince1970: 1_775_000_529)
        defer { try? FileManager.default.removeItem(at: baseFolder) }

        let session = try RecordingSessionStore.createSessionFolder(baseFolder: baseFolder, date: date, timeZone: TimeZone(secondsFromGMT: 0)!)

        XCTAssertEqual(session.baseName, "PennyScribe-2026-03-31-234209")
        XCTAssertEqual(session.folderURL.lastPathComponent, "PennyScribe-2026-03-31-234209")
        XCTAssertEqual(session.microphoneURL.lastPathComponent, "PennyScribe-2026-03-31-234209-microphone.caf")
        XCTAssertEqual(session.systemAudioURL.lastPathComponent, "PennyScribe-2026-03-31-234209-system.m4a")
        XCTAssertEqual(session.mixedAudioURL.lastPathComponent, "PennyScribe-2026-03-31-234209-mixed.m4a")
        XCTAssertTrue(FileManager.default.fileExists(atPath: session.folderURL.path))
    }

    func testRecordingSessionStorePersistsAndReloadsTranscriptAndSummary() throws {
        let baseFolder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
        let date = Date(timeIntervalSince1970: 1_775_000_529)
        defer { try? FileManager.default.removeItem(at: baseFolder) }

        let session = try RecordingSessionStore.createSessionFolder(baseFolder: baseFolder, date: date, timeZone: TimeZone(secondsFromGMT: 0)!)
        try RecordingSessionStore.saveOutputs(transcript: "Speaker 1: hello", summary: "# Summary", for: session)
        let outputs = try RecordingSessionStore.loadOutputs(for: session)
        let sessions = try RecordingSessionStore.listSessions(baseFolder: baseFolder)

        XCTAssertEqual(outputs.transcript, "Speaker 1: hello")
        XCTAssertEqual(outputs.summary, "# Summary")
        XCTAssertEqual(session.transcriptURL.lastPathComponent, "PennyScribe-2026-03-31-234209-transcript.txt")
        XCTAssertEqual(session.summaryURL.lastPathComponent, "PennyScribe-2026-03-31-234209-summary.md")
        XCTAssertEqual(sessions.map(\.baseName), ["PennyScribe-2026-03-31-234209"])
    }

    func testRecordingSessionStoreThrowsWhenSavedOutputsAreMissing() throws {
        let baseFolder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: baseFolder) }
        let session = try RecordingSessionStore.createSessionFolder(baseFolder: baseFolder, date: Date(timeIntervalSince1970: 1_775_000_529), timeZone: TimeZone(secondsFromGMT: 0)!)

        XCTAssertThrowsError(try RecordingSessionStore.loadOutputs(for: session))
    }

    func testRecordingSessionStoreDoesNotListSessionsWithoutSavedOutputs() throws {
        let baseFolder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: baseFolder) }
        _ = try RecordingSessionStore.createSessionFolder(baseFolder: baseFolder, date: Date(timeIntervalSince1970: 1_775_000_529), timeZone: TimeZone(secondsFromGMT: 0)!)

        XCTAssertEqual(try RecordingSessionStore.listSessions(baseFolder: baseFolder), [])
    }

    func testRecordingSessionStoreListsCompletedSessionsSeparatelyFromRecordingFolders() throws {
        let baseFolder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: baseFolder) }
        let incomplete = try RecordingSessionStore.createSessionFolder(baseFolder: baseFolder, date: Date(timeIntervalSince1970: 1_775_000_529), timeZone: TimeZone(secondsFromGMT: 0)!)
        let complete = try RecordingSessionStore.createSessionFolder(baseFolder: baseFolder, date: Date(timeIntervalSince1970: 1_775_000_530), timeZone: TimeZone(secondsFromGMT: 0)!)
        try RecordingSessionStore.saveOutputs(transcript: "done", summary: "summary", for: complete)

        XCTAssertEqual(try RecordingSessionStore.listSessions(baseFolder: baseFolder).map(\.baseName), [complete.baseName])
        XCTAssertTrue(try RecordingSessionStore.listRecordingSessions(baseFolder: baseFolder).map(\.baseName).contains(incomplete.baseName))
        XCTAssertTrue(try RecordingSessionStore.listRecordingSessions(baseFolder: baseFolder).map(\.baseName).contains(complete.baseName))
    }

    func testRecordingSessionStoreListsLegacyTimestampOnlySavedOutputs() throws {
        let baseFolder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
        let legacyFolder = baseFolder.appendingPathComponent("2026-03-31-234209", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: baseFolder) }
        try FileManager.default.createDirectory(at: legacyFolder, withIntermediateDirectories: true)
        try "legacy transcript".write(to: legacyFolder.appendingPathComponent("2026-03-31-234209-transcript.txt"), atomically: true, encoding: .utf8)
        try "legacy summary".write(to: legacyFolder.appendingPathComponent("2026-03-31-234209-summary.md"), atomically: true, encoding: .utf8)

        let sessions = try RecordingSessionStore.listSessions(baseFolder: baseFolder)
        let outputs = try RecordingSessionStore.loadOutputs(for: sessions[0])

        XCTAssertEqual(sessions.map(\.baseName), ["2026-03-31-234209"])
        XCTAssertEqual(outputs.transcript, "legacy transcript")
        XCTAssertEqual(outputs.summary, "legacy summary")
    }

    func testUploadedAudioAndVideoContentTypesAreSupported() {
        XCTAssertEqual(OpenAIClient.contentType(for: URL(fileURLWithPath: "/tmp/clip.mp4")), "video/mp4")
        XCTAssertEqual(OpenAIClient.contentType(for: URL(fileURLWithPath: "/tmp/clip.mov")), "video/quicktime")
        XCTAssertEqual(OpenAIClient.contentType(for: URL(fileURLWithPath: "/tmp/clip.webm")), "video/webm")
        XCTAssertEqual(OpenAIClient.contentType(for: URL(fileURLWithPath: "/tmp/audio.m4a")), "audio/mp4")
        XCTAssertEqual(OpenAIClient.contentType(for: URL(fileURLWithPath: "/tmp/audio.wav")), "audio/wav")
    }

    func testImportMediaCopiesAudioOrVideoIntoTimestampedPennyScribeSession() throws {
        let baseFolder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
        let source = baseFolder.appendingPathComponent("input files", isDirectory: true).appendingPathComponent("zoom-call.mp4")
        defer { try? FileManager.default.removeItem(at: baseFolder) }
        try FileManager.default.createDirectory(at: source.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("video".utf8).write(to: source)

        let imported = try RecordingSessionStore.importMedia(fileURL: source, baseFolder: baseFolder, date: Date(timeIntervalSince1970: 1_775_000_529), timeZone: TimeZone(secondsFromGMT: 0)!)

        XCTAssertEqual(imported.session.baseName, "PennyScribe-2026-03-31-234209")
        XCTAssertEqual(imported.mediaURL.lastPathComponent, "PennyScribe-2026-03-31-234209-source.mp4")
        XCTAssertEqual(try Data(contentsOf: imported.mediaURL), Data("video".utf8))
    }

    func testImportMediaCleansUpTimestampedSessionIfCopyFails() throws {
        let baseFolder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
        let missingSource = baseFolder.appendingPathComponent("missing.mp4")
        defer { try? FileManager.default.removeItem(at: baseFolder) }

        XCTAssertThrowsError(try RecordingSessionStore.importMedia(fileURL: missingSource, baseFolder: baseFolder, date: Date(timeIntervalSince1970: 1_775_000_529), timeZone: TimeZone(secondsFromGMT: 0)!))
        let remainingSessions = try RecordingSessionStore.listRecordingSessions(baseFolder: baseFolder)
        XCTAssertEqual(remainingSessions, [])
    }

    func testPennyScribeBrandingPackagingAndIconContract() throws {
        let packageSource = try Self.projectFile("Package.swift")
        let appSource = try Self.projectFile("Sources/MeetingScribe/MeetingScribeApp.swift")
        let contentSource = try Self.projectFile("Sources/MeetingScribe/ContentView.swift")
        let buildScript = try Self.projectFile("scripts/build_macos_app.py")
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)

        XCTAssertTrue(packageSource.contains("name: \"PennyScribe\""))
        XCTAssertTrue(packageSource.contains(".executable(name: \"PennyScribe\""))
        XCTAssertTrue(appSource.contains("WindowGroup(\"PennyScribe\")"))
        XCTAssertTrue(contentSource.contains("Text(\"PennyScribe\")"))
        XCTAssertTrue(contentSource.contains("Choose Audio/Video"))
        XCTAssertTrue(buildScript.contains("PRODUCT = \"PennyScribe\""))
        XCTAssertTrue(buildScript.contains("VERSION = \"1.0\""))
        XCTAssertTrue(buildScript.contains("PennyScribe.icns"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("assets/PennyScribe.icns").path))
    }

    func testTranscriptionParserAcceptsOutputTextAndSegments() throws {
        let json = Data("""
        {
          "text": "Speaker 1: hello",
          "segments": [
            {"speaker": "Speaker 1", "start": 0, "end": 1.2, "text": "hello"}
          ]
        }
        """.utf8)

        let parsed = try TranscriptionResult.parse(json)
        XCTAssertEqual(parsed.text, "Speaker 1: hello")
        XCTAssertTrue(parsed.detailText.contains("[0.0s–1.2s] Speaker 1: hello"))
    }

    func testAudioMixerTranscodesSingleCAFInputToM4AOutput() async throws {
        let folder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let cafURL = folder.appendingPathComponent("microphone.caf")
        let outputURL = folder.appendingPathComponent("meeting-mixed.m4a")
        try Self.writeSilentCAF(to: cafURL)

        try await AudioMixer.mix(microphoneURL: cafURL, systemURL: nil, outputURL: outputURL)

        let magic = try Data(contentsOf: outputURL).prefix(4)
        XCTAssertNotEqual(String(decoding: magic, as: UTF8.self), "caff")
        let asset = AVURLAsset(url: outputURL)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertFalse(tracks.isEmpty)
    }

    func testAudioFileSinkWritesBuffersWithoutMainActorState() throws {
        let folder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let cafURL = folder.appendingPathComponent("sink.caf")
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
        let sink = try AudioFileSink(url: cafURL, settings: format.settings)
        let buffer = Self.silentBuffer(format: format)

        try DispatchQueue(label: "MeetingScribeTests.realtime-like-queue").sync {
            try sink.write(buffer)
        }

        XCTAssertTrue(FileManager.default.fileExists(atPath: cafURL.path))
        XCTAssertNil(sink.lastError)
    }

    func testMeetingRecorderDoesNotInstallRealtimeMicrophoneTapInsideMainActorType() throws {
        let recorderSource = try Self.projectFile("Sources/MeetingScribe/MeetingRecorder.swift")
        let microphoneCaptureSource = try Self.projectFile("Sources/MeetingScribeCore/MicrophoneCapture.swift")

        XCTAssertFalse(recorderSource.contains("installTap("), "AVAudioEngine tap closures must not be lexically created inside the @MainActor MeetingRecorder type.")
        XCTAssertTrue(microphoneCaptureSource.contains("installTap("), "The microphone tap should be isolated in the non-actor MicrophoneCapture implementation.")
    }

    private static func writeSilentCAF(to url: URL) throws {
        let sampleRate = 44_100.0
        let channels: AVAudioChannelCount = 1
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: channels)!
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let buffer = Self.silentBuffer(format: format)
        try file.write(from: buffer)
    }

    private static func silentBuffer(format: AVAudioFormat) -> AVAudioPCMBuffer {
        let frameCount: AVAudioFrameCount = 4096
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
        buffer.frameLength = frameCount
        return buffer
    }

    private static func projectFile(_ relativePath: String) throws -> String {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let url = root.appendingPathComponent(relativePath)
        return try String(contentsOf: url, encoding: .utf8)
    }
}
