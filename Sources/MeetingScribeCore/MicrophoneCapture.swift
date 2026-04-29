@preconcurrency import AVFoundation
import Foundation

public final class MicrophoneCapture: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private let stateLock = NSLock()
    private var activeSink: AudioFileSink?

    public init() {}

    public func start(to url: URL) throws {
        stateLock.lock()
        let alreadyStarted = activeSink != nil
        stateLock.unlock()
        guard !alreadyStarted else { return }

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        let sink = try AudioFileSink(url: url, settings: format.settings)

        input.installTap(onBus: 0, bufferSize: 4096, format: format) { buffer, _ in
            try? sink.write(buffer)
        }

        do {
            engine.prepare()
            try engine.start()
            stateLock.lock()
            activeSink = sink
            stateLock.unlock()
        } catch {
            input.removeTap(onBus: 0)
            stateLock.lock()
            activeSink = nil
            stateLock.unlock()
            throw error
        }
    }

    @discardableResult
    public func stop() -> (any Error)? {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        stateLock.lock()
        let stoppedSink = activeSink
        activeSink = nil
        stateLock.unlock()
        return stoppedSink?.lastError
    }

    public func cancel() {
        _ = stop()
    }
}
