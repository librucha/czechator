import Foundation

/// A block of captured audio handed to a transcription session.
public struct AudioChunk: Sendable, Equatable {
    public let samples: [Float]  // mono, Float32
    public let sampleRate: Double

    public init(samples: [Float], sampleRate: Double) {
        self.samples = samples
        self.sampleRate = sampleRate
    }
}

/// Speech-to-text backend. The core defines the contract; implementations
/// (Apple DictationTranscriber, a future HTTP Whisper service) live in the app.
public protocol SpeechToTextProvider: Sendable {
    /// Checks locale support and installs language assets; called when dictation
    /// is enabled, not per hold.
    func prepare(locale: Locale) async throws
    func start(locale: Locale) async throws -> any TranscriptionSession
}

/// One hold-to-dictate recording. `append` and `cancel` are synchronous and
/// non-throwing on purpose: `append` runs on the audio thread.
public protocol TranscriptionSession: Sendable {
    func append(_ chunk: AudioChunk)
    func finish() async throws -> String
    func cancel()
}

public enum TranscriptionFailure: Error, Sendable, Equatable {
    case microphoneDenied, speechRecognitionDenied
    case localeUnsupported(String)
    case assetsInstalling
    case unsupportedSystem  // macOS < 26
    case serviceUnavailable  // reserved for HTTP providers; mapped now so the message exists
    case recognitionFailed  // anything else; never carries a payload (no transcript leaks into notifications)
}
