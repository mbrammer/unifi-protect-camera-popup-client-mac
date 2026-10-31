import Foundation

/// Puts a sealed blob into the relay's transfer slot: `PUT <base>/v2/transfer/<id>`.
public struct TransferUploader {
    private let baseURL: URL
    private let session: URLSession

    public init(baseURL: URL, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.session = session
    }

    /// 201 → done; 409 `.conflict`, 413 `.tooLarge`, 429 `.rateLimited`, anything else `.http(code)`.
    public func upload(_ blob: Data, id: String) async throws {
        guard TransferCode.isValidId(id) else { throw TransferError.malformed }
        guard blob.count <= TransferCrypto.maxBlobSize else { throw TransferError.tooLarge }

        var request = URLRequest(url: baseURL.appendingPathComponent("v2/transfer").appendingPathComponent(id))
        request.httpMethod = "PUT"
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        request.httpBody = blob
        let (_, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 201: return
        case 409: throw TransferError.conflict
        case 413: throw TransferError.tooLarge
        case 429: throw TransferError.rateLimited
        default: throw TransferError.http(status)
        }
    }
}
