import Foundation
@testable import AppCore

enum TransferTestSupport {
    /// `Tests/AppCoreTests/Fixtures/<name>` (read from the source tree, excluded from the target).
    static func fixtureURL(_ name: String, file: StaticString = #filePath) -> URL {
        URL(fileURLWithPath: "\(file)")
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures")
            .appendingPathComponent(name)
    }

    static func hex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }

    static func data(hex: String) -> Data? {
        guard hex.count.isMultiple(of: 2) else { return nil }
        var bytes = [UInt8]()
        bytes.reserveCapacity(hex.count / 2)
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            guard let byte = UInt8(hex[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        return Data(bytes)
    }

    /// A small envelope as the Mac would build it (values are test values).
    static func sampleEnvelope() throws -> TransferEnvelope {
        let json = """
        {
          "schemaVersion": 1,
          "config": {
            "schemaVersion": 1,
            "settings": {
              "mappings": [{
                "entryId": "0B7A3C1E-2D4F-4A6B-8C9D-0E1F2A3B4C5D",
                "webhookId": "",
                "rtspsURL": "",
                "label": "Haustür",
                "width": 480,
                "height": 270,
                "soundEnabled": true,
                "rememberZoom": false,
                "actions": [{
                  "id": "5E6F7A8B-9C0D-4E1F-8A2B-3C4D5E6F7A8B",
                  "title": "Tor öffnen",
                  "url": "https://example.invalid/hook",
                  "method": "POST",
                  "bearerToken": "TEST-ONLY-action-token",
                  "icon": "door",
                  "confirmBeforeRun": true
                }],
                "protectCameraId": "65a1b2c3d4e5f60718293a4b",
                "triggers": ["ring", "person"],
                "webhookTriggerEnabled": false,
                "chimeOnOpen": false,
                "showNameAndTime": true,
                "sizeOverride": {},
                "eventRules": []
              }],
              "defaultPosition": "right",
              "edgeMargin": 16,
              "autoCloseTimeout": 30.5,
              "screenTarget": "main",
              "launchAtLogin": false,
              "autoUpdate": true,
              "protectHost": "192.0.2.10",
              "protectConsoleName": null
            }
          },
          "streamQuality": {"0B7A3C1E-2D4F-4A6B-8C9D-0E1F2A3B4C5D": "low"},
          "secrets": {
            "protectApiKey": "TEST-ONLY-protect-api-key",
            "certificatePin": "TEST-ONLY-certificate-pin",
            "ruleTokens": {"7C8D9E0F-1A2B-4C3D-9E4F-5A6B7C8D9E0F": "TEST-ONLY-rule-token"}
          },
          "sound": {
            "announcements": [{
              "id": "9A8B7C6D-5E4F-4A3B-8C2D-1E0F9A8B7C6D",
              "name": "Hallo",
              "kind": "file",
              "text": "",
              "fileName": "9A8B7C6D-5E4F-4A3B-8C2D-1E0F9A8B7C6D.mp3",
              "duration": 0.5
            }],
            "talkVolume": 0.6666666666666666,
            "announcementVolume": 1
          },
          "files": []
        }
        """
        return try JSONDecoder().decode(TransferEnvelope.self, from: Data(json.utf8))
    }
}
