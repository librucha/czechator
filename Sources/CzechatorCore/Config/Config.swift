import Foundation

public enum ProfileKind: String, Sendable, Codable, Equatable, CaseIterable {
    case ollama
    case openaiCompat = "openai-compat"

    public var label: String {
        switch self {
        case .ollama: return "Ollama"
        case .openaiCompat: return "OpenAI-kompatibilní"
        }
    }
}

public struct Profile: Sendable, Codable, Equatable {
    public var kind: ProfileKind
    public var endpoint: URL
    public var model: String
    public var temperature: Double
    public var timeoutSeconds: Double
    /// Never the key itself — only a reference resolved lazily. See SecretRef.
    public var apiKey: SecretRef?
    /// What this model is trusted to change. Per profile, because
    /// trustworthiness is a property of the model, not of the tool.
    public var corrections: CorrectionMode
    /// How much it is trusted to change. Ignored when `corrections` is strict.
    public var editBudget: EditBudget
    /// Whether the result is checked at all.
    public var verification: Bool

    public init(
        kind: ProfileKind, endpoint: URL, model: String,
        temperature: Double, timeoutSeconds: Double, apiKey: SecretRef? = nil,
        corrections: CorrectionMode = .strict,
        editBudget: EditBudget = .builtIn,
        verification: Bool = true
    ) {
        self.kind = kind
        self.endpoint = endpoint
        self.model = model
        self.temperature = temperature
        self.timeoutSeconds = timeoutSeconds
        self.apiKey = apiKey
        self.corrections = corrections
        self.editBudget = editBudget
        self.verification = verification
    }

    /// Hand-written rather than synthesized, like every other config type here.
    /// Profile was the one that got away with the synthesized version, and
    /// adding non-optional fields to it would have stopped every existing
    /// config file from decoding.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            kind: try container.decode(ProfileKind.self, forKey: .kind),
            endpoint: try container.decode(URL.self, forKey: .endpoint),
            model: try container.decode(String.self, forKey: .model),
            temperature: try container.decode(Double.self, forKey: .temperature),
            timeoutSeconds: try container.decode(Double.self, forKey: .timeoutSeconds),
            apiKey: try container.decodeIfPresent(SecretRef.self, forKey: .apiKey),
            corrections: try container.decodeIfPresent(CorrectionMode.self, forKey: .corrections)
                ?? .strict,
            editBudget: try container.decodeIfPresent(EditBudget.self, forKey: .editBudget)
                ?? .builtIn,
            verification: try container.decodeIfPresent(Bool.self, forKey: .verification) ?? true)
    }
}

public struct HotkeyBinding: Sendable, Codable, Equatable {
    public var shortcut: String
    public var source: String
    public var sink: String

    public init(shortcut: String, source: String, sink: String) {
        self.shortcut = shortcut
        self.source = source
        self.sink = sink
    }
}

public struct FeatureFlags: Sendable, Codable, Equatable {
    public var preview: Bool
    public var history: Bool
    public var historySize: Int
    /// preserve | segmentStart | model — see LetterCasePolicy.
    public var letterCase: LetterCasePolicy

    public static let builtIn = FeatureFlags(
        preview: false, history: true, historySize: 20, letterCase: .preserve)

    public init(preview: Bool, history: Bool, historySize: Int, letterCase: LetterCasePolicy) {
        self.preview = preview
        self.history = history
        self.historySize = historySize
        self.letterCase = letterCase
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = FeatureFlags.builtIn
        preview = try container.decodeIfPresent(Bool.self, forKey: .preview) ?? defaults.preview
        history = try container.decodeIfPresent(Bool.self, forKey: .history) ?? defaults.history
        historySize =
            try container.decodeIfPresent(Int.self, forKey: .historySize) ?? defaults.historySize
        letterCase =
            try container.decodeIfPresent(LetterCasePolicy.self, forKey: .letterCase)
            ?? defaults.letterCase
    }
}

public struct PromptConfig: Sendable, Codable, Equatable {
    public var override: String?

    public static let builtIn = PromptConfig(override: nil)

    public init(override: String?) { self.override = override }

    private enum CodingKeys: String, CodingKey { case override }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        override = try container.decodeIfPresent(String.self, forKey: .override)
    }

    /// Writes `override: null` rather than letting the encoder drop the key.
    /// The whole point of materializing the config is that the user can see
    /// what is there to edit, and an omitted key is invisible — the file came
    /// out as `prompt: {}`.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if let override {
            try container.encode(override, forKey: .override)
        } else {
            try container.encodeNil(forKey: .override)
        }
    }
}

public struct Config: Sendable, Codable, Equatable {
    public var activeProfile: String
    public var profiles: [String: Profile]
    public var hotkeys: [HotkeyBinding]
    public var limits: Limits
    public var segmentation: SegmentationRules
    public var features: FeatureFlags
    public var prompt: PromptConfig
    public var trigger: TriggerConfig
    /// The personal dictionary: diacritic-only rules applied to every model
    /// output. Global, because a name is spelled the same whichever model ran.
    public var dictionary: [DictionaryRule]
    /// Hold-to-dictate. Decoded in isolation: a broken section disables only
    /// dictation, never the rest of the config (see `dictationIssue`).
    public var dictation: DictationConfig
    /// Why `dictation` fell back to defaults, if it did. Never encoded; while
    /// set, `encode(to:)` skips the section so the hand-written one stays on
    /// disk for the user to fix.
    public var dictationIssue: DictationConfigError?

    private enum CodingKeys: String, CodingKey {
        case activeProfile, profiles, hotkeys, limits, segmentation, features, prompt, trigger,
            dictionary, dictation
    }

    public static let builtIn = Config(
        activeProfile: "local",
        profiles: [
            "local": Profile(
                kind: .ollama,
                endpoint: URL(string: "http://localhost:11434")!,
                model: "qwen3:4b-instruct",
                temperature: 0,
                timeoutSeconds: 30),
            "openai": Profile(
                kind: .openaiCompat,
                endpoint: URL(string: "https://api.openai.com/v1")!,
                model: "gpt-4o-mini",
                temperature: 0,
                timeoutSeconds: 30,
                apiKey: .keychain(account: "czechator-openai")),
        ],
        hotkeys: [HotkeyBinding(shortcut: "cmd+ctrl+d", source: "clipboard", sink: "clipboard")],
        limits: .builtIn,
        segmentation: .builtIn,
        features: .builtIn,
        prompt: .builtIn,
        trigger: .builtIn,
        dictation: .builtIn
    )

    public init(
        activeProfile: String, profiles: [String: Profile], hotkeys: [HotkeyBinding],
        limits: Limits, segmentation: SegmentationRules,
        features: FeatureFlags, prompt: PromptConfig, trigger: TriggerConfig,
        dictionary: [DictionaryRule] = [],
        dictation: DictationConfig = .builtIn,
        dictationIssue: DictationConfigError? = nil
    ) {
        self.activeProfile = activeProfile
        self.profiles = profiles
        self.hotkeys = hotkeys
        self.limits = limits
        self.segmentation = segmentation
        self.features = features
        self.prompt = prompt
        self.trigger = trigger
        self.dictionary = dictionary
        self.dictation = dictation
        self.dictationIssue = dictationIssue
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = Config.builtIn
        activeProfile =
            try container.decodeIfPresent(String.self, forKey: .activeProfile)
            ?? defaults.activeProfile
        profiles =
            try container.decodeIfPresent([String: Profile].self, forKey: .profiles)
            ?? defaults.profiles
        hotkeys =
            try container.decodeIfPresent([HotkeyBinding].self, forKey: .hotkeys)
            ?? defaults.hotkeys
        limits = try container.decodeIfPresent(Limits.self, forKey: .limits) ?? defaults.limits
        segmentation =
            try container.decodeIfPresent(SegmentationRules.self, forKey: .segmentation)
            ?? defaults.segmentation
        features =
            try container.decodeIfPresent(FeatureFlags.self, forKey: .features) ?? defaults.features
        prompt =
            try container.decodeIfPresent(PromptConfig.self, forKey: .prompt) ?? defaults.prompt
        trigger =
            try container.decodeIfPresent(TriggerConfig.self, forKey: .trigger) ?? defaults.trigger
        dictionary =
            try container.decodeIfPresent([DictionaryRule].self, forKey: .dictionary)
            ?? defaults.dictionary
        do {
            dictation =
                try container.decodeIfPresent(DictationConfig.self, forKey: .dictation)
                ?? defaults.dictation
            dictationIssue = nil
        } catch let error as DictationConfigError {
            dictation = defaults.dictation
            dictationIssue = error
        } catch let error as DecodingError {
            dictation = defaults.dictation
            dictationIssue = .malformed(path: Self.path(of: error))
        }
    }

    private static func path(of error: DecodingError) -> String {
        let context: DecodingError.Context
        switch error {
        case .dataCorrupted(let c), .typeMismatch(_, let c), .keyNotFound(_, let c),
            .valueNotFound(_, let c):
            context = c
        @unknown default:
            return "dictation"
        }
        return context.codingPath.map(\.stringValue).joined(separator: ".")
    }

    /// Skips `dictation` while it is broken, so `ConfigStore.merge` leaves the
    /// hand-written section on disk untouched.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(activeProfile, forKey: .activeProfile)
        try container.encode(profiles, forKey: .profiles)
        try container.encode(hotkeys, forKey: .hotkeys)
        try container.encode(limits, forKey: .limits)
        try container.encode(segmentation, forKey: .segmentation)
        try container.encode(features, forKey: .features)
        try container.encode(prompt, forKey: .prompt)
        try container.encode(trigger, forKey: .trigger)
        try container.encode(dictionary, forKey: .dictionary)
        if dictationIssue == nil {
            try container.encode(dictation, forKey: .dictation)
        }
    }

    /// The profile the tool will actually use.
    public var active: Profile? { profiles[activeProfile] }

    /// Catches the mistakes a hand-edited file makes that would otherwise only
    /// surface as a confusing transport error at the first keystroke.
    public func validate() throws {
        guard profiles[activeProfile] != nil else {
            throw ConfigError.unknownActiveProfile(activeProfile)
        }
        for (name, profile) in profiles.sorted(by: { $0.key < $1.key }) {
            // "localhost:11434" parses as a URL with scheme "localhost" and no
            // host — nonsense that only fails much later, at request time.
            guard let scheme = profile.endpoint.scheme,
                scheme == "http" || scheme == "https",
                profile.endpoint.host != nil
            else {
                throw ConfigError.invalidEndpoint(
                    profile: name, value: profile.endpoint.absoluteString)
            }
        }
        var seen = Set<String>()
        for rule in dictionary {
            if let problem = rule.problem {
                throw ConfigError.invalidDictionaryRule(from: rule.from, problem: problem)
            }
            guard seen.insert(rule.matchKey).inserted else {
                throw ConfigError.duplicateDictionaryRule(from: rule.from)
            }
        }
    }
}
