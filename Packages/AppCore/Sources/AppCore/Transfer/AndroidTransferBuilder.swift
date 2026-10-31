import Foundation

/// What the Mac settings contribute to „Auf Android übertragen“ (`SettingsStore.transferSnapshot()`).
public struct AndroidTransferSnapshot: Sendable {
    /// The configuration export file (`exportedConfigurationData()`, with action tokens).
    public var config: Data
    /// Mappings entry id → `StreamQuality` raw value.
    public var streamQuality: [String: String]
    /// nil = no API key on this Mac.
    public var apiKey: String?
    public var pin: String?
    /// Rule id → token.
    public var ruleTokens: [String: String]

    public init(config: Data, streamQuality: [String: String], apiKey: String?, pin: String?, ruleTokens: [String: String]) {
        self.config = config
        self.streamQuality = streamQuality
        self.apiKey = apiKey
        self.pin = pin
        self.ruleTokens = ruleTokens
    }
}

extension AndroidTransferSnapshot: CustomStringConvertible, CustomDebugStringConvertible {
    public var description: String { "AndroidTransferSnapshot(<redacted>)" }
    public var debugDescription: String { description }
}

/// Builds the transfer plaintext (Ruling 2/3) from the Mac settings and sound folder.
public enum AndroidTransferBuilder {
    /// The relay keeps a blob 10 minutes after the upload.
    public static let codeLifetime: TimeInterval = 600

    /// A sound file to pack: `source` in the sound folder, packed as `fileName` (`<UUID>.<ext>`).
    public struct PlannedFile: Equatable, Sendable {
        public var source: URL
        public var fileName: String
        /// Not mp3/m4a/aac/wav: converted to M4A first.
        public var needsConversion: Bool
    }

    public struct SoundPlan: Equatable, Sendable {
        /// Without the seeded Gong, entries without file and the microphone; file names point to `files`.
        public var sound: SoundSettings
        public var files: [PlannedFile]
        /// Entries left out: their `soundId` references become null in the config.
        public var removedSoundIds: Set<UUID>
        /// The part of `removedSoundIds` the user did not mean to leave behind (file missing or not
        /// convertible); the seeded Gong is left out on purpose and not counted.
        public var skippedSoundIds: Set<UUID>
    }

    /// The plaintext for `TransferCrypto.seal` and how many announcements could not go along.
    public struct Package: Sendable {
        public var plaintext: Data
        public var skippedAnnouncements: Int
    }

    // MARK: Gong

    /// The „Gong“ `SoundStore.seedGongIfNeeded` copied from `/System/Library/Sounds/Glass.aiff`
    /// (an Apple system sound, never transferred): name „Gong“, extension `aiff`, the same length
    /// as Glass.aiff. Without Glass.aiff to compare (`systemGongDuration` nil), name and extension decide.
    public static func isSeededGong(_ entry: Announcement, systemGongDuration: TimeInterval?) -> Bool {
        guard entry.name == "Gong", let file = entry.fileName,
              (file as NSString).pathExtension.lowercased() == "aiff" else { return false }
        guard let systemGongDuration else { return true }
        return abs(entry.duration - systemGongDuration) <= 0.05
    }

    // MARK: Sound

    public static func soundPlan(
        _ settings: SoundSettings,
        folder: URL,
        systemGongDuration: TimeInterval?,
        fileExists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) },
        makeFileStem: () -> String = { UUID().uuidString }
    ) -> SoundPlan {
        var kept: [Announcement] = []
        var removed = Set<UUID>()
        var skipped = Set<UUID>()
        var files: [PlannedFile] = []
        var newNames: [String: String] = [:]
        for var entry in settings.announcements {
            if isSeededGong(entry, systemGongDuration: systemGongDuration) {
                removed.insert(entry.id)
                continue
            }
            guard let name = entry.fileName else {
                kept.append(entry) // bundled recording or no audio yet
                continue
            }
            if let newName = newNames[name] {
                entry.fileName = newName
                kept.append(entry)
                continue
            }
            guard let source = resolve(name, in: folder), fileExists(source) else {
                removed.insert(entry.id)
                skipped.insert(entry.id)
                continue
            }
            let ext = source.pathExtension.lowercased()
            let convert = !TransferPackage.fileExtensions.contains(Substring(ext))
            let newName = "\(makeFileStem()).\(convert ? "m4a" : ext)"
            newNames[name] = newName
            files.append(PlannedFile(source: source, fileName: newName, needsConversion: convert))
            entry.fileName = newName
            kept.append(entry)
        }
        var sound = settings
        sound.announcements = kept
        sound.microphoneUID = nil
        return SoundPlan(sound: sound, files: files, removedSoundIds: removed, skippedSoundIds: skipped)
    }

    /// Same rule as `SoundStore.resolve`: only the last path component, inside the folder.
    static func resolve(_ name: String, in folder: URL) -> URL? {
        let component = (name as NSString).lastPathComponent
        guard !component.isEmpty, component != ".", component != ".." else { return nil }
        let base = folder.standardizedFileURL
        let url = base.appendingPathComponent(component).standardizedFileURL
        let prefix = base.path.hasSuffix("/") ? base.path : base.path + "/"
        return url.path.hasPrefix(prefix) && url.path != base.path ? url : nil
    }

    // MARK: Config

    /// The export file without `installationId` (Ruling 2), button and rule `soundId`s of left-out
    /// entries set to null. Everything else, action tokens included, stays as exported.
    public static func config(_ exported: Data, removingSoundIds removed: Set<UUID>) throws -> JSONValue {
        guard case .object(var root) = try JSONValue(jsonData: exported) else { throw TransferError.malformed }
        guard case .object(var settings)? = root["settings"] else { return .object(root) }
        settings["installationId"] = nil
        if case .array(let mappings)? = settings["mappings"] {
            settings["mappings"] = .array(mappings.map { mapping in
                guard case .object(var object) = mapping else { return mapping }
                for key in ["actions", "eventRules"] {
                    if case .array(let items)? = object[key] {
                        object[key] = .array(items.map { nullingSoundId($0, removed) })
                    }
                }
                return .object(object)
            })
        }
        root["settings"] = .object(settings)
        return .object(root)
    }

    private static func nullingSoundId(_ item: JSONValue, _ removed: Set<UUID>) -> JSONValue {
        guard case .object(var object) = item, case .string(let raw)? = object["soundId"],
              let id = UUID(uuidString: raw), removed.contains(id) else { return item }
        object["soundId"] = .null
        return .object(object)
    }

    // MARK: Envelope

    public static func envelope(snapshot: AndroidTransferSnapshot, config: JSONValue, sound: SoundSettings) throws -> TransferEnvelope {
        TransferEnvelope(
            config: config,
            streamQuality: snapshot.streamQuality.compactMapValues(StreamQuality.init(rawValue:)),
            secrets: .init(
                protectApiKey: snapshot.apiKey?.isEmpty == false ? snapshot.apiKey : nil,
                certificatePin: snapshot.pin,
                ruleTokens: snapshot.ruleTokens
            ),
            sound: try TransferEnvelope.sound(from: sound)
        )
    }

    /// The whole plaintext, ready for `TransferCrypto.seal`. Files that are missing or cannot be
    /// converted are left out like the Gong (and counted). `TransferError.tooLarge` when it cannot fit the blob.
    public static func package(
        snapshot: AndroidTransferSnapshot,
        sound settings: SoundSettings,
        soundFolder: URL,
        systemGongDuration: TimeInterval?,
        convert: (URL, URL) async throws -> Void = TransferAudioConversion.toM4A,
        makeFileStem: () -> String = { UUID().uuidString }
    ) async throws -> Package {
        var plan = soundPlan(settings, folder: soundFolder, systemGongDuration: systemGongDuration, makeFileStem: makeFileStem)

        // Copied files keep their size: refuse before reading tens of megabytes.
        let copiedBytes = plan.files.filter { !$0.needsConversion }.reduce(0) { total, file in
            total + ((try? file.source.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        guard copiedBytes <= TransferCrypto.maxPlaintextSize else { throw TransferError.tooLarge }

        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("android-transfer-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }

        var files: [TransferFile] = []
        var failed = Set<String>()
        for file in plan.files {
            try Task.checkCancellation()
            do {
                var url = file.source
                if file.needsConversion {
                    url = temp.appendingPathComponent(file.fileName)
                    try await convert(file.source, url)
                }
                files.append(TransferFile(fileName: file.fileName, data: try Data(contentsOf: url)))
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                failed.insert(file.fileName)
            }
        }
        if !failed.isEmpty {
            for entry in plan.sound.announcements where entry.fileName.map(failed.contains) == true {
                plan.removedSoundIds.insert(entry.id)
                plan.skippedSoundIds.insert(entry.id)
            }
            plan.sound.announcements.removeAll { $0.fileName.map(failed.contains) == true }
        }

        let config = try config(snapshot.config, removingSoundIds: plan.removedSoundIds)
        let plain = try TransferPackage.pack(envelope: try envelope(snapshot: snapshot, config: config, sound: plan.sound), files: files)
        return Package(plaintext: plain, skippedAnnouncements: plan.skippedSoundIds.count)
    }

    // MARK: Sheet

    /// „Gültig noch m:ss“, whole seconds rounded up, never below 0:00.
    public static func remainingText(seconds: TimeInterval) -> String {
        let whole = max(0, Int(seconds.rounded(.up)))
        return String(format: "Gültig noch %d:%02d", whole / 60, whole % 60)
    }

    /// Line under the QR code when announcements stayed behind; nil when none did.
    public static func skippedText(count: Int) -> String? {
        switch count {
        case ..<1: return nil
        case 1: return "1 Ansage wurde nicht übertragen."
        default: return "\(count) Ansagen wurden nicht übertragen."
        }
    }

    /// The code counts as expired from its expiry date on (also between timer ticks).
    public static func isExpired(_ expires: Date, at now: Date) -> Bool {
        expires <= now
    }
}
