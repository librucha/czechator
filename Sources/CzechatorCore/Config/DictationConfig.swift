import Foundation

public enum DictationOutput: String, Sendable, Codable, Equatable, CaseIterable {
    case cursor
    case clipboard
    case both
}

public enum TranscriberKind: String, Sendable, Codable, Equatable, CaseIterable {
    case apple

    public var label: String {
        switch self {
        case .apple: return "Apple (na zařízení)"
        }
    }
}

/// Why the `dictation` section could not be used. Never fatal for the rest of
/// the config: the section falls back to defaults (disabled) and the reason is
/// kept in `Config.dictationIssue`.
public enum DictationConfigError: Error, Sendable, Equatable {
    case unknownTranscriber(String)
    case emptyLocale
    case emptyFiller
    case malformed(path: String)
}

public struct TranscriberConfig: Sendable, Codable, Equatable {
    public var kind: TranscriberKind

    public init(kind: TranscriberKind) { self.kind = kind }

    private enum CodingKeys: String, CodingKey { case kind }

    /// Decodes `kind` as a plain string so an unknown value (a transcriber
    /// from a newer version) becomes a precise error instead of a generic
    /// "data corrupted".
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let raw = try container.decodeIfPresent(String.self, forKey: .kind) else {
            self.init(kind: .apple)
            return
        }
        guard let kind = TranscriberKind(rawValue: raw) else {
            throw DictationConfigError.unknownTranscriber(raw)
        }
        self.init(kind: kind)
    }
}

/// Hold-to-dictate settings. Off by default; see the spec for the rest.
public struct DictationConfig: Sendable, Codable, Equatable {
    public var enabled: Bool
    public var modifier: ModifierKey
    /// Milliseconds the modifier must be held before the microphone opens.
    /// Clamped on every write, like `TriggerConfig`.
    public var holdMs: Int {
        didSet { holdMs = holdMs.clamped(to: Self.allowedHoldMs) }
    }
    public var output: DictationOutput
    public var locale: String
    public var transcriber: TranscriberConfig
    public var fillers: [String]
    public var sound: Bool

    static let allowedHoldMs = 100...2000

    public static let builtIn = DictationConfig(
        enabled: false, modifier: .rightCommand, holdMs: 300, output: .both,
        locale: "cs-CZ", transcriber: TranscriberConfig(kind: .apple),
        fillers: ["ehm", "eh", "hm", "hmm", "eee"], sound: true)

    public init(
        enabled: Bool, modifier: ModifierKey, holdMs: Int, output: DictationOutput,
        locale: String, transcriber: TranscriberConfig, fillers: [String], sound: Bool
    ) {
        self.enabled = enabled
        self.modifier = modifier
        self.holdMs = holdMs.clamped(to: Self.allowedHoldMs)
        self.output = output
        self.locale = locale
        self.transcriber = transcriber
        self.fillers = fillers
        self.sound = sound
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = DictationConfig.builtIn

        let locale =
            try container.decodeIfPresent(String.self, forKey: .locale) ?? defaults.locale
        guard !locale.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw DictationConfigError.emptyLocale
        }
        let fillers =
            try container.decodeIfPresent([String].self, forKey: .fillers) ?? defaults.fillers
        let trimmed = fillers.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard !trimmed.contains(where: \.isEmpty) else {
            throw DictationConfigError.emptyFiller
        }

        self.init(
            enabled: try container.decodeIfPresent(Bool.self, forKey: .enabled)
                ?? defaults.enabled,
            modifier: try container.decodeIfPresent(ModifierKey.self, forKey: .modifier)
                ?? defaults.modifier,
            holdMs: try container.decodeIfPresent(Int.self, forKey: .holdMs) ?? defaults.holdMs,
            output: try container.decodeIfPresent(DictationOutput.self, forKey: .output)
                ?? defaults.output,
            locale: locale,
            transcriber: try container.decodeIfPresent(TranscriberConfig.self, forKey: .transcriber)
                ?? defaults.transcriber,
            fillers: trimmed,
            sound: try container.decodeIfPresent(Bool.self, forKey: .sound) ?? defaults.sound)
    }
}
