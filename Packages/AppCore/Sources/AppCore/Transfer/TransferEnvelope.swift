import Foundation

/// JSON part of a transfer to Android (format v1). `installationId`, relay data and WireGuard are
/// never part of it. Unknown fields are ignored; `schemaVersion ≠ 1` is `TransferError.unsupported`.
public struct TransferEnvelope: Codable, Equatable, Sendable {
    public static let schemaVersion = 1

    public struct Secrets: Codable, Equatable, Sendable {
        /// nil when the Mac has no API key (the key is left out; Android then asks for one).
        public var protectApiKey: String?
        /// nil when the Mac has not pinned the console certificate yet.
        public var certificatePin: String?
        /// Rule id (UUID string) → token.
        public var ruleTokens: [String: String]

        public init(protectApiKey: String?, certificatePin: String?, ruleTokens: [String: String] = [:]) {
            self.protectApiKey = protectApiKey
            self.certificatePin = certificatePin
            self.ruleTokens = ruleTokens
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            protectApiKey = try c.decodeIfPresent(String.self, forKey: .protectApiKey)
            certificatePin = try c.decodeIfPresent(String.self, forKey: .certificatePin)
            ruleTokens = try c.decodeIfPresent([String: String].self, forKey: .ruleTokens) ?? [:]
        }
    }

    public struct FileEntry: Codable, Equatable, Sendable {
        public var fileName: String
        public var size: Int
        /// Lowercase hex.
        public var sha256: String

        public init(fileName: String, size: Int, sha256: String) {
            self.fileName = fileName
            self.size = size
            self.sha256 = sha256
        }
    }

    /// Exactly the Mac export file `{schemaVersion, settings}` including action tokens, unchanged.
    public var config: JSONValue
    /// Mappings entry id (UUID string) → stream quality.
    public var streamQuality: [String: StreamQuality]
    public var secrets: Secrets
    /// Mac `SoundSettings` JSON without `microphoneUID` (removed whenever it is set or decoded).
    /// The legacy `cameraVolume` (= `talkVolume`) stays; Android ignores it.
    public var sound: JSONValue {
        didSet { sound = Self.withoutMicrophone(sound) }
    }
    /// Filled by `TransferPackage.pack` from the files it packs.
    public var files: [FileEntry]

    public init(
        config: JSONValue,
        streamQuality: [String: StreamQuality],
        secrets: Secrets,
        sound: JSONValue,
        files: [FileEntry] = []
    ) {
        self.config = config
        self.streamQuality = streamQuality
        self.secrets = secrets
        self.sound = Self.withoutMicrophone(sound)
        self.files = files
    }

    /// `sound` as the Mac encodes its settings, minus the Mac-only microphone.
    public static func sound(from settings: SoundSettings) throws -> JSONValue {
        withoutMicrophone(try JSONValue(jsonData: JSONEncoder().encode(settings)))
    }

    private static func withoutMicrophone(_ sound: JSONValue) -> JSONValue {
        guard var object = sound.objectValue, object["microphoneUID"] != nil else { return sound }
        object["microphoneUID"] = nil
        return .object(object)
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, config, streamQuality, secrets, sound, files
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // First, so a future envelope of another shape still reads as „newer format“.
        guard try c.decode(Int.self, forKey: .schemaVersion) == Self.schemaVersion else {
            throw TransferError.unsupported
        }
        config = try c.decode(JSONValue.self, forKey: .config)
        sound = Self.withoutMicrophone(try c.decode(JSONValue.self, forKey: .sound))
        guard config.objectValue != nil, sound.objectValue != nil else {
            throw DecodingError.dataCorruptedError(forKey: .config, in: c, debugDescription: "config and sound must be objects")
        }
        // Per entry: an unknown quality (newer Mac) drops only that entry.
        let qualities = try c.decodeIfPresent([String: JSONValue].self, forKey: .streamQuality) ?? [:]
        streamQuality = qualities.compactMapValues {
            if case .string(let raw) = $0 { return StreamQuality(rawValue: raw) }
            return nil
        }
        secrets = try c.decode(Secrets.self, forKey: .secrets)
        files = try c.decodeIfPresent([FileEntry].self, forKey: .files) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(Self.schemaVersion, forKey: .schemaVersion)
        try c.encode(config, forKey: .config)
        try c.encode(streamQuality, forKey: .streamQuality)
        try c.encode(secrets, forKey: .secrets)
        try c.encode(sound, forKey: .sound)
        try c.encode(files, forKey: .files)
    }
}

/// Secrets (API key, pin, rule and action tokens inside `config`) never show up in logs or test
/// failure messages.
extension TransferEnvelope: CustomStringConvertible, CustomDebugStringConvertible {
    public var description: String { "TransferEnvelope(<redacted>, \(files.count) files)" }
    public var debugDescription: String { description }
}

extension TransferEnvelope.Secrets: CustomStringConvertible, CustomDebugStringConvertible {
    public var description: String { "Secrets(<redacted>)" }
    public var debugDescription: String { description }
}

/// `config` carries action tokens: never print JSON values.
extension JSONValue: CustomStringConvertible, CustomDebugStringConvertible {
    public var description: String { "JSONValue(<redacted>)" }
    public var debugDescription: String { description }
}

/// Any JSON value, kept losslessly: integers stay integers (`Int64`), other numbers `Double`
/// (shortest round-trip form), `true`/`false` stay booleans.
public indirect enum JSONValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case integer(Int64)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(jsonData: Data) throws {
        self = try JSONDecoder().decode(JSONValue.self, from: jsonData)
    }

    /// Compact JSON, keys sorted.
    public func jsonData() throws -> Data {
        try TransferPackage.jsonEncoder().encode(self)
    }

    public var objectValue: [String: JSONValue]? {
        if case .object(let object) = self { return object }
        return nil
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() {
            self = .null
        } else if let value = try? c.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? c.decode(Int64.self) {
            self = .integer(value)
        } else if let value = try? c.decode(Double.self) {
            self = .double(value)
        } else if let value = try? c.decode(String.self) {
            self = .string(value)
        } else if let value = try? c.decode([JSONValue].self) {
            self = .array(value)
        } else if let value = try? c.decode([String: JSONValue].self) {
            self = .object(value)
        } else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Not a JSON value")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let value): try c.encode(value)
        case .integer(let value): try c.encode(value)
        case .double(let value): try c.encode(value)
        case .string(let value): try c.encode(value)
        case .array(let value): try c.encode(value)
        case .object(let value): try c.encode(value)
        }
    }
}
