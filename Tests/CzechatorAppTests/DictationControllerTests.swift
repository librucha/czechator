import CzechatorCore
import Foundation
import Testing

@testable import CzechatorApp

@MainActor
private final class DictationHarness {
    let log = EventLog()
    let session: FakeTranscriptionSession
    let provider: FakeSpeechToTextProvider
    let capture: FakeCapture
    let sounds: SpySounds
    let board = FakePasteboard(initial: "stare")
    let keystroke = SpyKeystroke()
    private(set) var phases: [DictationPhase] = []
    private(set) var outcomes: [DictationOutcome] = []
    private(set) var controller: DictationController!

    init(
        result: Result<String, any Error> = .success("ahoj"), maxDuration: Duration = .seconds(300),
        releaseGrace: Duration = .zero
    ) {
        session = FakeTranscriptionSession(result: result)
        provider = FakeSpeechToTextProvider(session: session)
        capture = FakeCapture(log: log)
        sounds = SpySounds(log: log)
        controller = DictationController(
            provider: provider,
            capture: capture,
            output: DictationOutputWriter(
                pasteboard: board, keystroke: keystroke, restoreDelay: .zero),
            finisher: DictationFinisher(cleaner: FillerCleaner(fillers: ["ehm"])),
            locale: Locale(identifier: "cs-CZ"),
            mode: .both,
            sounds: sounds,
            maxDuration: maxDuration,
            releaseGrace: releaseGrace,
            onPhase: { [unowned self] in phases.append($0) },
            onOutcome: { [unowned self] in outcomes.append($0) }
        )
    }

    /// Polls instead of sleeping a fixed time; fails after `timeout`.
    func waitUntil(timeout: Duration = .seconds(2), _ condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while !condition() {
            if ContinuousClock.now >= deadline { return false }
            try? await Task.sleep(for: .milliseconds(1))
        }
        return true
    }

    func waitForPhase(_ phase: DictationPhase) async -> Bool {
        await waitUntil { controller.phase == phase }
    }

    func waitForOutcome() async -> Bool {
        await waitUntil { !outcomes.isEmpty && controller.phase == .idle }
    }
}

private let chunkA = AudioChunk(samples: [0.1, 0.2], sampleRate: 16_000)
private let chunkB = AudioChunk(samples: [0.3], sampleRate: 16_000)

@MainActor
@Test func holdProducesPastedText() async {
    let h = DictationHarness()
    h.controller.begin()
    #expect(await h.waitForPhase(.recording))
    await h.capture.emit(chunkA)
    await h.capture.emit(chunkB)
    h.controller.end()
    #expect(await h.waitForOutcome())

    #expect(h.session.chunks == [chunkA, chunkB])
    #expect(h.provider.lastLocale == Locale(identifier: "cs-CZ"))
    #expect(h.board.contents == "ahoj")
    #expect(h.keystroke.pastes == 1)
    #expect(h.outcomes == [.text("ahoj")])
    #expect(h.phases == [.starting, .recording, .finishing, .idle])
    #expect(!h.capture.isRunning)
    #expect(h.sounds.ends == 1)
}

@MainActor
@Test func releaseKeepsTheMicrophoneOpenForTheGrace() async {
    // The last word is still in flight when the key comes up: the tap's
    // partial buffer and whatever the converter holds back. Stopping at once
    // cut it off.
    let h = DictationHarness(releaseGrace: .milliseconds(200))
    h.controller.begin()
    #expect(await h.waitForPhase(.recording))
    await h.capture.emit(chunkA)
    h.controller.end()

    #expect(h.controller.phase == .finishing)
    #expect(h.capture.isRunning)
    await h.capture.emit(chunkB)

    #expect(await h.waitForOutcome())
    #expect(h.session.chunks == [chunkA, chunkB])
    #expect(!h.capture.isRunning)
    #expect(h.outcomes == [.text("ahoj")])
}

@MainActor
@Test func releaseDuringStartSkipsTheGrace() async {
    // The microphone never opened, so there is nothing to wait for.
    let h = DictationHarness(result: .success(""), releaseGrace: .seconds(60))
    h.provider.startGate.close()
    h.controller.begin()
    #expect(await h.waitUntil { h.provider.startCount == 1 })
    h.controller.end()
    h.provider.startGate.release()

    #expect(await h.waitForOutcome())
    #expect(h.capture.startCount == 0)
    #expect(h.outcomes == [.cancelled])
}

@MainActor
@Test func startSoundOnlyAfterMicIsOpen() async {
    let h = DictationHarness()
    h.controller.begin()
    #expect(await h.waitForPhase(.recording))
    #expect(h.log.events == ["capture.start", "playStart"])
}

@MainActor
@Test func cancelWritesNothing() async {
    let h = DictationHarness()
    h.controller.begin()
    #expect(await h.waitForPhase(.recording))
    h.controller.cancel()

    #expect(h.session.cancelled)
    #expect(!h.capture.isRunning)
    #expect(h.outcomes == [.cancelled])
    #expect(h.controller.phase == .idle)
    #expect(h.board.contents == "stare")
    #expect(h.board.changeCount == 0)
    #expect(h.keystroke.pastes == 0)
}

@MainActor
@Test func cancelDuringSlowStartNeverOpensMic() async {
    let h = DictationHarness()
    h.provider.startGate.close()
    h.controller.begin()
    #expect(await h.waitUntil { h.provider.startCount == 1 })
    h.controller.cancel()
    #expect(h.outcomes == [.cancelled])
    #expect(h.controller.phase == .idle)

    h.provider.startGate.release()
    #expect(await h.waitUntil { h.session.cancelled })
    #expect(h.capture.startCount == 0)
    #expect(h.sounds.starts == 0)
    #expect(h.outcomes == [.cancelled])
}

@MainActor
@Test func emptyResultIsSilent() async {
    let h = DictationHarness(result: .success("ehm"))
    h.controller.begin()
    #expect(await h.waitForPhase(.recording))
    h.controller.end()
    #expect(await h.waitForOutcome())

    #expect(h.outcomes == [.cancelled])
    #expect(h.board.changeCount == 0)
    #expect(h.keystroke.pastes == 0)
    #expect(h.sounds.ends == 1)
}

@MainActor
@Test func failureWritesNothing() async {
    let h = DictationHarness(result: .failure(TranscriptionFailure.recognitionFailed))
    h.controller.begin()
    #expect(await h.waitForPhase(.recording))
    h.controller.end()
    #expect(await h.waitForOutcome())

    #expect(h.outcomes == [.failed(.recognitionFailed)])
    #expect(h.board.contents == "stare")
    #expect(h.board.changeCount == 0)
    #expect(h.keystroke.pastes == 0)
    #expect(h.sounds.ends == 0)
}

@MainActor
@Test func micDeniedFailsCleanly() async {
    let h = DictationHarness()
    h.capture.startError = TranscriptionFailure.microphoneDenied
    h.controller.begin()
    #expect(await h.waitForOutcome())

    #expect(h.outcomes == [.failed(.microphoneDenied)])
    #expect(h.controller.phase == .idle)
    #expect(h.phases == [.starting, .idle])
    #expect(h.session.cancelled)
    #expect(!h.capture.isRunning)
    #expect(h.sounds.starts == 0)
    #expect(h.board.changeCount == 0)
}

@MainActor
@Test func unknownStartErrorIsRecognitionFailure() async {
    struct Boom: Error {}
    let h = DictationHarness()
    h.provider.startError = Boom()
    h.controller.begin()
    #expect(await h.waitForOutcome())

    #expect(h.outcomes == [.failed(.recognitionFailed)])
    #expect(h.capture.startCount == 0)
    #expect(h.controller.phase == .idle)
}

@MainActor
@Test func releaseDuringSlowStartFinishesCleanly() async {
    let h = DictationHarness()
    h.provider.startGate.close()
    h.controller.begin()
    #expect(await h.waitUntil { h.provider.startCount == 1 })
    h.controller.end()
    #expect(h.controller.phase == .starting)

    h.provider.startGate.release()
    #expect(await h.waitForOutcome())
    #expect(h.outcomes == [.text("ahoj")])
    #expect(h.sounds.starts == 0)
    #expect(h.phases == [.starting, .finishing, .idle])
    #expect(!h.capture.isRunning)
    // The key was already up: the microphone is not opened for nothing.
    #expect(h.capture.startCount == 0)
}

@MainActor
@Test func holdWhileFinishingIsIgnored() async {
    let h = DictationHarness()
    h.session.finishGate.close()
    h.controller.begin()
    #expect(await h.waitForPhase(.recording))
    h.controller.end()
    #expect(h.controller.phase == .finishing)

    h.controller.begin()
    h.controller.cancel()
    h.controller.end()
    #expect(h.provider.startCount == 1)
    #expect(h.outcomes.isEmpty)

    h.session.finishGate.release()
    #expect(await h.waitForOutcome())
    #expect(h.outcomes == [.text("ahoj")])
    #expect(h.provider.startCount == 1)
}

@MainActor
@Test func maxDurationEndsTheRecording() async {
    let h = DictationHarness(maxDuration: .milliseconds(10))
    h.controller.begin()
    #expect(await h.waitForOutcome())
    #expect(h.outcomes == [.text("ahoj")])
    #expect(!h.capture.isRunning)

    // The release that follows the timer must not report a second outcome.
    h.controller.end()
    #expect(h.outcomes == [.text("ahoj")])
    #expect(h.controller.phase == .idle)
}
