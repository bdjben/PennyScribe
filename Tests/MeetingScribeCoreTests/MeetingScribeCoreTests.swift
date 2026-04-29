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

    func testMultipartFormDataContainsFileAndFields() throws {
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString + ".m4a")
        try Data("audio".utf8).write(to: tmp)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let form = try MultipartFormData()
            .addingField(name: "model", value: "gpt-4o-transcribe-diarize")
            .addingFile(name: "file", fileURL: tmp, contentType: "audio/mp4")
            .finalized()

        let body = String(decoding: form.body, as: UTF8.self)
        XCTAssertTrue(form.contentType.contains("multipart/form-data; boundary="))
        XCTAssertTrue(body.contains("name=\"model\""))
        XCTAssertTrue(body.contains("gpt-4o-transcribe-diarize"))
        XCTAssertTrue(body.contains("name=\"file\""))
        XCTAssertTrue(body.contains("audio"))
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
