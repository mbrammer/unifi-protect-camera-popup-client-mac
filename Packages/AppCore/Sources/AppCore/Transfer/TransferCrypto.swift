import CryptoKit
import Foundation

public enum TransferError: Error, Equatable, Sendable {
    /// Not a transfer blob (no `UCPT` header).
    case badMagic
    /// Newer format (blob version byte or envelope `schemaVersion`).
    case unsupported
    /// Wrong key or id, or the blob was altered.
    case authentication
    /// Over `TransferCrypto.maxBlobSize`, or the relay refused the size (413).
    case tooLarge
    /// Plaintext layout broken: JSON length, JSON, file sizes.
    case malformed
    case checksumMismatch
    /// A file name outside `TransferPackage.fileNamePattern`, or the same name twice.
    case invalidFileName
    /// The relay already holds a blob under this id (409).
    case conflict
    /// The relay is rate limiting (429).
    case rateLimited
    case http(Int)
}

/// Blob v1: ASCII `UCPT` + `0x01` + nonce (12) + ciphertext + tag (16), AES-256-GCM,
/// AAD = UTF-8 of `ucpt1:<id>`.
public enum TransferCrypto {
    /// Same limit as the relay.
    public static let maxBlobSize = 52_428_800

    static let magic = Data("UCPT".utf8)
    static let version: UInt8 = 0x01
    static let overhead = 5 + 12 + 16

    public static var maxPlaintextSize: Int { maxBlobSize - overhead }

    /// `nonce`: nur für Tests – ein Nonce darf nie wiederverwendet werden. Default: a fresh random nonce.
    public static func seal(_ plain: Data, code: TransferCode, nonce: AES.GCM.Nonce? = nil) throws -> Data {
        guard plain.count <= maxPlaintextSize else { throw TransferError.tooLarge }
        let box = try AES.GCM.seal(plain, using: code.key, nonce: nonce, authenticating: code.associatedData)
        // `combined` is nil only for nonces other than 12 bytes, which `AES.GCM.Nonce` never has here.
        guard let combined = box.combined else { throw TransferError.malformed }
        var blob = magic
        blob.append(version)
        blob.append(combined)
        return blob
    }

    public static func open(_ blob: Data, code: TransferCode) throws -> Data {
        guard blob.count <= maxBlobSize else { throw TransferError.tooLarge }
        let bytes = Data(blob) // zero-based indices even for slices
        guard bytes.count >= 5, bytes.prefix(4) == magic else { throw TransferError.badMagic }
        guard bytes[4] == version else { throw TransferError.unsupported }
        guard bytes.count >= overhead else { throw TransferError.authentication }
        do {
            let box = try AES.GCM.SealedBox(combined: bytes.dropFirst(5))
            return try AES.GCM.open(box, using: code.key, authenticating: code.associatedData)
        } catch {
            throw TransferError.authentication
        }
    }
}
