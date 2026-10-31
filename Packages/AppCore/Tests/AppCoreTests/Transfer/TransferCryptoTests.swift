import CryptoKit
import XCTest
@testable import AppCore

final class TransferCryptoTests: XCTestCase {
    private let header = Data("UCPT".utf8) + Data([0x01])

    func testSealOpenRoundTrip() throws {
        let code = TransferCode.generate()
        let plain = Data((0..<1000).map { UInt8(truncatingIfNeeded: $0 * 7) })
        let blob = try TransferCrypto.seal(plain, code: code)
        XCTAssertEqual(blob.prefix(5), header)
        XCTAssertEqual(blob.count, 5 + 12 + plain.count + 16)
        XCTAssertEqual(try TransferCrypto.open(blob, code: code), plain)
        // A fresh random nonce per seal.
        XCTAssertNotEqual(try TransferCrypto.seal(plain, code: code), blob)
    }

    func testTamperedCiphertextFailsAuthentication() throws {
        let code = TransferCode.generate()
        let blob = try TransferCrypto.seal(Data("Konfiguration".utf8), code: code)
        for index in [5, 5 + 12, blob.count - 1] { // nonce, ciphertext, tag
            var tampered = blob
            tampered[index] ^= 0x01
            XCTAssertThrowsError(try TransferCrypto.open(tampered, code: code)) {
                XCTAssertEqual($0 as? TransferError, .authentication)
            }
        }
        XCTAssertThrowsError(try TransferCrypto.open(blob.prefix(5 + 12 + 15), code: code)) {
            XCTAssertEqual($0 as? TransferError, .authentication)
        }
    }

    func testOtherIdAsAadFails() throws {
        let code = TransferCode.generate()
        let blob = try TransferCrypto.seal(Data("x".utf8), code: code)
        let otherId = try XCTUnwrap(TransferCode(id: TransferCode.generate().id, key: code.key))
        XCTAssertThrowsError(try TransferCrypto.open(blob, code: otherId)) {
            XCTAssertEqual($0 as? TransferError, .authentication)
        }
        let otherKey = try XCTUnwrap(TransferCode(id: code.id, key: SymmetricKey(size: .bits256)))
        XCTAssertThrowsError(try TransferCrypto.open(blob, code: otherKey)) {
            XCTAssertEqual($0 as? TransferError, .authentication)
        }
    }

    func testBadMagicIsRejected() throws {
        let code = TransferCode.generate()
        let blob = try TransferCrypto.seal(Data("x".utf8), code: code)
        var wrongMagic = blob
        wrongMagic[3] = UInt8(ascii: "X")
        XCTAssertThrowsError(try TransferCrypto.open(wrongMagic, code: code)) {
            XCTAssertEqual($0 as? TransferError, .badMagic)
        }
        XCTAssertThrowsError(try TransferCrypto.open(Data("UCP".utf8), code: code)) {
            XCTAssertEqual($0 as? TransferError, .badMagic)
        }
        var otherVersion = blob
        otherVersion[4] = 0x02
        XCTAssertThrowsError(try TransferCrypto.open(otherVersion, code: code)) {
            XCTAssertEqual($0 as? TransferError, .unsupported)
        }
    }

    func testRejectsBlobOver52428800() throws {
        XCTAssertEqual(TransferCrypto.maxBlobSize, 52_428_800)
        let code = TransferCode.generate()
        XCTAssertThrowsError(try TransferCrypto.open(header + Data(count: 52_428_800 - 4), code: code)) {
            XCTAssertEqual($0 as? TransferError, .tooLarge)
        }
        let largest = Data(count: 52_428_800 - 5 - 12 - 16)
        XCTAssertEqual(try TransferCrypto.seal(largest, code: code).count, 52_428_800)
        XCTAssertThrowsError(try TransferCrypto.seal(largest + Data([0]), code: code)) {
            XCTAssertEqual($0 as? TransferError, .tooLarge)
        }
    }

    // MARK: - Known vector (shared with the Android tests)

    /// `Fixtures/transfer-vector-1.json`. Compared on every run; written only when missing and
    /// `TRANSFER_REGENERATE_VECTOR=1` is set.
    private struct Vector: Codable {
        var description: String
        var id: String
        var key: String
        var nonce: String
        var qrString: String
        var envelope: TransferEnvelope
        var fileName: String
        var fileNamePattern: String
        var fileHex: String
        var blobHex: String
    }

    private static let vectorId = "00112233445566778899aabbccddeeff"
    private static let vectorKey = TransferTestSupport.hex(Data(UInt8(0x00)...UInt8(0x1f)))
    private static let vectorNonce = TransferTestSupport.hex(Data(UInt8(0xa0)...UInt8(0xab)))
    private static let vectorFileName = "9A8B7C6D-5E4F-4A3B-8C2D-1E0F9A8B7C6D.mp3"

    private func makeBlob(envelope: TransferEnvelope, fileName: String, file: Data, code: TransferCode, nonce: Data) throws -> Data {
        let plain = try TransferPackage.pack(envelope: envelope, files: [TransferFile(fileName: fileName, data: file)])
        return try TransferCrypto.seal(plain, code: code, nonce: AES.GCM.Nonce(data: nonce))
    }

    func testKnownVector() throws {
        let url = TransferTestSupport.fixtureURL("transfer-vector-1.json")
        let code = try XCTUnwrap(TransferCode(
            id: Self.vectorId,
            key: SymmetricKey(data: try XCTUnwrap(TransferTestSupport.data(hex: Self.vectorKey)))
        ))
        let nonce = try XCTUnwrap(TransferTestSupport.data(hex: Self.vectorNonce))
        let file = Data("hallo".utf8)

        if !FileManager.default.fileExists(atPath: url.path) {
            guard ProcessInfo.processInfo.environment["TRANSFER_REGENERATE_VECTOR"] == "1" else {
                return XCTFail("\(url.lastPathComponent) missing; run with TRANSFER_REGENERATE_VECTOR=1 to write it")
            }
            var envelope = try TransferTestSupport.sampleEnvelope()
            envelope.files = [.init(fileName: Self.vectorFileName, size: file.count,
                                    sha256: TransferTestSupport.hex(Data(SHA256.hash(data: file))))]
            let blob = try makeBlob(envelope: envelope, fileName: Self.vectorFileName, file: file, code: code, nonce: nonce)
            let vector = Vector(
                description: "UniFi Camera Popup transfer format v1 (ucpt1). key/nonce/fileHex/blobHex are hex. "
                    + "blob = 'UCPT' 0x01 + nonce(12) + AES-256-GCM ciphertext + tag(16), AAD = UTF-8 of 'ucpt1:<id>'. "
                    + "plaintext = u32 BE JSON length + envelope JSON + file bytes in files[] order. "
                    + "All secrets are test values.",
                id: Self.vectorId,
                key: Self.vectorKey,
                nonce: Self.vectorNonce,
                qrString: code.qrString,
                envelope: envelope,
                fileName: Self.vectorFileName,
                fileNamePattern: TransferPackage.fileNamePattern,
                fileHex: TransferTestSupport.hex(file),
                blobHex: TransferTestSupport.hex(blob)
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try (encoder.encode(vector) + Data("\n".utf8)).write(to: url)
        }

        let vector = try JSONDecoder().decode(Vector.self, from: Data(contentsOf: url))
        XCTAssertEqual(vector.id, Self.vectorId)
        XCTAssertEqual(vector.key, Self.vectorKey)
        XCTAssertEqual(vector.nonce, Self.vectorNonce)
        XCTAssertEqual(vector.fileHex, TransferTestSupport.hex(file))
        XCTAssertEqual(vector.fileNamePattern, TransferPackage.fileNamePattern)
        XCTAssertEqual(TransferCode.parse(vector.qrString), code)

        let blob = try makeBlob(envelope: vector.envelope, fileName: vector.fileName, file: file, code: code, nonce: nonce)
        XCTAssertEqual(TransferTestSupport.hex(blob), vector.blobHex)

        let opened = try TransferCrypto.open(try XCTUnwrap(TransferTestSupport.data(hex: vector.blobHex)), code: code)
        let (envelope, files) = try TransferPackage.unpack(opened)
        XCTAssertEqual(envelope, vector.envelope)
        XCTAssertEqual(files, [TransferFile(fileName: vector.fileName, data: file)])
    }
}
