import CzechatorCore
import Testing

@testable import CzechatorApp

@Test func appleKindBuildsAProviderOnSupportedSystems() throws {
    if #available(macOS 26, *) {
        let provider = try makeTranscriber(TranscriberConfig(kind: .apple))
        #expect(provider is AppleDictationProvider)
    } else {
        #expect(throws: TranscriptionFailure.unsupportedSystem) {
            try makeTranscriber(TranscriberConfig(kind: .apple))
        }
    }
}
