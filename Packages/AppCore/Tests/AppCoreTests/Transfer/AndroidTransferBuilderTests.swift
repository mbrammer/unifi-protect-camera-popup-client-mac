import AVFoundation
import XCTest
@testable import AppCore

final class AndroidTransferBuilderTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("android-transfer-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: Fixtures

    private let gongId = UUID(uuidString: "11111111-1111-4111-8111-111111111111")!
    private let mp3Id = UUID(uuidString: "22222222-2222-4222-8222-222222222222")!
    private let cafId = UUID(uuidString: "33333333-3333-4333-8333-333333333333")!
    private let missingId = UUID(uuidString: "44444444-4444-4444-8444-444444444444")!
    private let ruleId = "55555555-5555-4555-8555-555555555555"
    private let entryId = "0B7A3C1E-2D4F-4A6B-8C9D-0E1F2A3B4C5D"

    private func write(_ name: String, _ bytes: String) throws {
        try Data(bytes.utf8).write(to: folder.appendingPathComponent(name))
    }

    /// Export file as `SettingsStore.exportedConfigurationData()` writes it (pretty, sorted).
    private func configData(actionSound: UUID?, ruleSound: UUID?) throws -> Data {
        var action: [String: Any] = [
            "id": "5E6F7A8B-9C0D-4E1F-8A2B-3C4D5E6F7A8B", "title": "Tor", "url": "", "method": "POST",
            "icon": "door", "confirmBeforeRun": false, "bearerToken": "TEST-ONLY-action-token",
        ]
        if let actionSound { action["soundId"] = actionSound.uuidString }
        var rule: [String: Any] = ["id": ruleId, "kind": "ring", "delaySeconds": 0]
        if let ruleSound { rule["soundId"] = ruleSound.uuidString }
        let object: [String: Any] = [
            "schemaVersion": 1,
            "settings": [
                "installationId": "TEST-ONLY-installation",
                "edgeMargin": 16,
                "mappings": [["entryId": entryId, "label": "Haustür", "actions": [action], "eventRules": [rule]]],
            ],
        ]
        return try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
    }

    private func snapshot(apiKey: String? = "TEST-ONLY-api-key", actionSound: UUID? = nil, ruleSound: UUID? = nil) throws -> AndroidTransferSnapshot {
        AndroidTransferSnapshot(
            config: try configData(actionSound: actionSound, ruleSound: ruleSound),
            streamQuality: [entryId: "low", "BAD": "ultra"],
            apiKey: apiKey,
            pin: "TEST-ONLY-pin",
            ruleTokens: [ruleId: "TEST-ONLY-rule-token"]
        )
    }

    private func sound(_ announcements: [Announcement]) -> SoundSettings {
        SoundSettings(announcements: announcements, microphoneUID: "TEST-ONLY-mic", talkVolume: 0.5, announcementVolume: 0.4)
    }

    private var gong: Announcement {
        Announcement(id: gongId, name: "Gong", kind: .file, fileName: "AAAAAAAA-0000-4000-8000-000000000001.aiff", duration: 1.5)
    }

    private var mp3: Announcement {
        Announcement(id: mp3Id, name: "Klingel", kind: .file, fileName: "AAAAAAAA-0000-4000-8000-000000000002.MP3", duration: 2)
    }

    private func counter() -> @Sendable () -> String {
        let box = Counter()
        return { box.next() }
    }

    /// 16-bit big-endian PCM AIFF with a sine tone.
    private func writeTone(to url: URL, seconds: Double) throws {
        let frames = AVAudioFrameCount(44_100 * seconds)
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        buffer.frameLength = frames
        for i in 0..<Int(frames) { buffer.floatChannelData![0][i] = sin(Float(i) * 0.06) * 0.5 }
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsBigEndianKey: true, AVLinearPCMIsFloatKey: false,
        ]
        let file = try AVAudioFile(forWriting: url, settings: settings)
        try file.write(from: buffer)
    }

    // MARK: Gong

    func testSeededGongIsRecognisedByNameExtensionAndDuration() {
        XCTAssertTrue(AndroidTransferBuilder.isSeededGong(gong, systemGongDuration: 1.5))
        XCTAssertTrue(AndroidTransferBuilder.isSeededGong(gong, systemGongDuration: 1.52))
        XCTAssertTrue(AndroidTransferBuilder.isSeededGong(gong, systemGongDuration: nil), "no Glass.aiff to compare: name and extension decide")
        XCTAssertFalse(AndroidTransferBuilder.isSeededGong(gong, systemGongDuration: 3), "other length = the user's own file")
        var renamed = gong
        renamed.name = "Mein Gong"
        XCTAssertFalse(AndroidTransferBuilder.isSeededGong(renamed, systemGongDuration: 1.5))
        var mp3Gong = gong
        mp3Gong.fileName = "AAAAAAAA-0000-4000-8000-000000000001.mp3"
        XCTAssertFalse(AndroidTransferBuilder.isSeededGong(mp3Gong, systemGongDuration: 1.5))
        var speech = gong
        speech.fileName = nil
        XCTAssertFalse(AndroidTransferBuilder.isSeededGong(speech, systemGongDuration: 1.5))
    }

    // MARK: Sound plan

    func testSoundPlanDropsGongAndRenamesFiles() throws {
        try write(gong.fileName!, "gong")
        try write(mp3.fileName!, "mp3!")
        let caf = Announcement(id: cafId, name: "Caf", kind: .speech, text: "Hallo", fileName: "AAAAAAAA-0000-4000-8000-000000000003.caf")
        try write(caf.fileName!, "caf")
        let missing = Announcement(id: missingId, name: "Weg", kind: .file, fileName: "AAAAAAAA-0000-4000-8000-000000000004.mp3")
        let bundled = SoundSettings.bundledPaket

        let plan = AndroidTransferBuilder.soundPlan(
            sound([SoundSettings.bundledBinGleichDa, gong, mp3, caf, missing, bundled]),
            folder: folder, systemGongDuration: 1.5, makeFileStem: counter()
        )

        XCTAssertEqual(plan.sound.announcements.map(\.id), [SoundSettings.bundledBinGleichDa.id, mp3Id, cafId, bundled.id])
        XCTAssertEqual(plan.removedSoundIds, [gongId, missingId])
        XCTAssertEqual(plan.skippedSoundIds, [missingId], "the Gong does not count as skipped")
        XCTAssertEqual(plan.sound.announcement(id: mp3Id)?.fileName, "STEM-1.mp3", "extension lowercased, name new")
        XCTAssertEqual(plan.sound.announcement(id: cafId)?.fileName, "STEM-2.m4a", "converted to m4a")
        XCTAssertNil(plan.sound.announcement(id: bundled.id)?.fileName)
        XCTAssertEqual(plan.files, [
            .init(source: folder.appendingPathComponent(mp3.fileName!), fileName: "STEM-1.mp3", needsConversion: false),
            .init(source: folder.appendingPathComponent(caf.fileName!), fileName: "STEM-2.m4a", needsConversion: true),
        ])
        XCTAssertNil(plan.sound.microphoneUID)
    }

    func testSharedFileIsPackedOnce() throws {
        try write(mp3.fileName!, "mp3!")
        var twin = mp3
        twin.id = cafId
        let plan = AndroidTransferBuilder.soundPlan(sound([mp3, twin]), folder: folder, systemGongDuration: nil, makeFileStem: counter())
        XCTAssertEqual(plan.files.count, 1)
        XCTAssertEqual(plan.sound.announcements.map(\.fileName), ["STEM-1.mp3", "STEM-1.mp3"])
    }

    func testFileNameOutsideFolderIsMissing() throws {
        var escape = mp3
        escape.fileName = ".."
        let plan = AndroidTransferBuilder.soundPlan(sound([escape]), folder: folder, systemGongDuration: nil, makeFileStem: counter())
        XCTAssertEqual(plan.removedSoundIds, [mp3Id])
        XCTAssertTrue(plan.files.isEmpty)
    }

    // MARK: Config

    func testConfigDropsGongReferencesAndInstallationId() throws {
        let data = try configData(actionSound: gongId, ruleSound: mp3Id)
        let config = try AndroidTransferBuilder.config(data, removingSoundIds: [gongId])
        let settings = try XCTUnwrap(config.objectValue?["settings"]?.objectValue)
        XCTAssertNil(settings["installationId"])
        guard case .array(let mappings) = settings["mappings"], let mapping = mappings.first?.objectValue,
              case .array(let actions) = mapping["actions"], case .array(let rules) = mapping["eventRules"] else {
            return XCTFail("mappings missing")
        }
        XCTAssertEqual(actions.first?.objectValue?["soundId"], .null)
        XCTAssertEqual(rules.first?.objectValue?["soundId"], .string(mp3Id.uuidString))
        XCTAssertEqual(actions.first?.objectValue?["bearerToken"], .string("TEST-ONLY-action-token"), "action tokens stay")
        XCTAssertEqual(settings["edgeMargin"], .integer(16))
    }

    func testConfigMatchesSoundIdsCaseInsensitively() throws {
        let data = Data(#"{"schemaVersion":1,"settings":{"mappings":[{"actions":[{"soundId":"\#(gongId.uuidString.lowercased())"}]}]}}"#.utf8)
        let config = try AndroidTransferBuilder.config(data, removingSoundIds: [gongId])
        guard case .array(let mappings) = config.objectValue?["settings"]?.objectValue?["mappings"],
              case .array(let actions) = mappings.first?.objectValue?["actions"] else { return XCTFail("shape") }
        XCTAssertEqual(actions.first?.objectValue?["soundId"], .null)
    }

    func testConfigThatIsNoObjectIsRejected() {
        XCTAssertThrowsError(try AndroidTransferBuilder.config(Data("[1]".utf8), removingSoundIds: []))
    }

    // MARK: Envelope and plaintext

    func testPlaintextRoundTripsWithRenamedFiles() async throws {
        try write(gong.fileName!, "gong")
        try write(mp3.fileName!, "mp3!")
        let package = try await AndroidTransferBuilder.package(
            snapshot: try snapshot(actionSound: gongId, ruleSound: mp3Id),
            sound: sound([gong, mp3]), soundFolder: folder, systemGongDuration: 1.5,
            convert: { _, _ in XCTFail("nothing to convert") }, makeFileStem: counter()
        )
        XCTAssertEqual(package.skippedAnnouncements, 0, "the Gong is left out on purpose")
        let (envelope, files) = try TransferPackage.unpack(package.plaintext)

        XCTAssertEqual(files, [TransferFile(fileName: "STEM-1.mp3", data: Data("mp3!".utf8))])
        XCTAssertEqual(envelope.streamQuality, [entryId: .low], "unknown quality dropped")
        XCTAssertEqual(envelope.secrets.protectApiKey, "TEST-ONLY-api-key")
        XCTAssertEqual(envelope.secrets.certificatePin, "TEST-ONLY-pin")
        XCTAssertEqual(envelope.secrets.ruleTokens, [ruleId: "TEST-ONLY-rule-token"])
        let soundObject = try XCTUnwrap(envelope.sound.objectValue)
        XCTAssertNil(soundObject["microphoneUID"])
        let decodedSound = try JSONDecoder().decode(SoundSettings.self, from: envelope.sound.jsonData())
        XCTAssertEqual(decodedSound.announcements.map(\.fileName), ["STEM-1.mp3"])
        XCTAssertEqual(decodedSound.talkVolume, 0.5)
    }

    func testMissingApiKeyIsLeftOutOfSecrets() async throws {
        let package = try await AndroidTransferBuilder.package(
            snapshot: try snapshot(apiKey: nil), sound: sound([]), soundFolder: folder, systemGongDuration: nil,
            convert: { _, _ in }, makeFileStem: counter()
        )
        let plain = package.plaintext
        let json = try XCTUnwrap(String(data: plain.dropFirst(4), encoding: .utf8))
        XCTAssertFalse(json.contains("protectApiKey"))
        XCTAssertNil(try TransferPackage.unpack(plain).0.secrets.protectApiKey)
    }

    func testOtherFormatsGoThroughConverter() async throws {
        let caf = Announcement(id: cafId, name: "Caf", kind: .file, fileName: "AAAAAAAA-0000-4000-8000-000000000003.caf")
        try write(caf.fileName!, "caf")
        let package = try await AndroidTransferBuilder.package(
            snapshot: try snapshot(), sound: sound([caf]), soundFolder: folder, systemGongDuration: nil,
            convert: { source, target in
                XCTAssertEqual(source.lastPathComponent, caf.fileName)
                XCTAssertEqual(target.pathExtension, "m4a")
                try Data("m4a!".utf8).write(to: target)
            },
            makeFileStem: counter()
        )
        XCTAssertEqual(package.skippedAnnouncements, 0)
        XCTAssertEqual(try TransferPackage.unpack(package.plaintext).1, [TransferFile(fileName: "STEM-1.m4a", data: Data("m4a!".utf8))])
    }

    func testFailedConversionDropsTheEntryAndItsReferences() async throws {
        let caf = Announcement(id: cafId, name: "Caf", kind: .file, fileName: "AAAAAAAA-0000-4000-8000-000000000003.caf")
        try write(caf.fileName!, "caf")
        let package = try await AndroidTransferBuilder.package(
            snapshot: try snapshot(actionSound: cafId), sound: sound([caf]), soundFolder: folder, systemGongDuration: nil,
            convert: { _, _ in throw CocoaError(.fileReadCorruptFile) }, makeFileStem: counter()
        )
        XCTAssertEqual(package.skippedAnnouncements, 1)
        let (envelope, files) = try TransferPackage.unpack(package.plaintext)
        XCTAssertTrue(files.isEmpty)
        XCTAssertEqual(try JSONDecoder().decode(SoundSettings.self, from: envelope.sound.jsonData()).announcements, [])
        XCTAssertFalse(String(decoding: try envelope.config.jsonData(), as: UTF8.self).contains(cafId.uuidString))
    }

    func testOversizedFilesAreTooLargeBeforeReading() async throws {
        let big = folder.appendingPathComponent(mp3.fileName!)
        FileManager.default.createFile(atPath: big.path, contents: nil)
        let handle = try FileHandle(forWritingTo: big)
        try handle.truncate(atOffset: UInt64(TransferCrypto.maxBlobSize))
        try handle.close()
        do {
            _ = try await AndroidTransferBuilder.package(
                snapshot: try snapshot(), sound: sound([mp3]), soundFolder: folder, systemGongDuration: nil,
                convert: { _, _ in }, makeFileStem: counter()
            )
            XCTFail("expected tooLarge")
        } catch {
            XCTAssertEqual(error as? TransferError, .tooLarge)
        }
    }

    func testRealUUIDStemsSatisfyThePattern() {
        XCTAssertTrue(TransferPackage.isValidFileName("\(UUID().uuidString).m4a"))
    }

    // MARK: Conversion

    func testConvertsAiffToM4A() async throws {
        let source = folder.appendingPathComponent("tone.aiff")
        try writeTone(to: source, seconds: 0.5)
        let target = folder.appendingPathComponent("tone.m4a")
        try await TransferAudioConversion.toM4A(source: source, target: target)
        XCTAssertEqual(try AnnouncementAudio.duration(of: target), 0.5, accuracy: 0.1)
    }

    func testCancelledConversionThrowsCancellation() async throws {
        let source = folder.appendingPathComponent("tone.aiff")
        try writeTone(to: source, seconds: 5)
        let target = folder.appendingPathComponent("tone.m4a")
        let task = Task { try await TransferAudioConversion.toM4A(source: source, target: target) }
        task.cancel()
        do {
            try await task.value
            XCTFail("expected CancellationError")
        } catch {
            XCTAssertTrue(error is CancellationError, "got \(type(of: error))")
        }
    }

    func testCancellingDuringExportStopsIt() async throws {
        let source = folder.appendingPathComponent("long.aiff")
        try writeTone(to: source, seconds: 240)
        let clock = ContinuousClock()
        // Reference: the whole export, uncancelled.
        let full = try await clock.measure {
            try await TransferAudioConversion.toM4A(source: source, target: folder.appendingPathComponent("full.m4a"))
        }
        let target = folder.appendingPathComponent("long.m4a")
        let start = clock.now
        let task = Task { try await TransferAudioConversion.toM4A(source: source, target: target) }
        try await Task.sleep(nanoseconds: 30_000_000)
        task.cancel()
        do {
            try await task.value
            XCTFail("expected CancellationError")
        } catch {
            XCTAssertTrue(error is CancellationError, "got \(type(of: error))")
        }
        XCTAssertLessThan(clock.now - start, full / 2, "the export stopped instead of running to the end")
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
    }

    // MARK: Countdown

    func testSkippedText() {
        XCTAssertNil(AndroidTransferBuilder.skippedText(count: 0))
        XCTAssertEqual(AndroidTransferBuilder.skippedText(count: 1), "1 Ansage wurde nicht übertragen.")
        XCTAssertEqual(AndroidTransferBuilder.skippedText(count: 3), "3 Ansagen wurden nicht übertragen.")
    }

    func testExpiredFromExpiryDateOn() {
        let expires = Date(timeIntervalSinceReferenceDate: 1000)
        XCTAssertFalse(AndroidTransferBuilder.isExpired(expires, at: expires.addingTimeInterval(-0.5)))
        XCTAssertTrue(AndroidTransferBuilder.isExpired(expires, at: expires))
        XCTAssertTrue(AndroidTransferBuilder.isExpired(expires, at: expires.addingTimeInterval(30)))
    }

    func testRemainingText() {
        XCTAssertEqual(AndroidTransferBuilder.remainingText(seconds: 600), "Gültig noch 10:00")
        XCTAssertEqual(AndroidTransferBuilder.remainingText(seconds: 59.2), "Gültig noch 1:00")
        XCTAssertEqual(AndroidTransferBuilder.remainingText(seconds: 9), "Gültig noch 0:09")
        XCTAssertEqual(AndroidTransferBuilder.remainingText(seconds: -3), "Gültig noch 0:00")
    }
}

private final class Counter: @unchecked Sendable {
    private var value = 0
    private let lock = NSLock()
    func next() -> String {
        lock.lock()
        defer { lock.unlock() }
        value += 1
        return "STEM-\(value)"
    }
}
