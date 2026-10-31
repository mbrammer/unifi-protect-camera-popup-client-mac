import AppCore
import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI

/// Einstellungen › Allgemein › „Auf Android übertragen …“: QR code for the Android app
/// (style of `ActionEditorSheet`; texts are proposals awaiting approval).
struct AndroidTransferSheet: View {
    @StateObject private var service = AndroidTransferService()
    @Environment(\.dismiss) private var dismiss

    private static let qrSize: CGFloat = 220
    private static let qrPadding: CGFloat = 10

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text("Auf Android übertragen")
                .font(.system(size: 15, weight: .bold))
            VStack(spacing: 11) {
                panel
                caption
            }
            .frame(maxWidth: .infinity)
            HStack(spacing: 8) {
                Spacer()
                if let retry = retryTitle {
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
        .padding(.vertical, 18)
        .padding(.horizontal, 20)
        .frame(width: 360)
        .background(Tokens.win.color)
        .foregroundStyle(Tokens.fg.color)
        .font(.system(size: 13))
        .onAppear { service.start() }
        .onDisappear { service.cancel() }
    }

    /// The QR code, or a placeholder of the same size while there is none.
    @ViewBuilder
    private var panel: some View {
        let side = Self.qrSize + 2 * Self.qrPadding
        switch service.state {
        case .ready(let qr, _):
            if let image = Self.qrImage(qr) {
                Image(decorative: image, scale: 1)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: Self.qrSize, height: Self.qrSize)
                    .padding(Self.qrPadding)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.white))
                    .accessibilityLabel("QR-Code")
            } else {
                placeholder(side: side) { Text("Hochladen fehlgeschlagen.") }
            }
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
    private var caption: some View {
        switch service.state {
        case .preparing:
            captionText("Wird vorbereitet …")
        case .ready(_, let expires):
            captionText("Öffne am Handy UniFi Camera Popup und wähle „Vom Mac übertragen“.")
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(AndroidTransferBuilder.remainingText(seconds: expires.timeIntervalSince(context.date)))
                    .font(.system(size: 12).monospacedDigit())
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

    private var retryTitle: String? {
        switch service.state {
        case .ready, .expired: return "Neuer Code"
        case .failed: return "Erneut versuchen"
        case .preparing, .tooLarge: return nil
        }
    }

    /// One pixel per module (correction level M); SwiftUI scales it up without interpolation.
    private static func qrImage(_ text: String) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        return CIContext().createCGImage(output, from: output.extent)
    }
}
