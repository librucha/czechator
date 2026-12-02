import Foundation
import Testing

@testable import CzechatorCore

private let finisher = DictationFinisher(cleaner: FillerCleaner(fillers: ["ehm", "hm"]))

private func outcome(_ result: Result<String, any Error>) async -> DictationOutcome {
    await finisher.finish(FakeTranscriptionSession(result: result))
}

@Test func textIsCleaned() async {
    #expect(await outcome(.success("Ehm zítra.")) == .text("Zítra."))
}

@Test func onlyFillersIsCancelled() async {
    #expect(await outcome(.success("ehm hm")) == .cancelled)
}

@Test(arguments: ["", "  "])
func silenceIsCancelled(raw: String) async {
    #expect(await outcome(.success(raw)) == .cancelled)
}

@Test func failureIsPassedThrough() async {
    #expect(
        await outcome(.failure(TranscriptionFailure.microphoneDenied))
            == .failed(.microphoneDenied))
}

@Test func foreignErrorBecomesRecognitionFailed() async {
    #expect(await outcome(.failure(URLError(.badURL))) == .failed(.recognitionFailed))
}

@Test func fakeSessionRecordsChunksAndCancel() {
    let session = FakeTranscriptionSession()
    let a = AudioChunk(samples: [0.1], sampleRate: 16000)
    let b = AudioChunk(samples: [0.2], sampleRate: 16000)
    session.append(a)
    session.append(b)
    session.cancel()
    #expect(session.chunks == [a, b])
    #expect(session.cancelled)
}

@Test(arguments: [
    TranscriptionFailure.microphoneDenied, .speechRecognitionDenied,
    .localeUnsupported("cs-CZ"), .assetsInstalling, .unsupportedSystem,
    .serviceUnavailable, .recognitionFailed,
])
func everyFailureHasACzechMessage(failure: TranscriptionFailure) {
    let message = ErrorMessages.describe(failure as any Error)
    #expect(!message.isEmpty)
    #expect(message != String(describing: failure))
    #expect(message == ErrorMessages.describe(failure))
}
