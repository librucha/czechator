import CzechatorCore
import Foundation

@testable import CzechatorApp

/// A trigger that records what was asked of it instead of touching the system.
@MainActor
final class SpyTrigger: Trigger {
    private(set) var startCount = 0
    private(set) var stopCount = 0
    private(set) var cancelPendingCount = 0
    var failToStart: (any Error)?

    func start(_ action: @escaping @MainActor () -> Void) throws {
        if let failToStart { throw failToStart }
        startCount += 1
    }

    func stop() { stopCount += 1 }

    func cancelPending() { cancelPendingCount += 1 }
}

/// A hold trigger the test fires by hand. Like `HoldMonitor`, `stop()` drops
/// the callbacks without calling any of them.
@MainActor
final class SpyDictationTrigger: DictationTrigger {
    let modifier: ModifierKey
    let holdMs: Int
    private(set) var startCount = 0
    private(set) var stopCount = 0
    var failToStart: (any Error)?
    private var onBegin: (@MainActor () -> Void)?
    private var onEnd: (@MainActor () -> Void)?
    private var onCancel: (@MainActor () -> Void)?

    init(modifier: ModifierKey, holdMs: Int) {
        self.modifier = modifier
        self.holdMs = holdMs
    }

    func start(
        onBegin: @escaping @MainActor () -> Void, onEnd: @escaping @MainActor () -> Void,
        onCancel: @escaping @MainActor () -> Void
    ) throws {
        if let failToStart { throw failToStart }
        startCount += 1
        self.onBegin = onBegin
        self.onEnd = onEnd
        self.onCancel = onCancel
    }

    func stop() {
        stopCount += 1
        onBegin = nil
        onEnd = nil
        onCancel = nil
    }

    func hold() { onBegin?() }
    func release() { onEnd?() }
    func interrupt() { onCancel?() }
}

/// An `AppModel` wired to a throwaway config file, a permission the test owns,
/// and triggers that only take notes.
@MainActor
final class Harness {
    let url: URL
    private(set) var plans: [TriggerPlan] = []
    private(set) var triggers: [SpyTrigger] = []
    var granted = true
    var nextFailure: (any Error)?
    private(set) var permissionRequests = 0
    private(set) var settingsOpened = 0

    // Dictation: a real `DictationController` over fakes, so the model is
    // exercised through the same callbacks the app gets.
    var dictationSupported = true
    var dictationPermitted = true
    /// What the permission dialog answers.
    var dictationPermissionAnswer = true
    var transcript: Result<String, any Error> = .success("Ahoj.")
    var startError: (any Error)?
    var prepareError: (any Error)?
    private(set) var dictationPermissionRequests = 0
    private(set) var dictationTriggers: [SpyDictationTrigger] = []
    private(set) var providers: [FakeSpeechToTextProvider] = []
    private(set) var captures: [FakeCapture] = []
    let board = FakePasteboard(initial: "stare")

    init(_ yaml: String) throws {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("czechator-\(UUID().uuidString)")
            .appendingPathComponent("config.yaml")
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try yaml.write(to: url, atomically: true, encoding: .utf8)
    }

    func makeModel() -> AppModel {
        AppModel(
            store: ConfigStore(url: url),
            accessibilityGranted: { [unowned self] in self.granted },
            requestAccessibility: { [unowned self] in self.permissionRequests += 1 },
            openAccessibilitySettings: { [unowned self] in self.settingsOpened += 1 },
            makeTrigger: { [unowned self] plan in
                self.plans.append(plan)
                let spy = SpyTrigger()
                spy.failToStart = self.nextFailure
                self.triggers.append(spy)
                return spy
            },
            makeDictationTrigger: { [unowned self] modifier, holdMs in
                let spy = SpyDictationTrigger(modifier: modifier, holdMs: holdMs)
                self.dictationTriggers.append(spy)
                return spy
            },
            makeDictation: { [unowned self] config, onPhase, onOutcome in
                let provider = FakeSpeechToTextProvider(
                    session: FakeTranscriptionSession(result: self.transcript))
                provider.startError = self.startError
                provider.prepareError = self.prepareError
                self.providers.append(provider)
                let capture = FakeCapture(log: EventLog())
                self.captures.append(capture)
                return DictationController(
                    provider: provider,
                    capture: capture,
                    output: DictationOutputWriter(
                        pasteboard: self.board, keystroke: SpyKeystroke(), restoreDelay: .zero),
                    finisher: DictationFinisher(cleaner: FillerCleaner(fillers: config.fillers)),
                    locale: Locale(identifier: config.locale),
                    mode: config.output,
                    sounds: nil,
                    releaseGrace: .zero,
                    onPhase: onPhase,
                    onOutcome: onOutcome)
            },
            dictationSupported: { [unowned self] in self.dictationSupported },
            dictationPermissions: { [unowned self] in self.dictationPermitted },
            requestDictationPermissions: { [weak self] in
                guard let self else { return false }
                self.dictationPermissionRequests += 1
                // Granted in the dialog stays granted, as in the system.
                if self.dictationPermissionAnswer { self.dictationPermitted = true }
                return self.dictationPermissionAnswer
            })
    }

    /// Polls instead of sleeping a fixed time; false after `timeout`.
    func waitUntil(timeout: Duration = .seconds(2), _ condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while !condition() {
            if ContinuousClock.now >= deadline { return false }
            try? await Task.sleep(for: .milliseconds(1))
        }
        return true
    }

    /// A model that has already read the config, the way the app is by the time
    /// the settings window can be opened.
    func startedModel() -> AppModel {
        let model = makeModel()
        model.reload()
        return model
    }

    func fileContents() throws -> String {
        try String(contentsOf: url, encoding: .utf8)
    }

    /// Reads the file back through a fresh store, which is what the app will do
    /// on its next launch.
    func reloadedFromDisk() throws -> Config {
        try ConfigStore(url: url).load()
    }
}

let dictationOn = "\ndictation:\n  enabled: true\n"

let baseConfig = """
    activeProfile: local
    profiles:
      local:
        kind: ollama
        endpoint: http://localhost:11434
        model: qwen3:4b-instruct
        temperature: 0
        timeoutSeconds: 30
      openai:
        kind: openai-compat
        endpoint: https://api.openai.com/v1
        model: gpt-4o-mini
        temperature: 0
        timeoutSeconds: 30
    hotkeys:
      - shortcut: cmd+ctrl+d
        source: clipboard
        sink: clipboard
    """

@MainActor
extension AppModel {
    /// Edits the configuration in effect and saves it, which is what the
    /// settings window does: load a copy, change some fields, apply the whole
    /// thing.
    func applyChange(_ mutate: (inout Config) -> Void) {
        var updated = currentConfig
        mutate(&updated)
        apply(updated)
    }
}
