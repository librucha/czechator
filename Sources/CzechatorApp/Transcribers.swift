import CzechatorCore
import Foundation

/// Picks the speech-to-text backend for the configured kind. The counterpart
/// of `makeProvider` for corrections: a new backend is one more case here.
func makeTranscriber(_ config: TranscriberConfig) throws -> any SpeechToTextProvider {
    switch config.kind {
    case .apple:
        guard #available(macOS 26, *) else { throw TranscriptionFailure.unsupportedSystem }
        return AppleDictationProvider()
    }
}
