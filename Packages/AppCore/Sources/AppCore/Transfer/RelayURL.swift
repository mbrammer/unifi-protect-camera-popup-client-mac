import Foundation

/// HTTP side of the relay, derived from its WebSocket address (one relay for Mac and Android).
public enum RelayURL {
    /// `wss://host[:port]/…` → `https://host[:port]`, `ws://` → `http://`; anything else nil.
    public static func httpBase(fromWebSocket address: String) -> URL? {
        guard let source = URLComponents(string: address),
              let host = source.host, !host.isEmpty else { return nil }
        var base = URLComponents()
        switch source.scheme?.lowercased() {
        case "wss": base.scheme = "https"
        case "ws": base.scheme = "http"
        default: return nil
        }
        base.host = host
        base.port = source.port
        return base.url
    }
}
