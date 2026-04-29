import AVFoundation
import Foundation

public enum AudioMixer {
    public static func mix(microphoneURL: URL?, systemURL: URL?, outputURL: URL) async throws {
        try? FileManager.default.removeItem(at: outputURL)

        let existingInputs = [microphoneURL, systemURL]
            .compactMap { $0 }
            .filter { FileManager.default.fileExists(atPath: $0.path) }

        guard !existingInputs.isEmpty else { throw MixerError.noAudioFiles }

        let composition = AVMutableComposition()
        var insertedAnyTrack = false

        for inputURL in existingInputs {
            let asset = AVURLAsset(url: inputURL)
            let duration = try await asset.load(.duration)
            let audioTracks = try await asset.loadTracks(withMediaType: .audio)
            for sourceTrack in audioTracks {
                guard let compositionTrack = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
                try compositionTrack.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: sourceTrack, at: .zero)
                insertedAnyTrack = true
            }
        }

        guard insertedAnyTrack else { throw MixerError.noAudioTracks }
        guard let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetAppleM4A) else {
            throw MixerError.exportUnavailable
        }
        export.outputURL = outputURL
        export.outputFileType = .m4a
        export.shouldOptimizeForNetworkUse = true

        try await export.export(to: outputURL, as: .m4a)
    }
}

enum MixerError: LocalizedError {
    case noAudioFiles
    case noAudioTracks
    case exportUnavailable

    var errorDescription: String? {
        switch self {
        case .noAudioFiles: "No audio files were created."
        case .noAudioTracks: "The recorded files did not contain audio tracks."
        case .exportUnavailable: "Could not create an audio export session."
        }
    }
}
