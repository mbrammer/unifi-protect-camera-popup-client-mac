import AppCore
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

/// „Auf Android übertragen“: packs the settings and announcements (`AndroidTransferBuilder`),
/// encrypts them under a fresh `TransferCode` and puts the blob on the relay. The QR code is the
/// only way to it; the relay hands it out once, at most `codeLifetime` after the upload.
@MainActor
final class AndroidTransferService: ObservableObject {
    enum State: Equatable {
        case preparing
        /// `qr` is a secret: shown as QR code only, never logged.
        case ready(qr: String, expires: Date)
        case failed(String)
        case expired
        case tooLarge
    }

    @Published private(set) var state: State = .preparing
    /// The QR code of the current `.ready` state, made once per code.
    @Published private(set) var qrImage: CGImage?
    /// Announcements that could not go along (file missing or not convertible; not the Gong).
    @Published private(set) var skippedAnnouncements = 0

    private var work: Task<Void, Never>?
    private var expiry: Task<Void, Never>?
    /// Results of a cancelled run are ignored.
    private var run = UUID()

    private struct Upload: Sendable {
        let qr: String
        let expires: Date
        let skipped: Int
    }

    func start() {
        cancel()
        state = .preparing
        qrImage = nil
        skippedAnnouncements = 0
        let current = UUID()
        run = current

        let snapshot: AndroidTransferSnapshot
        do {
            let values = try SettingsStore.shared.transferSnapshot()
            snapshot = AndroidTransferSnapshot(
                config: values.config,
                streamQuality: values.streamQuality,
                apiKey: values.apiKey,
                pin: values.pin,
                ruleTokens: values.ruleTokens
            )
        } catch {
            finish(.failure(error), run: current)
            return
        }
        let sound = SoundStore.shared.settings
        let folder = SoundStore.shared.folder
        let gong = SoundStore.systemGong
        let relay = AppConfig.relayHTTPBaseURL

        work = Task.detached(priority: .userInitiated) { [weak self] in
            let result: Result<Upload, Error>
            do {
                let package = try await AndroidTransferBuilder.package(
                    snapshot: snapshot,
                    sound: sound,
                    soundFolder: folder,
                    systemGongDuration: try? AnnouncementAudio.duration(of: gong)
                )
                let code = TransferCode.generate()
                let blob = try TransferCrypto.seal(package.plaintext, code: code)
                try Task.checkCancellation()
                // The relay's 10 minutes start with the upload; taken before it, the code never
                // looks valid longer than the relay keeps it.
                let expires = Date().addingTimeInterval(AndroidTransferBuilder.codeLifetime)
                try await TransferUploader(baseURL: relay).upload(blob, id: code.id)
                result = .success(Upload(qr: code.qrString, expires: expires, skipped: package.skippedAnnouncements))
            } catch {
                result = .failure(error)
            }
            await self?.finish(result, run: current)
        }
    }

    /// Stops a running upload and the countdown („Fertig“, sheet closed). A blob already on the
    /// relay stays there until it expires.
    func cancel() {
        run = UUID()
        work?.cancel()
        work = nil
        expiry?.cancel()
        expiry = nil
    }

    private func finish(_ result: Result<Upload, Error>, run finished: UUID) {
        guard finished == run else { return }
        work = nil
        switch result {
        case .success(let upload):
            guard let image = Self.qrImage(upload.qr) else {
                NSLog("AndroidTransfer: QR code could not be generated")
                state = .failed("Hochladen fehlgeschlagen.")
                return
            }
            qrImage = image
            skippedAnnouncements = upload.skipped
            state = .ready(qr: upload.qr, expires: upload.expires)
            scheduleExpiry(at: upload.expires, run: finished)
        case .failure(let error as TransferError) where error == .tooLarge:
            state = .tooLarge
        case .failure(let error):
            if error is CancellationError { return }
            NSLog("AndroidTransfer: upload failed (%@)", Self.category(of: error))
            state = .failed("Hochladen fehlgeschlagen.")
        }
    }

    /// Backs the sheet's own check (`AndroidTransferBuilder.isExpired` on every tick), so the state
    /// also turns `.expired` while the sheet is not redrawn.
    private func scheduleExpiry(at date: Date, run scheduled: UUID) {
        expiry = Task { [weak self] in
            let seconds = max(0, date.timeIntervalSinceNow)
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled, let self, self.run == scheduled, case .ready = self.state else { return }
            self.state = .expired
            self.qrImage = nil
        }
    }

    /// One pixel per module (correction level M); the sheet scales it up without interpolation.
    private static func qrImage(_ text: String) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        return CIContext().createCGImage(output, from: output.extent)
    }

    /// Kind of error only: no ids, keys or addresses in the log.
    private static func category(of error: Error) -> String {
        if let error = error as? TransferError { return "\(error)" }
        if let error = error as? URLError { return "URLError \(error.code.rawValue)" }
        return String(describing: type(of: error))
    }
}
