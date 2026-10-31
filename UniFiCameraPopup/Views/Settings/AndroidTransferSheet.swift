import AppCore
import SwiftUI

/// Einstellungen › Allgemein › „Auf Android übertragen …“: QR code for the Android app
/// (style of `ActionEditorSheet`; texts are proposals awaiting approval).
struct AndroidTransferSheet: View {
    @StateObject private var service = AndroidTransferService()
    @Environment(\.dismiss) private var dismiss

    private static let qrSize: CGFloat = 220
    private static let qrPadding: CGFloat = 10

    /// What the sheet shows at `now`: a ready code past its expiry is expired, even before the
    /// service's timer fires (never a 0:00 countdown next to a QR code).
    private enum Shown {
        case preparing
        case ready(image: CGImage, expires: Date)
        case failed(String)
        case expired
        case tooLarge
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            content(shown(at: context.date), now: context.date)
        }
        .padding(.vertical, 18)
        .padding(.horizontal, 20)
        .frame(width: 360)
        .background(Tokens.win.color)
        .foregroundStyle(Tokens.fg.color)
        .font(.system(size: 13))
        .onAppear { service.start() }
        .onDisappear { service.cancel() }
    }

    private func shown(at now: Date) -> Shown {
        switch service.state {
        case .preparing: return .preparing
        case .ready(_, let expires):
            if AndroidTransferBuilder.isExpired(expires, at: now) { return .expired }
            guard let image = service.qrImage else { return .failed("Hochladen fehlgeschlagen.") }
            return .ready(image: image, expires: expires)
        case .failed(let message): return .failed(message)
        case .expired: return .expired
        case .tooLarge: return .tooLarge
        }
    }

    private func content(_ shown: Shown, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            Text("Auf Android übertragen")
                .font(.system(size: 15, weight: .bold))
            VStack(spacing: 11) {
                panel(shown)
                caption(shown, now: now)
            }
            .frame(maxWidth: .infinity)
            HStack(spacing: 8) {
                Spacer()
                if let retry = retryTitle(shown) {
                    Button(retry) { service.start() }
                        .buttonStyle(FieldButtonStyle(fontSize: 13, vertical: 5, horizontal: 12))
                }
                Button("Fertig") {
                    service.cancel()
                    dismiss()
                }
                .buttonStyle(AccentButtonStyle(fontSize: 13, vertical: 5, horizontal: 14))
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    /// The QR code, or a placeholder of the same size while there is none.
    @ViewBuilder
    private func panel(_ shown: Shown) -> some View {
        let side = Self.qrSize + 2 * Self.qrPadding
        switch shown {
        case .ready(let image, _):
            Image(image, scale: 1, label: Text("QR-Code"))
                .interpolation(.none)
                .resizable()
                .frame(width: Self.qrSize, height: Self.qrSize)
                .padding(Self.qrPadding)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white))
        case .preparing:
            placeholder(side: side) { ProgressView().controlSize(.small) }
        case .failed, .expired, .tooLarge:
            placeholder(side: side) { EmptyView() }
        }
    }

    private func placeholder<Content: View>(side: CGFloat, @ViewBuilder content: () -> Content) -> some View {
        content()
            .frame(width: side, height: side)
            .background(RoundedRectangle(cornerRadius: 8).fill(Tokens.btn2.color))
    }

    @ViewBuilder
    private func caption(_ shown: Shown, now: Date) -> some View {
        switch shown {
        case .preparing:
            captionText("Wird vorbereitet …")
        case .ready(_, let expires):
            captionText("Öffne am Handy UniFi Camera Popup und wähle „Vom Mac übertragen“.")
            Text(AndroidTransferBuilder.remainingText(seconds: expires.timeIntervalSince(now)))
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(Tokens.muted.color)
            if let skipped = AndroidTransferBuilder.skippedText(count: service.skippedAnnouncements) {
                Text(skipped)
                    .font(.system(size: 12))
                    .foregroundStyle(Tokens.muted.color)
            }
        case .failed(let message):
            captionText(message)
        case .expired:
            captionText("Der Code ist abgelaufen.")
        case .tooLarge:
            captionText("Zu groß für die Übertragung (höchstens 50 MB). Entferne große eigene Ansagen und versuche es erneut.")
        }
    }

    private func captionText(_ text: String) -> some View {
        Text(text)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func retryTitle(_ shown: Shown) -> String? {
        switch shown {
        case .ready, .expired: return "Neuer Code"
        case .failed: return "Erneut versuchen"
        case .preparing, .tooLarge: return nil
        }
    }
}
