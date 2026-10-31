import AppCore
import Foundation

// transfer-blob --fixture <envelope.json> [--file <path>…]
// Test tool only: seals the envelope (plus files) with a fresh code and writes the blob to a temp
// directory. stdout: exactly two lines, the blob path and the QR string.

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("transfer-blob: \(message)\n".utf8))
    exit(1)
}

let usage = "usage: transfer-blob --fixture <envelope.json> [--file <path>…]"
var fixturePath: String?
var filePaths: [String] = []
var arguments = CommandLine.arguments.dropFirst().makeIterator()
while let argument = arguments.next() {
    switch argument {
    case "--fixture":
        guard let value = arguments.next() else { fail(usage) }
        fixturePath = value
    case "--file":
        guard let value = arguments.next() else { fail(usage) }
        filePaths.append(value)
    default:
        fail(usage)
    }
}
guard let fixturePath else { fail(usage) }

let envelope: TransferEnvelope
do {
    envelope = try JSONDecoder().decode(TransferEnvelope.self, from: Data(contentsOf: URL(fileURLWithPath: fixturePath)))
} catch {
    fail("cannot read envelope fixture: \(error)")
}

var files: [TransferFile] = []
for path in filePaths {
    let url = URL(fileURLWithPath: path)
    guard let data = try? Data(contentsOf: url) else { fail("cannot read file \(path)") }
    files.append(TransferFile(fileName: url.lastPathComponent, data: data))
}

do {
    let code = TransferCode.generate()
    let blob = try TransferCrypto.seal(TransferPackage.pack(envelope: envelope, files: files), code: code)
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("transfer-blob-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let blobURL = directory.appendingPathComponent("blob.bin")
    try blob.write(to: blobURL)
    print(blobURL.path)
    print(code.qrString)
} catch {
    fail("\(error)")
}
