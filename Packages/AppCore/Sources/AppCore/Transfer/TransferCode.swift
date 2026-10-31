import CryptoKit
import Foundation

/// Content of the „Auf Android übertragen“ QR code, `ucpt1:<id>:<key>`: the relay slot (`id`,
/// 32 lowercase hex) and the AES-256 key (base64url without padding, 43 characters).
/// The relay address is not part of the code; each app uses its own relay.
public struct TransferCode: Sendable {
    public static let prefix = "ucpt1"

    public let id: String
    public let key: SymmetricKey

    /// nil unless `id` is 32 lowercase hex and `key` 256 bits.
    public init?(id: String, key: SymmetricKey) {
        guard Self.isValidId(id), key.bitCount == 256 else { return nil }
        self.init(unchecked: id, key: key)
    }

    private init(unchecked id: String, key: SymmetricKey) {
        self.id = id
        self.key = key
    }

    public var qrString: String {
        "\(Self.prefix):\(id):\(Self.base64URL(key.withUnsafeBytes { Data($0) }))"
    }

    /// AAD of the blob: binds the ciphertext to this id.
    var associatedData: Data { Data("\(Self.prefix):\(id)".utf8) }

    public static func generate() -> TransferCode {
        let idBytes = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
        return TransferCode(unchecked: idBytes.transferHex, key: SymmetricKey(size: .bits256))
    }

    public static func parse(_ s: String) -> TransferCode? {
        let parts = s.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0] == prefix, isValidId(String(parts[1])) else { return nil }
        let keyText = String(parts[2])
        guard keyText.utf8.count == 43,
              keyText.utf8.allSatisfy(isBase64URLCharacter),
              let key = Data(base64Encoded: keyText.replacingOccurrences(of: "-", with: "+")
                .replacingOccurrences(of: "_", with: "/") + "="),
              key.count == 32,
              base64URL(key) == keyText // canonical: no stray trailing bits
        else { return nil }
        return TransferCode(unchecked: String(parts[1]), key: SymmetricKey(data: key))
    }

    /// 32 lowercase hex characters.
    static func isValidId(_ id: String) -> Bool {
        id.utf8.count == 32 && id.utf8.allSatisfy { (0x30...0x39).contains($0) || (0x61...0x66).contains($0) }
    }

    private static func isBase64URLCharacter(_ c: UInt8) -> Bool {
        (0x41...0x5a).contains(c) || (0x61...0x7a).contains(c) || (0x30...0x39).contains(c) || c == 0x2d || c == 0x5f
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

extension TransferCode: Equatable {
    public static func == (lhs: TransferCode, rhs: TransferCode) -> Bool {
        lhs.id == rhs.id && lhs.key == rhs.key
    }
}

/// Id and key are secrets: never in logs or test failure messages.
extension TransferCode: CustomStringConvertible, CustomDebugStringConvertible {
    public var description: String { "TransferCode(<redacted>)" }
    public var debugDescription: String { description }
}

extension Data {
    /// Lowercase hex.
    var transferHex: String { map { String(format: "%02x", $0) }.joined() }
}
