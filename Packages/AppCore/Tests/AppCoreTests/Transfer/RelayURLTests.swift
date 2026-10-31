import XCTest
@testable import AppCore

final class RelayURLTests: XCTestCase {
    func testProductionRelayMapsToHTTPSHost() {
        // Same string as `AppConfig.serverURL`; Android release uses the same relay.
        XCTAssertEqual(
            RelayURL.httpBase(fromWebSocket: "wss://unifi-protect-camera-popup-server.snackbits.dev/ws")?.absoluteString,
            "https://unifi-protect-camera-popup-server.snackbits.dev"
        )
    }

    func testPlainWebSocketKeepsPort() {
        XCTAssertEqual(RelayURL.httpBase(fromWebSocket: "ws://127.0.0.1:3847/ws")?.absoluteString, "http://127.0.0.1:3847")
    }

    func testOtherSchemesAndMissingHostAreRejected() {
        XCTAssertNil(RelayURL.httpBase(fromWebSocket: "https://example.invalid/ws"))
        XCTAssertNil(RelayURL.httpBase(fromWebSocket: "wss:///ws"))
        XCTAssertNil(RelayURL.httpBase(fromWebSocket: "kein url"))
    }

    func testUploadPathOnBase() {
        let base = RelayURL.httpBase(fromWebSocket: "wss://relay.example.invalid/ws")!
        XCTAssertEqual(base.appendingPathComponent("v2/transfer").appendingPathComponent("ab").absoluteString,
                       "https://relay.example.invalid/v2/transfer/ab")
    }
}
