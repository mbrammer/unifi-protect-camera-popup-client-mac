import XCTest
@testable import AppCore

/// Answers every request with `StubTransferProtocol.status` and records what was sent.
private final class StubTransferProtocol: URLProtocol {
    struct Seen {
        var method: String?
        var url: URL?
        var contentType: String?
        var body: Data
    }

    nonisolated(unsafe) static var status = 201
    nonisolated(unsafe) static var seen: [Seen] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.seen.append(Seen(
            method: request.httpMethod,
            url: request.url,
            contentType: request.value(forHTTPHeaderField: "Content-Type"),
            body: request.httpBody ?? Self.read(request.httpBodyStream)
        ))
        let response = HTTPURLResponse(url: request.url!, statusCode: Self.status, httpVersion: "HTTP/1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data())
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    private static func read(_ stream: InputStream?) -> Data {
        guard let stream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            data.append(buffer, count: count)
        }
        return data
    }
}

final class TransferUploaderTests: XCTestCase {
    private let id = "00112233445566778899aabbccddeeff"
    private var uploader: TransferUploader!

    override func setUp() {
        super.setUp()
        StubTransferProtocol.status = 201
        StubTransferProtocol.seen = []
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubTransferProtocol.self]
        uploader = TransferUploader(baseURL: URL(string: "http://127.0.0.1:3847")!, session: URLSession(configuration: configuration))
    }

    private func assertUpload(fails expected: TransferError, file: StaticString = #filePath, line: UInt = #line) async {
        do {
            try await uploader.upload(Data("blob".utf8), id: id)
            XCTFail("expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? TransferError, expected, file: file, line: line)
        }
    }

    func testPutsOctetStreamToV2Transfer() async throws {
        let blob = Data("UCPT\u{01}blob".utf8)
        try await uploader.upload(blob, id: id)
        let seen = try XCTUnwrap(StubTransferProtocol.seen.first)
        XCTAssertEqual(StubTransferProtocol.seen.count, 1)
        XCTAssertEqual(seen.method, "PUT")
        XCTAssertEqual(seen.url?.absoluteString, "http://127.0.0.1:3847/v2/transfer/\(id)")
        XCTAssertEqual(seen.contentType, "application/octet-stream")
        XCTAssertEqual(seen.body, blob)
    }

    func testMaps409ToConflict() async {
        StubTransferProtocol.status = 409
        await assertUpload(fails: .conflict)
    }

    func testMaps413ToTooLarge() async {
        StubTransferProtocol.status = 413
        await assertUpload(fails: .tooLarge)
    }

    func testMaps429ToRateLimited() async {
        StubTransferProtocol.status = 429
        await assertUpload(fails: .rateLimited)
    }

    func testMapsOtherStatusToHttp() async {
        StubTransferProtocol.status = 500
        await assertUpload(fails: .http(500))
        StubTransferProtocol.status = 200
        await assertUpload(fails: .http(200))
    }

    func testRejectsInvalidIdWithoutRequest() async {
        do {
            try await uploader.upload(Data("blob".utf8), id: "../admin")
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? TransferError, .malformed)
        }
        XCTAssertTrue(StubTransferProtocol.seen.isEmpty)
    }
}
