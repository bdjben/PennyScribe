@preconcurrency import AVFoundation
import CoreGraphics
import Foundation
import MeetingScribeCore
@preconcurrency import ScreenCaptureKit

@MainActor
final class MeetingRecorder: NSObject, ObservableObject {
    @Published private(set) var isRecording = false
    @Published private(set) var isBusy = false
    @Published private(set) var status = "Ready"
    @Published private(set) var lastMixedAudioURL: URL?
    @Published private(set) var currentFolderURL: URL?

    private let engine = AVAudioEngine()
    private var microphoneSink: AudioFileSink?
    private var micURL: URL?
    nonisolated(unsafe) private var systemURL: URL?
    private var stream: SCStream?
    nonisolated(unsafe) private var writer: AVAssetWriter?
    nonisolated(unsafe) private var writerInput: AVAssetWriterInput?
    nonisolated(unsafe) private var writerStarted = false
    private let systemAudioQueue = DispatchQueue(label: "MeetingScribe.system-audio")

    func start() async throws {
        guard !isRecording, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        status = "Checking permissions…"
        try await requestMicrophoneAccess()
        requestScreenCaptureAccessIfNeeded()

        let folder = try Self.createRecordingFolder()
        currentFolderURL = folder
        micURL = folder.appendingPathComponent("microphone.caf")
        systemURL = folder.appendingPathComponent("system.m4a")
        lastMixedAudioURL = nil

        do {
            try startMicrophone(to: micURL!)
            try await startSystemAudio(to: systemURL!)
        } catch {
            await cleanupPartialRecording()
            throw error
        }

        isRecording = true
        status = "Recording microphone + system audio…"
    }

    func stop() async throws -> URL {
        guard isRecording, !isBusy else {
            if let lastMixedAudioURL { return lastMixedAudioURL }
            throw RecorderError.notRecording
        }
        isBusy = true
        defer { isBusy = false }
        status = "Stopping recording…"
        isRecording = false

        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        let stoppedMicrophoneSink = microphoneSink
        microphoneSink = nil

        if let stream {
            try? await stream.stopCapture()
            self.stream = nil
        }

        let systemFinishedURL = try await finishSystemWriter()
        if let error = stoppedMicrophoneSink?.lastError {
            throw RecorderError.microphoneWriteFailed(error.localizedDescription)
        }
        let finalURL = (currentFolderURL ?? Self.recordingsBaseFolder()).appendingPathComponent("meeting-mixed.m4a")
        status = "Mixing microphone + system tracks…"
        try await AudioMixer.mix(microphoneURL: micURL, systemURL: systemFinishedURL, outputURL: finalURL)
        lastMixedAudioURL = finalURL
        status = "Recording saved: \(finalURL.lastPathComponent)"
        return finalURL
    }

    private func cleanupPartialRecording() async {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        microphoneSink = nil
        if let stream {
            try? await stream.stopCapture()
            self.stream = nil
        }
        writerInput?.markAsFinished()
        writer?.cancelWriting()
        writer = nil
        writerInput = nil
        writerStarted = false
        micURL = nil
        systemURL = nil
        currentFolderURL = nil
        status = "Recording setup failed; cleaned up partial capture."
    }

    private func startMicrophone(to url: URL) throws {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        let sink = try AudioFileSink(url: url, settings: format.settings)
        microphoneSink = sink
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { buffer, _ in
            try? sink.write(buffer)
        }
        engine.prepare()
        try engine.start()
    }

    private func startSystemAudio(to url: URL) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let display = content.displays.first else { throw RecorderError.noDisplay }
        let filter = SCContentFilter(display: display, excludingWindows: [])
        let configuration = SCStreamConfiguration()
        configuration.width = 2
        configuration.height = 2
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 1)
        configuration.showsCursor = false
        configuration.capturesAudio = true
        configuration.excludesCurrentProcessAudio = true
        configuration.sampleRate = 48_000
        configuration.channelCount = 2

        writer = nil
        writerInput = nil
        writerStarted = false
        systemURL = url

        let stream = SCStream(filter: filter, configuration: configuration, delegate: nil)
        try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: systemAudioQueue)
        try await stream.startCapture()
        self.stream = stream
    }

    private func finishSystemWriter() async throws -> URL? {
        guard let writer, let systemURL else { return nil }
        writerInput?.markAsFinished()
        return try await withCheckedThrowingContinuation { continuation in
            writer.finishWriting {
                if writer.status == .failed {
                    continuation.resume(throwing: writer.error ?? RecorderError.assetWriterFailed)
                } else {
                    continuation.resume(returning: systemURL)
                }
            }
        }
    }

    private func requestMicrophoneAccess() async throws {
        let granted = await withCheckedContinuation { continuation in
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                continuation.resume(returning: granted)
            }
        }
        guard granted else { throw RecorderError.microphonePermissionDenied }
    }

    private func requestScreenCaptureAccessIfNeeded() {
        if !CGPreflightScreenCaptureAccess() {
            _ = CGRequestScreenCaptureAccess()
        }
    }

    private static func createRecordingFolder() throws -> URL {
        let folder = recordingsBaseFolder().appendingPathComponent(Self.timestamp(), isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private static func recordingsBaseFolder() -> URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Documents", isDirectory: true)
        return documents.appendingPathComponent("MeetingScribe Recordings", isDirectory: true)
    }

    private static func timestamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        return formatter.string(from: Date())
    }
}

extension MeetingRecorder: SCStreamOutput {
    nonisolated func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of outputType: SCStreamOutputType) {
        guard outputType == .audio, sampleBuffer.isValid, CMSampleBufferDataIsReady(sampleBuffer) else { return }
        appendSystemAudio(sampleBuffer)
    }

    nonisolated private func appendSystemAudio(_ sampleBuffer: CMSampleBuffer) {
        guard let description = CMSampleBufferGetFormatDescription(sampleBuffer),
              let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee
        else { return }

        do {
            if writer == nil {
                guard let systemURL else { return }
                writer = try AVAssetWriter(outputURL: systemURL, fileType: .m4a)
                let settings: [String: Any] = [
                    AVFormatIDKey: kAudioFormatMPEG4AAC,
                    AVSampleRateKey: asbd.mSampleRate,
                    AVNumberOfChannelsKey: max(1, Int(asbd.mChannelsPerFrame)),
                    AVEncoderBitRateKey: 192_000
                ]
                let input = AVAssetWriterInput(mediaType: .audio, outputSettings: settings)
                input.expectsMediaDataInRealTime = true
                if writer?.canAdd(input) == true {
                    writer?.add(input)
                    writerInput = input
                }
            }

            guard let writer, let writerInput else { return }
            if !writerStarted {
                writer.startWriting()
                writer.startSession(atSourceTime: CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
                writerStarted = true
            }
            if writerInput.isReadyForMoreMediaData {
                writerInput.append(sampleBuffer)
            }
        } catch {
            Task { @MainActor in self.status = "System audio write failed: \(error.localizedDescription)" }
        }
    }
}

enum RecorderError: LocalizedError {
    case notRecording
    case microphonePermissionDenied
    case microphoneWriteFailed(String)
    case screenRecordingPermissionLikelyDenied
    case noDisplay
    case assetWriterFailed

    var errorDescription: String? {
        switch self {
        case .notRecording: "No recording is currently active."
        case .microphonePermissionDenied: "Microphone permission was denied. Enable it in System Settings → Privacy & Security → Microphone."
        case let .microphoneWriteFailed(message): "Microphone recording failed: \(message)"
        case .screenRecordingPermissionLikelyDenied: "Screen/system-audio capture permission is missing. Enable Screen & System Audio Recording for MeetingScribe in System Settings."
        case .noDisplay: "No display was available for ScreenCaptureKit system-audio capture."
        case .assetWriterFailed: "The system-audio writer failed."
        }
    }
}
