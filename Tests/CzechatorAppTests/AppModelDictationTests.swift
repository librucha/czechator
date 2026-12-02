import CzechatorCore
import Foundation
import Testing

@testable import CzechatorApp

// Dictation hangs off the same model as the correction, and the one rule that
// outranks the rest: whatever happens to dictation, the correction keeps
// working exactly as before.

@MainActor
@Test func disabledDictationInstallsNothing() throws {
    let harness = try Harness(baseConfig)
    let model = harness.startedModel()

    #expect(harness.dictationTriggers.isEmpty)
    #expect(harness.providers.isEmpty)
    #expect(model.dictationProblem == nil)
    #expect(harness.triggers[0].startCount == 1)
}

@MainActor
@Test func enabledDictationInstallsHoldTriggerWithItsKey() async throws {
    let harness = try Harness(baseConfig + dictationOn)
    let model = harness.startedModel()

    #expect(harness.dictationTriggers.count == 1)
    #expect(harness.dictationTriggers[0].modifier == .rightCommand)
    #expect(harness.dictationTriggers[0].holdMs == 300)
    #expect(harness.dictationTriggers[0].startCount == 1)
    #expect(model.dictationProblem == nil)
    #expect(await harness.waitUntil { harness.providers.first?.prepareCount == 1 })
}

@MainActor
@Test func brokenSectionKeepsCorrectionWorking() throws {
    let harness = try Harness(
        baseConfig + "\ndictation:\n  enabled: true\n  transcriber:\n    kind: whisper\n")
    let model = harness.startedModel()

    #expect(harness.triggers.count == 1)
    #expect(harness.triggers[0].startCount == 1)
    #expect(model.startupProblem == nil)
    #expect(harness.dictationTriggers.isEmpty)
    #expect(model.dictationProblem?.contains("whisper") == true)
}

@MainActor
@Test func unsupportedSystemExplainsWhy() throws {
    let harness = try Harness(baseConfig + dictationOn)
    harness.dictationSupported = false
    let model = harness.startedModel()

    #expect(harness.dictationTriggers.isEmpty)
    #expect(model.dictationProblem?.contains("macOS 26") == true)
    #expect(harness.triggers[0].startCount == 1)
}

@MainActor
@Test func missingAccessibilityStopsOnlyDictation() throws {
    // A combination needs no permission, so the correction keeps its shortcut;
    // dictation cannot see a held key without one.
    let harness = try Harness(baseConfig + dictationOn)
    harness.granted = false
    let model = harness.startedModel()

    #expect(harness.triggers[0].startCount == 1)
    #expect(model.startupProblem == nil)
    #expect(harness.dictationTriggers.isEmpty)
    #expect(model.needsAccessibility)
    #expect(model.dictationProblem?.contains("Zpřístupnění") == true)
}

@MainActor
@Test func reloadReplacesTheHoldTrigger() throws {
    let harness = try Harness(baseConfig + dictationOn)
    let model = harness.startedModel()
    model.reload()

    #expect(harness.dictationTriggers.count == 2)
    #expect(harness.dictationTriggers[0].stopCount >= 1)
    #expect(harness.dictationTriggers[1].startCount == 1)
}

@MainActor
@Test func reloadDuringAHoldClosesTheMicrophone() async throws {
    // `HoldMonitor.stop()` calls no callback, so nothing would ever end the
    // recording on its own but the five-minute cap.
    let harness = try Harness(baseConfig + dictationOn)
    let model = harness.startedModel()
    harness.dictationTriggers[0].hold()
    #expect(await harness.waitUntil { harness.captures[0].isRunning })

    model.reload()

    #expect(!harness.captures[0].isRunning)
    #expect(model.state == .idle)
    #expect(model.history.isEmpty)
}

@MainActor
@Test func beginCancelsAPendingDoubleTap() throws {
    let harness = try Harness(baseConfig + "\ntrigger:\n  kind: doubleTap\n" + dictationOn)
    let model = harness.startedModel()

    harness.dictationTriggers[0].hold()

    #expect(harness.triggers[0].cancelPendingCount == 1)
    // Still opening the session: busy, but not recording yet.
    #expect(model.state == .working)
}

@MainActor
@Test func startingShowsHourglassUntilTheMicrophoneOpens() async throws {
    // `.starting` has no microphone yet; `mic.fill` would claim it does.
    let harness = try Harness(baseConfig + dictationOn)
    let model = harness.startedModel()
    harness.providers[0].startGate.close()

    harness.dictationTriggers[0].hold()
    await Task.yield()

    #expect(model.state == .working)
    #expect(model.iconName == "hourglass")
    #expect(!harness.captures[0].isRunning)

    harness.providers[0].startGate.release()
    #expect(await harness.waitUntil { model.state == .recording })
    #expect(harness.captures[0].isRunning)
    #expect(model.iconName == "mic.fill")
}

@MainActor
@Test func holdingShowsRecording() async throws {
    let harness = try Harness(baseConfig + dictationOn)
    let model = harness.startedModel()

    harness.dictationTriggers[0].hold()

    #expect(await harness.waitUntil { model.state == .recording })
    #expect(model.iconName == "mic.fill")
}

@MainActor
@Test func dictatedTextLandsInHistory() async throws {
    let harness = try Harness(baseConfig + dictationOn)
    let model = harness.startedModel()

    harness.dictationTriggers[0].hold()
    #expect(await harness.waitUntil { harness.captures[0].isRunning })
    harness.dictationTriggers[0].release()

    #expect(await harness.waitUntil { !model.history.isEmpty && model.state == .idle })
    #expect(model.history[0].originalText == "Ahoj.")
    #expect(model.history[0].preview == "Ahoj.")
    #expect(model.history[0].succeeded)
    #expect(harness.board.contents == "Ahoj.")
}

@MainActor
@Test func cancelledDictationLeavesNoTrace() async throws {
    let harness = try Harness(baseConfig + dictationOn)
    let model = harness.startedModel()

    harness.dictationTriggers[0].hold()
    #expect(await harness.waitUntil { harness.captures[0].isRunning })
    harness.dictationTriggers[0].interrupt()

    #expect(model.state == .idle)
    #expect(model.history.isEmpty)
    #expect(harness.board.contents == "stare")
}

@MainActor
@Test func silenceLeavesNoTraceEither() async throws {
    let harness = try Harness(baseConfig + dictationOn)
    harness.transcript = .success("ehm")
    let model = harness.startedModel()

    harness.dictationTriggers[0].hold()
    #expect(await harness.waitUntil { harness.captures[0].isRunning })
    harness.dictationTriggers[0].release()

    #expect(await harness.waitUntil { model.state == .idle })
    #expect(model.history.isEmpty)
}

@MainActor
@Test func failedDictationIsReportedLikeACorrection() async throws {
    let harness = try Harness(baseConfig + dictationOn)
    harness.transcript = .failure(TranscriptionFailure.recognitionFailed)
    let model = harness.startedModel()

    harness.dictationTriggers[0].hold()
    #expect(await harness.waitUntil { harness.captures[0].isRunning })
    harness.dictationTriggers[0].release()

    let message = ErrorMessages.describe(TranscriptionFailure.recognitionFailed)
    #expect(await harness.waitUntil { model.state == .failed(message) })
    #expect(model.history.count == 1)
    #expect(model.history[0].succeeded == false)
    #expect(model.history[0].detail == message)
    #expect(harness.board.contents == "stare")
}

@MainActor
@Test func assetsStillInstallingStartTheDownloadAgain() async throws {
    // The language data may have been purged since launch, or the first
    // download failed offline; "they are downloading" must then be true.
    let harness = try Harness(baseConfig + dictationOn)
    harness.startError = TranscriptionFailure.assetsInstalling
    let model = harness.startedModel()
    #expect(await harness.waitUntil { harness.providers[0].prepareCount == 1 })

    harness.dictationTriggers[0].hold()

    #expect(await harness.waitUntil { if case .failed = model.state { true } else { false } })
    #expect(await harness.waitUntil { harness.providers[0].prepareCount == 2 })
}

@MainActor
@Test func failedPreparationIsShown() async throws {
    let harness = try Harness(baseConfig + dictationOn)
    harness.prepareError = TranscriptionFailure.localeUnsupported("cs-CZ")
    let model = harness.startedModel()

    #expect(await harness.waitUntil { model.dictationProblem?.contains("cs-CZ") == true })
}

/// A correction that can run in a test without touching the real clipboard:
/// its API key names an environment variable nobody sets, so it fails before
/// any request is made and before anything is written.
private let failingCorrection = """
    activeProfile: broken
    profiles:
      broken:
        kind: openai-compat
        endpoint: http://127.0.0.1:1/v1
        model: none
        temperature: 0
        timeoutSeconds: 1
        apiKey:
          source: env
          name: CZECHATOR_TEST_KEY_THAT_IS_NEVER_SET
    hotkeys:
      - shortcut: cmd+ctrl+d
        source: clipboard
        sink: clipboard
    """

@MainActor
@Test func dictationIgnoredWhileCorrectionRuns() async throws {
    let harness = try Harness(failingCorrection + dictationOn)
    let model = harness.startedModel()
    // `run()` only schedules its work, so the state is `.working` until this
    // test next suspends.
    model.run()
    #expect(model.state == .working)

    harness.dictationTriggers[0].hold()
    await Task.yield()

    #expect(harness.providers[0].startCount == 0)
}

@MainActor
@Test func correctionIgnoredWhileRecording() async throws {
    let harness = try Harness(failingCorrection + dictationOn)
    let model = harness.startedModel()
    harness.dictationTriggers[0].hold()
    #expect(await harness.waitUntil { model.state == .recording })

    model.run()

    #expect(model.state == .recording)
}

@MainActor
@Test func savingEnabledDictationAsksForPermissions() async throws {
    let harness = try Harness(baseConfig)
    harness.dictationPermitted = false
    let model = harness.startedModel()

    model.applyChange { $0.dictation.enabled = true }

    #expect(await harness.waitUntil { harness.dictationTriggers.count == 1 })
    #expect(harness.dictationPermissionRequests == 1)
    #expect(model.dictationProblem == nil)
}

@MainActor
@Test func handEditedConfigAsksOnceAndInstallsWhenGranted() async throws {
    // Dictation switched on in the file is still the user switching it on.
    let harness = try Harness(baseConfig + dictationOn)
    harness.dictationPermitted = false
    let model = harness.startedModel()
    #expect(harness.dictationTriggers.isEmpty)

    #expect(await harness.waitUntil { harness.dictationTriggers.count == 1 })
    #expect(harness.dictationPermissionRequests == 1)
    #expect(harness.dictationTriggers[0].startCount == 1)
    #expect(model.dictationProblem == nil)
}

@MainActor
@Test func deniedPermissionsPointToSystemSettings() async throws {
    let harness = try Harness(baseConfig)
    harness.dictationPermitted = false
    harness.dictationPermissionAnswer = false
    let model = harness.startedModel()

    model.applyChange { $0.dictation.enabled = true }

    #expect(await harness.waitUntil { model.dictationProblem != nil })
    #expect(model.dictationProblem?.contains("Soukromí") == true)
    #expect(model.dictationProblem?.contains("Mikrofon") == true)
    #expect(harness.dictationTriggers.isEmpty)
    #expect(harness.dictationPermissionRequests == 1)
}

@MainActor
@Test func permissionsGrantedLaterInSystemSettingsInstallDictation() async throws {
    let harness = try Harness(baseConfig + dictationOn)
    harness.dictationPermitted = false
    harness.dictationPermissionAnswer = false
    let model = harness.startedModel()
    #expect(await harness.waitUntil { model.dictationProblem != nil })

    harness.dictationPermitted = true
    model.refreshAccessibilityState()

    #expect(harness.dictationTriggers.count == 1)
    #expect(model.dictationProblem == nil)
}

@MainActor
@Test func aPermissionAnswerAfterANewerReloadIsDropped() async throws {
    // Two reloads while the dialog is up: only the second one may install.
    let harness = try Harness(baseConfig + dictationOn)
    harness.dictationPermitted = false
    let model = harness.makeModel()
    model.reload()
    model.reload()

    #expect(await harness.waitUntil { harness.dictationPermissionRequests == 2 })
    #expect(await harness.waitUntil { !harness.dictationTriggers.isEmpty })
    await Task.yield()
    #expect(harness.dictationTriggers.count == 1)
}

@MainActor
@Test func grantedPermissionsAreNotAskedAgain() async throws {
    let harness = try Harness(baseConfig)
    let model = harness.startedModel()

    model.applyChange { $0.dictation.enabled = true }
    await Task.yield()

    #expect(harness.dictationPermissionRequests == 0)
}

@MainActor
@Test func disablingDictationStopsTheHoldTrigger() throws {
    let harness = try Harness(baseConfig + dictationOn)
    let model = harness.startedModel()

    model.applyChange { $0.dictation.enabled = false }

    #expect(harness.dictationTriggers[0].stopCount >= 1)
    #expect(harness.dictationTriggers.count == 1)
    #expect(harness.triggers.last?.startCount == 1)
}
