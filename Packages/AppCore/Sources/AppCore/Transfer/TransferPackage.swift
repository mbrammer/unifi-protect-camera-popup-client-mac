import CryptoKit
import Foundation

/// A sound file travelling with the transfer (`<UUID>.<ext>` from the Mac sound folder).
public struct TransferFile: Equatable, Sendable {
    public var fileName: String
    public var data: Data

    public init(fileName: String, data: Data) {
        self.fileName = fileName
        self.data = data
    }
}

/// Plaintext v1: `u32 BE` JSON length + envelope JSON (UTF-8) + the bytes of all `files[i]` in
/// list order, without gaps.
public enum TransferPackage {
    /// Allowed file names, matched against the whole name (Android mirrors it). Duplicates are
    /// rejected as well (`TransferError.invalidFileName`).
    public static let fileNamePattern = "^[A-Za-z0-9-]{1,64}\\.(mp3|m4a|aac|wav)$"
    static let fileExtensions: Set<Substring> = ["mp3", "m4a", "aac", "wav"]

    /// `envelope.files` is replaced by name, size and SHA-256 of `files`.
    public static func pack(envelope: TransferEnvelope, files: [TransferFile]) throws -> Data {
        guard hasValidUniqueNames(files.map(\.fileName)) else { throw TransferError.invalidFileName }
        var envelope = envelope
        envelope.files = files.map { file in
            .init(fileName: file.fileName, size: file.data.count, sha256: Data(SHA256.hash(data: file.data)).transferHex)
        }
        let json = try jsonEncoder().encode(envelope)
        let total = 4 + json.count + files.reduce(0) { $0 + $1.data.count }
        guard total <= TransferCrypto.maxPlaintextSize else { throw TransferError.tooLarge }

        var plain = Data(capacity: total)
        let length = UInt32(json.count)
        plain.append(contentsOf: [UInt8(length >> 24), UInt8(length >> 16 & 0xff), UInt8(length >> 8 & 0xff), UInt8(length & 0xff)])
        plain.append(json)
        for file in files { plain.append(file.data) }
        return plain
    }

    public static func unpack(_ plain: Data) throws -> (TransferEnvelope, [TransferFile]) {
        let plain = Data(plain) // zero-based indices even for slices
        guard plain.count >= 4 else { throw TransferError.malformed }
        let length = plain.prefix(4).reduce(0) { $0 << 8 | Int($1) }
        guard length <= plain.count - 4 else { throw TransferError.malformed }

        let envelope: TransferEnvelope
        do {
            envelope = try JSONDecoder().decode(TransferEnvelope.self, from: plain.subdata(in: 4..<(4 + length)))
        } catch let error as TransferError {
            throw error
        } catch {
            throw TransferError.malformed
        }

        guard hasValidUniqueNames(envelope.files.map(\.fileName)) else { throw TransferError.invalidFileName }
        var offset = 4 + length
        var files: [TransferFile] = []
        for entry in envelope.files {
            guard entry.size >= 0, entry.size <= plain.count - offset else { throw TransferError.malformed }
            let data = plain.subdata(in: offset..<(offset + entry.size))
            guard Data(SHA256.hash(data: data)).transferHex == entry.sha256.lowercased() else {
                throw TransferError.checksumMismatch
            }
            files.append(TransferFile(fileName: entry.fileName, data: data))
            offset += entry.size
        }
        guard offset == plain.count else { throw TransferError.malformed }
        return (envelope, files)
    }

    /// Deterministic output (sorted keys), so the same input always gives the same bytes.
    static func jsonEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    /// `fileNamePattern` (written out, so `$` cannot match before a trailing newline).
    static func isValidFileName(_ name: String) -> Bool {
        guard let dot = name.lastIndex(of: ".") else { return false }
        let stem = name[..<dot]
        return (1...64).contains(stem.unicodeScalars.count)
            && stem.unicodeScalars.allSatisfy { ("A"..."Z").contains($0) || ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "-" }
            && fileExtensions.contains(name[name.index(after: dot)...])
    }

    static func hasValidUniqueNames(_ names: [String]) -> Bool {
        names.allSatisfy(isValidFileName) && Set(names).count == names.count
    }
}
