import CryptoKit
import XCTest
@testable import AppCore

final class TransferCodeTests: XCTestCase {
    func testRoundTripsQrString() throws {
        let code = TransferCode.generate()
        let qr = code.qrString
        XCTAssertTrue(qr.hasPrefix("ucpt1:\(code.id):"))
        XCTAssertEqual(qr.count, 6 + 32 + 1 + 43)
        let parsed = try XCTUnwrap(TransferCode.parse(qr))
        XCTAssertEqual(parsed, code)
        XCTAssertEqual(parsed.qrString, qr)
    }

    func testRejectsWrongPrefixWrongIdLengthUppercaseHexBadKey() {
        let id = "00112233445566778899aabbccddeeff"
        let key = "AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8" // 0x00…0x1f
        XCTAssertNotNil(TransferCode.parse("ucpt1:\(id):\(key)"), "control case must parse")

        XCTAssertNil(TransferCode.parse("ucpt2:\(id):\(key)"), "wrong prefix")
        XCTAssertNil(TransferCode.parse("ucpt1:\(id.dropLast()):\(key)"), "id too short")
        XCTAssertNil(TransferCode.parse("ucpt1:\(id)0:\(key)"), "id too long")
        XCTAssertNil(TransferCode.parse("ucpt1:\(id.uppercased()):\(key)"), "uppercase hex")
        XCTAssertNil(TransferCode.parse("ucpt1:\(id.dropLast())g:\(key)"), "non-hex id")
        XCTAssertNil(TransferCode.parse("ucpt1:\(id):\(key.dropLast())"), "key too short")
        XCTAssertNil(TransferCode.parse("ucpt1:\(id):\(key)="), "key with padding")
        XCTAssertNil(TransferCode.parse("ucpt1:\(id):\(key.dropLast())+"), "standard base64 character")
        XCTAssertNil(TransferCode.parse("ucpt1:\(id):\(key.dropLast())9"), "non-canonical trailing bits")
        XCTAssertNil(TransferCode.parse("ucpt1:\(id):\(key):x"), "extra part")
        XCTAssertNil(TransferCode.parse(""), "empty")
    }

    func testInitValidatesIdAndKey() {
        let key = SymmetricKey(size: .bits256)
        XCTAssertNotNil(TransferCode(id: "00112233445566778899aabbccddeeff", key: key))
        XCTAssertNil(TransferCode(id: "00112233445566778899AABBCCDDEEFF", key: key), "uppercase")
        XCTAssertNil(TransferCode(id: "00112233445566778899aabbccddeef", key: key), "31 characters")
        XCTAssertNil(TransferCode(id: "00112233445566778899aabbccddeeff", key: SymmetricKey(size: .bits128)), "16-byte key")
    }

    func testGeneratedIdIs32LowerHex() {
        let lowerHex = Set("0123456789abcdef")
        var ids = Set<String>()
        for _ in 0..<20 {
            let code = TransferCode.generate()
            XCTAssertEqual(code.id.count, 32)
            XCTAssertTrue(code.id.allSatisfy(lowerHex.contains), code.id)
            XCTAssertEqual(code.key.bitCount, 256)
            ids.insert(code.id)
        }
        XCTAssertEqual(ids.count, 20)
    }

    func testDescriptionHidesKey() {
        let code = TransferCode.generate()
        XCTAssertFalse("\(code)".contains(code.id))
        XCTAssertFalse(String(reflecting: code).contains(code.id))
    }
}
