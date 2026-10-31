import CryptoKit
import XCTest
@testable import AppCore

final class TransferPackageTests: XCTestCase {
    private let files = [
        TransferFile(fileName: "11111111-1111-4111-8111-111111111111.mp3", data: Data("erste".utf8)),
        TransferFile(fileName: "22222222-2222-4222-8222-222222222222.m4a", data: Data()),
        TransferFile(fileName: "33333333-3333-4333-8333-333333333333.wav", data: Data(repeating: 0xab, count: 300)),
    ]

    private func jsonLength(_ plain: Data) -> Int {
        plain.prefix(4).reduce(0) { $0 << 8 | Int($1) }
    }

    /// Builds a plaintext by hand: `u32 BE` length + JSON + trailing bytes.
    private func plaintext(json: String, trailing: Data = Data()) -> Data {
        let body = Data(json.utf8)
        let n = UInt32(body.count)
        return Data([UInt8(n >> 24), UInt8(n >> 16 & 0xff), UInt8(n >> 8 & 0xff), UInt8(n & 0xff)]) + body + trailing
    }

    private func envelopeJSON(schemaVersion: Int = 1, files: String = "[]", extra: String = "") -> String {
        """
        {"schemaVersion":\(schemaVersion),"config":{"schemaVersion":1,"settings":{"mappings":[]}},\
        "streamQuality":{},"secrets":{"protectApiKey":"TEST-ONLY","certificatePin":"TEST-ONLY","ruleTokens":{}},\
        "sound":{"announcements":[]},"files":\(files)\(extra)}
        """
    }

    func testPackUnpackRoundTrip() throws {
        let envelope = try TransferTestSupport.sampleEnvelope()
        let plain = try TransferPackage.pack(envelope: envelope, files: files)

        let length = jsonLength(plain)
        XCTAssertEqual(plain.count, 4 + length + 5 + 0 + 300)
        XCTAssertEqual(plain.suffix(305), files.reduce(Data()) { $0 + $1.data })

        let (unpacked, unpackedFiles) = try TransferPackage.unpack(plain)
        XCTAssertEqual(unpackedFiles, files)
        XCTAssertEqual(unpacked.files.map(\.fileName), files.map(\.fileName))
        XCTAssertEqual(unpacked.files.map(\.size), [5, 0, 300])
        XCTAssertEqual(unpacked.files[0].sha256, TransferTestSupport.hex(Data(SHA256.hash(data: Data("erste".utf8)))))
        var expected = envelope
        expected.files = unpacked.files
        XCTAssertEqual(unpacked, expected)
    }

    func testConfigPassesThroughLosslessly() throws {
        let config = Data("""
        {"schemaVersion":1,"settings":{"a":true,"b":0,"c":1.5,"d":-7,"e":9007199254740993,"f":null,\
        "g":"Tür \\"öffnen\\" / ✓","h":[1,false,{"x":[]}],"i":{},"j":0.6666666666666666,"k":1e-7}}
        """.utf8)
        var envelope = try TransferTestSupport.sampleEnvelope()
        envelope.config = try JSONValue(jsonData: config)
        let (unpacked, _) = try TransferPackage.unpack(TransferPackage.pack(envelope: envelope, files: []))

        XCTAssertEqual(unpacked.config, envelope.config)
        let original = try XCTUnwrap(JSONSerialization.jsonObject(with: config) as? NSDictionary)
        let roundTripped = try XCTUnwrap(JSONSerialization.jsonObject(with: unpacked.config.jsonData()) as? NSDictionary)
        XCTAssertEqual(roundTripped, original)
        guard case .object(let settings)? = unpacked.config.objectValue?["settings"] else {
            return XCTFail("settings missing")
        }
        XCTAssertEqual(settings["a"], .bool(true))
        XCTAssertEqual(settings["b"], .integer(0))
        XCTAssertEqual(settings["e"], .integer(9_007_199_254_740_993))
        XCTAssertEqual(settings["f"], .null)
        XCTAssertEqual(settings["j"], .double(0.6666666666666666))
    }

    func testRejectsLengthMismatch() throws {
        let plain = try TransferPackage.pack(envelope: TransferTestSupport.sampleEnvelope(), files: files)
        for broken in [plain.dropLast(), plain + Data([0]), plain.prefix(3), Data([0xff, 0xff, 0xff, 0xff]) + plain.dropFirst(4)] {
            XCTAssertThrowsError(try TransferPackage.unpack(Data(broken))) {
                XCTAssertEqual($0 as? TransferError, .malformed)
            }
        }
        let negative = plaintext(json: envelopeJSON(files: #"[{"fileName":"a.mp3","size":-1,"sha256":"00"}]"#))
        XCTAssertThrowsError(try TransferPackage.unpack(negative)) {
            XCTAssertEqual($0 as? TransferError, .malformed)
        }
        XCTAssertThrowsError(try TransferPackage.unpack(plaintext(json: "{not json"))) {
            XCTAssertEqual($0 as? TransferError, .malformed)
        }
    }

    func testRejectsSha256Mismatch() throws {
        var plain = try TransferPackage.pack(envelope: TransferTestSupport.sampleEnvelope(), files: files)
        plain[plain.count - 1] ^= 0x01
        XCTAssertThrowsError(try TransferPackage.unpack(plain)) {
            XCTAssertEqual($0 as? TransferError, .checksumMismatch)
        }
    }

    func testRejectsFileNameWithSlashOrDotDot() throws {
        let envelope = try TransferTestSupport.sampleEnvelope()
        let longStem = String(repeating: "a", count: 65)
        for name in ["../x.mp3", "a/b.mp3", "..", ".", "", "a\\b.mp3", ".mp3", "a.MP3", "a.ogg", "a.mp3.txt",
                     "a b.mp3", "a_b.mp3", "ä.mp3", "a.mp3\n", "a\n.mp3", "\(longStem).mp3", "a"] {
            XCTAssertThrowsError(try TransferPackage.pack(envelope: envelope, files: [TransferFile(fileName: name, data: Data("x".utf8))]), name) {
                XCTAssertEqual($0 as? TransferError, .invalidFileName)
            }
            let quoted = try XCTUnwrap(String(data: JSONEncoder().encode(name), encoding: .utf8))
            let entry = #"[{"fileName":\#(quoted),"size":1,"sha256":"2d711642b726b04401627ca9fbac32f5c8530fb1903cc4db02258717921a4881"}]"#
            XCTAssertThrowsError(try TransferPackage.unpack(plaintext(json: envelopeJSON(files: entry), trailing: Data("x".utf8))), name) {
                XCTAssertEqual($0 as? TransferError, .invalidFileName)
            }
        }
    }

    func testAcceptsAllowedFileNames() throws {
        let stem64 = String(repeating: "A", count: 64)
        let names = ["\(stem64).mp3", "x.m4a", "Z-9.aac", "0B7A3C1E-2D4F-4A6B-8C9D-0E1F2A3B4C5D.wav"]
        let plain = try TransferPackage.pack(envelope: TransferTestSupport.sampleEnvelope(),
                                             files: names.map { TransferFile(fileName: $0, data: Data($0.utf8)) })
        XCTAssertEqual(try TransferPackage.unpack(plain).1.map(\.fileName), names)
    }

    func testRejectsDuplicateFileNames() throws {
        let file = TransferFile(fileName: "a.mp3", data: Data("x".utf8))
        XCTAssertThrowsError(try TransferPackage.pack(envelope: TransferTestSupport.sampleEnvelope(), files: [file, file])) {
            XCTAssertEqual($0 as? TransferError, .invalidFileName)
        }
        let one = #"{"fileName":"a.mp3","size":1,"sha256":"2d711642b726b04401627ca9fbac32f5c8530fb1903cc4db02258717921a4881"}"#
        let plain = plaintext(json: envelopeJSON(files: "[\(one),\(one)]"), trailing: Data("xx".utf8))
        XCTAssertThrowsError(try TransferPackage.unpack(plain)) {
            XCTAssertEqual($0 as? TransferError, .invalidFileName)
        }
    }

    func testSoundNeverCarriesMicrophone() throws {
        let settings = SoundSettings(announcements: [], microphoneUID: "BuiltInMicrophoneDevice", talkVolume: 0.5)
        let sound = try TransferEnvelope.sound(from: settings)
        XCTAssertNil(sound.objectValue?["microphoneUID"])
        XCTAssertEqual(sound.objectValue?["talkVolume"], .double(0.5))
        XCTAssertEqual(sound.objectValue?["cameraVolume"], .double(0.5), "legacy alias of talkVolume stays")

        var envelope = try TransferTestSupport.sampleEnvelope()
        envelope.sound = .object(["microphoneUID": .string("x"), "announcements": .array([])])
        XCTAssertNil(envelope.sound.objectValue?["microphoneUID"])
        let built = TransferEnvelope(config: envelope.config, streamQuality: [:], secrets: envelope.secrets,
                                     sound: .object(["microphoneUID": .string("x")]))
        XCTAssertNil(built.sound.objectValue?["microphoneUID"])

        let decoded = try TransferPackage.unpack(plaintext(json: envelopeJSON().replacingOccurrences(
            of: #""sound":{"announcements":[]}"#, with: #""sound":{"announcements":[],"microphoneUID":"x"}"#))).0
        XCTAssertEqual(decoded.sound, .object(["announcements": .array([])]))
    }

    func testUnknownStreamQualityDropsOnlyThatEntry() throws {
        let json = envelopeJSON().replacingOccurrences(
            of: #""streamQuality":{}"#, with: #""streamQuality":{"a":"low","b":"ultra","c":3,"d":"high"}"#)
        XCTAssertEqual(try TransferPackage.unpack(plaintext(json: json)).0.streamQuality, ["a": .low, "d": .high])
    }

    func testUnknownEnvelopeFieldsAreIgnored() throws {
        let json = envelopeJSON(extra: #","installationId":"ignored","relay":{"uid":"x"},"futureField":[1,2]"#)
        let (envelope, files) = try TransferPackage.unpack(plaintext(json: json))
        XCTAssertEqual(files, [])
        XCTAssertEqual(envelope.secrets.protectApiKey, "TEST-ONLY")
        XCTAssertEqual(envelope.streamQuality, [:])
    }

    func testSchemaVersion2IsUnsupported() throws {
        XCTAssertThrowsError(try TransferPackage.unpack(plaintext(json: envelopeJSON(schemaVersion: 2)))) {
            XCTAssertEqual($0 as? TransferError, .unsupported)
        }
        // Unsupported wins even when the rest of a future envelope has another shape.
        XCTAssertThrowsError(try TransferPackage.unpack(plaintext(json: #"{"schemaVersion":2}"#))) {
            XCTAssertEqual($0 as? TransferError, .unsupported)
        }
    }

    func testSecretsAreHiddenFromDescriptions() throws {
        let envelope = try TransferTestSupport.sampleEnvelope()
        let texts = ["\(envelope.secrets)", String(reflecting: envelope.secrets), "\(envelope)",
                     String(reflecting: envelope), "\(envelope.config)", String(reflecting: envelope.config)]
        for text in texts {
            XCTAssertFalse(text.contains("TEST-ONLY"), text)
        }
    }
}
