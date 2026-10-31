import AVFoundation
import Foundation

/// Sound files Android cannot take as they are (AIFF, CAF, …) travel as AAC in M4A.
public enum TransferAudioConversion {
    public enum ConversionError: Error {
        case unavailable
        case failed
    }

    /// `AVAssetExportPresetAppleM4A`; `target` must not exist yet.
    public static func toM4A(source: URL, target: URL) async throws {
        let asset = AVURLAsset(url: source)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            throw ConversionError.unavailable
        }
        session.outputURL = target
        session.outputFileType = .m4a
        let box = ExportSessionBox(session: session)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            box.session.exportAsynchronously { continuation.resume() }
        }
        guard session.status == .completed else { throw ConversionError.failed }
    }
}

/// The session is only touched again after its completion handler ran.
private struct ExportSessionBox: @unchecked Sendable {
    let session: AVAssetExportSession
}
