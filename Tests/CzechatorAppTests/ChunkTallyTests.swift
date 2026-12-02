import Testing

@testable import CzechatorApp

// What `AppleDictationSession.finish()` makes of the audio it was given:
// nothing heard is a silent cancel, audio that never reached the analyzer is
// a failure — never "you said nothing".

@Test func noAudioAtAllIsSilence() {
    #expect(ChunkTally().outcome == .nothingHeard)
}

@Test func convertedAudioIsTranscribed() {
    var tally = ChunkTally()
    tally.record(.converted)
    tally.record(.pending)  // the converter kept it for the next chunk
    tally.record(.converted)
    #expect(tally.outcome == .transcribe)
}

@Test func audioThatNeverGotThroughIsAFailure() {
    var tally = ChunkTally()
    tally.record(.pending)
    tally.record(.pending)
    #expect(tally.outcome == .lost)
}

@Test func anyFailedConversionIsAFailure() {
    // A hole in the middle of the audio: the transcript would be missing
    // words without saying so.
    var tally = ChunkTally()
    tally.record(.converted)
    tally.record(.failed)
    tally.record(.converted)
    #expect(tally.outcome == .lost)
}
