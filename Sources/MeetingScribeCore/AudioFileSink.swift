import AVFoundation
import Foundation

public final class AudioFileSink: @unchecked Sendable {
    private let file: AVAudioFile
    private let lock = NSLock()
    private var storedLastError: (any Error)?

    public init(url: URL, settings: [String: Any]) throws {
        self.file = try AVAudioFile(forWriting: url, settings: settings)
    }

    public var lastError: (any Error)? {
        lock.lock()
        defer { lock.unlock() }
        return storedLastError
    }

    public func write(_ buffer: AVAudioPCMBuffer) throws {
        lock.lock()
        defer { lock.unlock() }
        do {
            try file.write(from: buffer)
        } catch {
            storedLastError = error
            throw error
        }
    }
}
