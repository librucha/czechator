import CzechatorCore
import Foundation

/// The microphone. `start` hands every captured chunk to `onChunk` on the
/// audio thread and throws `TranscriptionFailure.microphoneDenied` when the
/// microphone may not be used. `stop` is safe to call when not running.
@MainActor
protocol AudioCapture: AnyObject {
    func start(_ onChunk: @escaping @Sendable (AudioChunk) -> Void) throws
    func stop()
}

@MainActor
protocol DictationSounds {
    func playStart()
    func playEnd()
}

enum DictationPhase: Equatable {
    case idle, starting, recording, finishing
}

/// Turns a confirmed hold into a dictation: opens a transcription session,
/// feeds it the microphone while the key is held, and on release cleans the
/// transcript and writes it out. Reports exactly one outcome per accepted
/// `begin()`.
///
/// Cancellation goes through `TranscriptionSession.cancel()`, never through
/// Swift task cancellation: the finisher would read a cancelled task as a
/// recognition failure.
@MainActor
final class DictationController {
    /// One hold, from `begin()` to its outcome. The controller drops it the
    /// moment the outcome is decided, so work that finishes later (a session
    /// that opens after a cancel) can tell it is stale by identity.
    private final class Attempt {
        var session: (any TranscriptionSession)?
        var endRequested = false
        var timer: Task<Void, Never>?
    }

    private let provider: any SpeechToTextProvider
    private let capture: any AudioCapture
    private let output: DictationOutputWriter
    private let finisher: DictationFinisher
    private let locale: Locale
    private let mode: DictationOutput
    private let sounds: (any DictationSounds)?
    private let maxDuration: Duration
    /// How long the microphone stays open after the key comes up.
    ///
    /// People let go the moment they finish the last word, and that word is
    /// still in flight: the tap delivers audio in ~0.1 s blocks, so the block
    /// being filled at release was dropped by an immediate stop, and the
    /// converter holds back a little more. Observed as a lost last word.
    private let releaseGrace: Duration
    private let onPhase: @MainActor (DictationPhase) -> Void
    private let onOutcome: @MainActor (DictationOutcome) -> Void

    private(set) var phase: DictationPhase = .idle
    private var attempt: Attempt?

    init(
        provider: any SpeechToTextProvider,
        capture: any AudioCapture,
        output: DictationOutputWriter,
        finisher: DictationFinisher,
        locale: Locale,
        mode: DictationOutput,
        sounds: (any DictationSounds)?,
        maxDuration: Duration = .seconds(300),
        releaseGrace: Duration = .milliseconds(250),
        onPhase: @escaping @MainActor (DictationPhase) -> Void,
        onOutcome: @escaping @MainActor (DictationOutcome) -> Void
    ) {
        self.provider = provider
        self.capture = capture
        self.output = output
        self.finisher = finisher
        self.locale = locale
        self.mode = mode
        self.sounds = sounds
        self.maxDuration = maxDuration
        self.releaseGrace = releaseGrace
        self.onPhase = onPhase
        self.onOutcome = onOutcome
    }

    /// Checks the locale and installs its language data ahead of the first
    /// hold. The provider stays private; this is the one thing the app needs
    /// from it outside a hold.
    func prepare() async throws {
        try await provider.prepare(locale: locale)
    }

    /// A confirmed hold. Ignored unless idle.
    func begin() {
        guard phase == .idle else { return }
        let attempt = Attempt()
        self.attempt = attempt
        setPhase(.starting)
        Task { await open(attempt) }
    }

    /// The key was released, or the recording hit `maxDuration`. During
    /// `.starting` it is deferred until the session is open.
    func end() {
        guard let attempt else { return }
        switch phase {
        case .starting: attempt.endRequested = true
        case .recording: finish(attempt, recording: true)
        case .idle, .finishing: break
        }
    }

    /// Another key joined the hold: throw the recording away. Too late once
    /// the transcript is being finished.
    func cancel() {
        guard let attempt, phase == .starting || phase == .recording else { return }
        attempt.timer?.cancel()
        capture.stop()
        // Still opening: `open` cancels the session when it arrives.
        attempt.session?.cancel()
        self.attempt = nil
        setPhase(.idle)
        onOutcome(.cancelled)
    }

    private func open(_ attempt: Attempt) async {
        let session: any TranscriptionSession
        do {
            session = try await provider.start(locale: locale)
        } catch {
            // A cancel during start has already reported its outcome.
            if self.attempt === attempt { fail(error) }
            return
        }
        guard self.attempt === attempt else {
            session.cancel()
            return
        }
        attempt.session = session
        // Released while the session was opening: the key is already up, so
        // there is nothing to record. No microphone, no start sound.
        if attempt.endRequested {
            finish(attempt, recording: false)
            return
        }
        do {
            try capture.start(Self.feeding(session))
        } catch {
            fail(error)
            return
        }
        sounds?.playStart()
        setPhase(.recording)
        let limit = maxDuration
        attempt.timer = Task { [weak self] in
            try? await Task.sleep(for: limit)
            guard !Task.isCancelled, let self, self.attempt === attempt else { return }
            self.end()
        }
    }

    /// Built outside the main actor on purpose: the capture calls it on the
    /// audio thread, chunk by chunk, without hopping to the main actor.
    nonisolated private static func feeding(
        _ session: any TranscriptionSession
    ) -> @Sendable (AudioChunk) -> Void {
        { chunk in session.append(chunk) }
    }

    /// `recording` says whether the microphone is open; only then is there a
    /// tail worth waiting for. During the grace the phase is already
    /// `.finishing`, so a cancel or a new hold is ignored — the key is up.
    private func finish(_ attempt: Attempt, recording: Bool) {
        guard let session = attempt.session else { return }
        attempt.timer?.cancel()
        setPhase(.finishing)
        let grace = recording ? releaseGrace : .zero
        Task {
            if grace > .zero { try? await Task.sleep(for: grace) }
            capture.stop()
            let outcome = await finisher.finish(session)
            if case .text(let text) = outcome {
                await output.write(text, mode: mode)
            }
            switch outcome {
            case .text, .cancelled: sounds?.playEnd()
            case .failed: break
            }
            self.attempt = nil
            onOutcome(outcome)
            setPhase(.idle)
        }
    }

    private func fail(_ error: any Error) {
        let failure = (error as? TranscriptionFailure) ?? .recognitionFailed
        attempt?.session?.cancel()
        capture.stop()
        attempt = nil
        onOutcome(.failed(failure))
        setPhase(.idle)
    }

    private func setPhase(_ phase: DictationPhase) {
        self.phase = phase
        onPhase(phase)
    }
}
