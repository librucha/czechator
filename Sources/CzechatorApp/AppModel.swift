import AppKit
import CzechatorCore
import CzechatorKeychain
import SwiftUI

enum RunState: Equatable {
    case idle
    /// A dictation is recording: the microphone is open.
    case recording
    /// A correction runs, or a dictation is opening its session or finishing.
    case working
    case failed(String)
}

struct HistoryEntry: Identifiable, Equatable {
    let id = UUID()
    let preview: String
    let originalText: String
    let succeeded: Bool
    let detail: String?
}

@MainActor
final class AppModel: ObservableObject {

    static let shared = AppModel()

    @Published private(set) var state: RunState = .idle
    @Published private(set) var history: [HistoryEntry] = []
    @Published private(set) var startupProblem: String?
    /// The double-tap trigger or dictation is selected but cannot run without
    /// the permission.
    @Published private(set) var needsAccessibility = false
    /// Why dictation is not running although it may be wanted. Kept apart from
    /// `startupProblem`, which belongs to the correction.
    @Published private(set) var dictationProblem: String?

    private var started = false
    private var config: Config = .builtIn
    private let store: ConfigStore
    /// Injected so that the trigger rules can be tested without asking the
    /// system for a permission the test machine may or may not have granted.
    private let accessibilityGranted: @MainActor () -> Bool
    private let requestAccessibility: @MainActor () -> Void
    private let openAccessibilitySettings: @MainActor () -> Void
    /// macOS shows its permission dialog once per app and ignores every later
    /// ask, so the second press has to lead somewhere else.
    private var hasAskedForAccessibility = false
    private let makeTrigger: @MainActor (TriggerPlan) -> any Trigger
    private var trigger: (any Trigger)?
    private let makeDictationTrigger: @MainActor (ModifierKey, Int) -> any DictationTrigger
    private let makeDictation:
        @MainActor (
            DictationConfig, @escaping @MainActor (DictationPhase) -> Void,
            @escaping @MainActor (DictationOutcome) -> Void
        ) throws -> DictationController
    private let dictationSupported: @MainActor () -> Bool
    /// Both the microphone and speech recognition granted.
    private let dictationPermissions: @MainActor () -> Bool
    private let requestDictationPermissions: @MainActor () async -> Bool
    private var dictationTrigger: (any DictationTrigger)?
    private var dictation: DictationController?
    /// The language-data preparation of the current controller, while it runs.
    private var preparation: Task<Void, Never>?
    /// The `dictationProblem` the preparation put there, so that a later
    /// success clears only its own message.
    private var preparationProblem: String?
    /// Counts `setUpDictation()` calls, so a permission answer that arrives
    /// after a newer reload is dropped.
    private var dictationSetup = 0
    private let notifications = NotificationCenterBridge()
    private let source = PasteboardSource()
    private let sink = PasteboardSink()

    init(
        store: ConfigStore = ConfigStore(url: ConfigStore.defaultURL()),
        accessibilityGranted: @escaping @MainActor () -> Bool = {
            AccessibilityPermission.isGranted
        },
        requestAccessibility: @escaping @MainActor () -> Void = {
            AccessibilityPermission.request()
        },
        openAccessibilitySettings: @escaping @MainActor () -> Void = {
            AccessibilityPermission.openSystemSettings()
        },
        makeTrigger: @escaping @MainActor (TriggerPlan) -> any Trigger = makeLiveTrigger,
        makeDictationTrigger: @escaping @MainActor (ModifierKey, Int) -> any DictationTrigger = {
            HoldMonitor(modifier: $0, holdMs: $1, debug: false)
        },
        makeDictation:
            @escaping @MainActor (
                DictationConfig, @escaping @MainActor (DictationPhase) -> Void,
                @escaping @MainActor (DictationOutcome) -> Void
            ) throws -> DictationController = makeLiveDictation,
        dictationSupported: @escaping @MainActor () -> Bool = {
            if #available(macOS 26, *) { true } else { false }
        },
        dictationPermissions: @escaping @MainActor () -> Bool = {
            DictationPermissions.microphone == .granted && DictationPermissions.speech == .granted
        },
        requestDictationPermissions: @escaping @MainActor () async -> Bool = {
            await DictationPermissions.request()
        }
    ) {
        self.store = store
        self.accessibilityGranted = accessibilityGranted
        self.requestAccessibility = requestAccessibility
        self.openAccessibilitySettings = openAccessibilitySettings
        self.makeTrigger = makeTrigger
        self.makeDictationTrigger = makeDictationTrigger
        self.makeDictation = makeDictation
        self.dictationSupported = dictationSupported
        self.dictationPermissions = dictationPermissions
        self.requestDictationPermissions = requestDictationPermissions
        observeSystemEvents()
    }

    /// Watches the two things that happen to the app rather than in it.
    ///
    /// In `init` rather than `start()` because neither needs a running
    /// application, and `start()` also asks for notification authorization —
    /// which is not something constructing a model should do.
    private func observeSystemEvents() {
        // The permission can be revoked in System Settings while the app runs.
        // Coming back to the app is one moment worth re-checking.
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: nil
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshAccessibilityState() }
        }

        // Opening the menu bar menu clears the error badge and re-checks the
        // permission.
        //
        // This used to hang off `.onAppear` on the menu's content, which looked
        // right and never ran: SwiftUI builds that content once, at launch, and
        // opening the menu is not an appearance. Measured — two menu opens
        // produced no callback at all.
        //
        // AppKit does announce it, through the menu's own tracking. `queue: nil`
        // so the badge is already gone by the time the menu draws. Any menu of
        // ours counts, including a context menu in the settings window; an
        // accessory app has no menu bar of its own, and either way the user is
        // interacting with the app, which is what the badge was waiting for.
        NotificationCenter.default.addObserver(
            forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.acknowledgeError()
                self?.refreshAccessibilityState()
            }
        }
    }

    var iconName: String {
        switch state {
        case .idle: return "textformat.abc.dottedunderline"
        case .recording: return "mic.fill"
        case .working: return "hourglass"
        case .failed: return "exclamationmark.triangle.fill"
        }
    }

    /// Only ever reflects the current state.
    ///
    /// Reaching into the history for the newest failure looked equivalent, but
    /// it kept the "last error" line on screen through every later success —
    /// for as long as that entry stayed in the history. The detail belongs in
    /// the history list, which is where it stays readable after acknowledgement.
    var lastErrorDetail: String? {
        if case .failed(let message) = state { return message }
        return nil
    }

    func start() {
        guard !started else { return }
        started = true
        notifications.onActivate = { [weak self] in self?.acknowledgeError() }
        notifications.requestAuthorization()
        reload()
    }

    /// Re-reads the config and re-installs both triggers. Called at launch and
    /// after the settings window saves.
    ///
    /// Dictation comes second and never throws: whatever goes wrong with it,
    /// the correction is already installed.
    func reload() {
        do {
            config = try store.load()
        } catch {
            startupProblem = AppErrorMessages.describe(error)
            return
        }
        installCorrectionTrigger()
        setUpDictation()
    }

    private func installCorrectionTrigger() {
        do {
            trigger?.stop()
            trigger = nil
            needsAccessibility = false

            switch config.trigger.kind {
            case .combination:
                trigger = try startCombination()
            case .doubleTap:
                trigger = try startDoubleTap()
            }
        } catch {
            startupProblem = AppErrorMessages.describe(error)
        }
    }

    private func startCombination() throws -> (any Trigger)? {
        guard let binding = config.hotkeys.first else {
            startupProblem = "Konfigurace neobsahuje žádnou zkratku."
            return nil
        }
        let spec = try ShortcutSpec.parse(binding.shortcut)
        startupProblem =
            spec.isCommonSystemShortcut
            ? "Zkratka \(binding.shortcut) je běžná systémová zkratka "
                + "a v ostatních aplikacích přestane fungovat."
            : nil
        let trigger = makeTrigger(.combination(spec))
        try trigger.start { [weak self] in self?.run() }
        return trigger
    }

    private func startDoubleTap() throws -> (any Trigger)? {
        // No silent fallback to the combination: the user chose the double tap
        // precisely so that nothing gets stolen, and quietly registering a
        // stealing shortcut would put them back in the problem they left.
        guard accessibilityGranted() else {
            needsAccessibility = true
            startupProblem = ErrorMessages.accessibilityRequired
            return nil
        }
        startupProblem = nil
        let trigger = makeTrigger(.doubleTap(config.trigger))
        try trigger.start { [weak self] in self?.run() }
        return trigger
    }

    /// Re-installs the trigger when the permission has appeared or vanished
    /// since the last check — it can be revoked in System Settings while the
    /// app runs, and opening the menu is the cheapest place to notice.
    ///
    /// The same moments pick up dictation permissions granted in System
    /// Settings after they were reported denied.
    func refreshAccessibilityState() {
        if dictationProblem == AppErrorMessages.dictationPermissionsDenied,
            dictationPermissions()
        {
            reload()
            return
        }
        guard config.trigger.kind == .doubleTap || dictationWatchesKeys else { return }
        if accessibilityGranted() == needsAccessibility { reload() }
    }

    /// The error badge never survives a single click; the detail stays readable
    /// in the history below it.
    func acknowledgeError() {
        if case .failed = state { state = .idle }
    }

    func restore(_ entry: HistoryEntry) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(entry.originalText, forType: .string)
    }

    func run() {
        guard state != .working, state != .recording else { return }
        state = .working

        Task { @MainActor in
            do {
                let input = try source.read()
                guard let profile = config.active else {
                    throw ConfigError.unknownActiveProfile(config.activeProfile)
                }
                let pipeline = Pipeline(
                    registry: try FormatRegistry(rules: config.segmentation),
                    provider: try makeProvider(profile),
                    limits: config.limits,
                    promptOverride: config.prompt.override,
                    letterCase: config.features.letterCase,
                    corrections: profile.corrections,
                    editBudget: profile.editBudget,
                    verification: profile.verification,
                    dictionary: PersonalDictionary(rules: config.dictionary))

                let result = try await pipeline.run(input)
                // Only ever reached on success: a throw anywhere above leaves
                // the clipboard exactly as the user left it.
                try sink.write(result)
                state = .idle
                record(
                    HistoryEntry(
                        preview: preview(of: result.correctedText),
                        originalText: result.originalText,
                        succeeded: true,
                        detail: nil))
            } catch {
                let message = ErrorMessages.describe(error)
                state = .failed(message)
                record(
                    HistoryEntry(
                        preview: preview(of: message), originalText: "",
                        succeeded: false, detail: message))
                notifications.post(title: "Czechator", body: message)
            }
        }
    }

    private func makeProvider(_ profile: Profile) throws -> any LLMProvider {
        let client = URLSessionHTTPClient()
        let key = try profile.apiKey.map { try KeychainSecretResolver().resolve($0) }
        switch profile.kind {
        case .ollama:
            return OllamaProvider(
                endpoint: profile.endpoint, model: profile.model,
                temperature: profile.temperature,
                timeout: profile.timeoutSeconds, client: client)
        case .openaiCompat:
            return OpenAICompatProvider(
                endpoint: profile.endpoint, model: profile.model,
                temperature: profile.temperature,
                timeout: profile.timeoutSeconds, apiKey: key, client: client)
        }
    }

    // MARK: - Settings

    var isAccessibilityGranted: Bool { accessibilityGranted() }

    /// Asks macOS for the permission, and leaves the asking to macOS.
    ///
    /// The system dialog already offers both a way into System Settings and a
    /// way to decline. Opening the pane alongside it took the decline away —
    /// whatever the user chose, System Settings appeared. It only makes sense
    /// once the dialog has had its turn, because macOS will not show it twice.
    func grantAccessibility() {
        guard hasAskedForAccessibility else {
            hasAskedForAccessibility = true
            requestAccessibility()
            return
        }
        openAccessibilitySettings()
    }

    /// The configuration in effect, for the settings window to edit a copy of.
    var currentConfig: Config { config }

    /// Writes through ConfigStore, which preserves keys the app does not know
    /// about, then re-installs the trigger.
    ///
    /// Takes the whole configuration rather than a parameter per control: the
    /// window edits most of what the file holds, and one write means there is
    /// never a moment where the file is half updated.
    func apply(_ updated: Config) {
        do {
            try store.save(updated)
            reload()
            // Saving is the moment to ask: the user has just chosen the double
            // tap, so the dialog arrives with its reason obvious. Left to the
            // button alone, they would have to go looking for something they do
            // not yet know exists.
            // The microphone and speech dialogs come from `reload()` itself.
            if needsAccessibility { grantAccessibility() }
        } catch {
            startupProblem = AppErrorMessages.describe(error)
        }
    }

    // MARK: - Dictation

    /// Dictation is wanted and could run on this system, so it needs to see
    /// key presses.
    private var dictationWatchesKeys: Bool {
        config.dictationIssue == nil && config.dictation.enabled && dictationSupported()
    }

    private func setUpDictation() {
        dictationSetup += 1
        // `stop()` during a hold calls nothing back, so the recording has to be
        // ended here or the microphone stays open until the duration cap.
        dictationTrigger?.stop()
        dictationTrigger = nil
        dictation?.cancel()
        dictation = nil
        preparation = nil
        preparationProblem = nil
        dictationProblem = nil

        if let issue = config.dictationIssue {
            dictationProblem = ErrorMessages.describe(issue)
            return
        }
        guard config.dictation.enabled else { return }
        guard dictationSupported() else {
            dictationProblem = ErrorMessages.describe(TranscriptionFailure.unsupportedSystem)
            return
        }
        guard accessibilityGranted() else {
            needsAccessibility = true
            dictationProblem = AppErrorMessages.dictationAccessibilityRequired
            return
        }
        // Dictation is switched on — in the settings window or by hand in the
        // file — so this is when the dialogs make sense, never while it is off.
        // A permission already denied shows no dialog (only System Settings can
        // change it), so the menu says where.
        guard dictationPermissions() else {
            let setup = dictationSetup
            Task {
                let granted = await requestDictationPermissions()
                // A later reload has taken over.
                guard dictationSetup == setup else { return }
                if granted {
                    installDictation()
                } else {
                    dictationProblem = AppErrorMessages.dictationPermissionsDenied
                }
            }
            return
        }
        installDictation()
    }

    private func installDictation() {
        let controller: DictationController
        do {
            controller = try makeDictation(
                config.dictation,
                { [weak self] in self?.dictationPhaseChanged($0) },
                { [weak self] in self?.dictationEnded($0) })
        } catch {
            dictationProblem = AppErrorMessages.describe(error)
            return
        }

        let trigger = makeDictationTrigger(config.dictation.modifier, config.dictation.holdMs)
        do {
            try trigger.start(
                onBegin: { [weak self] in self?.dictationHoldBegan() },
                onEnd: { [weak self] in self?.dictation?.end() },
                onCancel: { [weak self] in self?.dictation?.cancel() })
        } catch DoubleTapMonitor.MonitorError.accessibilityDenied {
            needsAccessibility = true
            dictationProblem = AppErrorMessages.dictationAccessibilityRequired
            return
        } catch {
            dictationProblem = AppErrorMessages.describe(error)
            return
        }
        dictation = controller
        dictationTrigger = trigger
        prepare(controller)
    }

    private func dictationHoldBegan() {
        // Whatever happens next, this press is a hold: its release must not
        // complete a double tap.
        trigger?.cancelPending()
        // `.failed` only waits for acknowledgement; like `run()`, it does not
        // block the next attempt.
        guard state != .working, state != .recording else { return }
        dictation?.begin()
    }

    /// Installs the language data in the background; dictation is installed
    /// meanwhile and a hold during the download reports it.
    private func prepare(_ controller: DictationController) {
        preparation = Task { [weak self] in
            let problem: String?
            do {
                try await controller.prepare()
                problem = nil
            } catch let failure as TranscriptionFailure where failure != .recognitionFailed {
                problem = ErrorMessages.describe(failure)
            } catch {
                problem = AppErrorMessages.dictationPreparationFailed
            }
            guard let self, self.dictation === controller else { return }
            self.preparation = nil
            if let problem {
                if self.dictationProblem == nil || self.dictationProblem == self.preparationProblem
                {
                    self.dictationProblem = problem
                    self.preparationProblem = problem
                }
            } else if let previous = self.preparationProblem {
                if self.dictationProblem == previous { self.dictationProblem = nil }
                self.preparationProblem = nil
            }
        }
    }

    /// Drives the icon. The outcome may arrive before or after `.idle`, so the
    /// two callbacks split the work: the phase owns the state, the outcome
    /// owns history and notifications — except a failure, which leaves the
    /// state at `.failed` for `.idle` to respect.
    private func dictationPhaseChanged(_ phase: DictationPhase) {
        switch phase {
        case .recording:
            state = .recording
        case .starting, .finishing:
            // `.starting` has no microphone yet (the session is opening):
            // busy, but `mic.fill` would claim a recording that is not there.
            state = .working
        case .idle:
            // A controller replaced during `.finishing` still reports its end;
            // it must not reset a dictation the new one is running.
            guard (dictation?.phase ?? .idle) == .idle else { return }
            if case .failed = state { return }
            state = .idle
        }
    }

    private func dictationEnded(_ outcome: DictationOutcome) {
        switch outcome {
        case .text(let text):
            record(
                HistoryEntry(
                    preview: preview(of: text), originalText: text, succeeded: true,
                    detail: nil))
        case .cancelled:
            // A mistake or an empty recording: no trace on purpose.
            break
        case .failed(let failure):
            let message = ErrorMessages.describe(failure)
            state = .failed(message)
            record(
                HistoryEntry(
                    preview: preview(of: message), originalText: "",
                    succeeded: false, detail: message))
            notifications.post(title: "Czechator", body: message)
            // The language data went missing since launch, or the first
            // download failed: start it again, so "downloading" is true.
            if failure == .assetsInstalling, preparation == nil, let dictation {
                prepare(dictation)
            }
        }
    }

    private func record(_ entry: HistoryEntry) {
        guard config.features.history else { return }
        history.insert(entry, at: 0)
        if history.count > config.features.historySize {
            history.removeLast(history.count - config.features.historySize)
        }
    }

    private func preview(of text: String) -> String {
        let single = text.replacingOccurrences(of: "\n", with: " ")
        return single.count <= 40 ? single : String(single.prefix(40)) + "…"
    }
}

/// The real dictation: the configured transcriber, the microphone, the general
/// pasteboard and a synthetic Cmd+V.
@MainActor
func makeLiveDictation(
    _ config: DictationConfig,
    onPhase: @escaping @MainActor (DictationPhase) -> Void,
    onOutcome: @escaping @MainActor (DictationOutcome) -> Void
) throws -> DictationController {
    DictationController(
        provider: try makeTranscriber(config.transcriber),
        capture: MicrophoneCapture(),
        output: DictationOutputWriter(pasteboard: LivePasteboard(), keystroke: CGEventPaste()),
        finisher: DictationFinisher(cleaner: FillerCleaner(fillers: config.fillers)),
        locale: Locale(identifier: config.locale),
        mode: config.output,
        sounds: config.sound ? SystemDictationSounds() : nil,
        onPhase: onPhase,
        onOutcome: onOutcome)
}
